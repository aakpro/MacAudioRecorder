import Foundation
import AVFoundation
import CoreMedia
import os

public enum ResilientWriterError: LocalizedError {
    case writerCreationFailed(Error)
    case cannotAddInput
    case startWritingFailed(String)
    case notWriting
    case appendFailed(String)
    case invalidSampleBuffer

    public var errorDescription: String? {
        switch self {
        case .writerCreationFailed(let error):
            return "Failed to initialize AVAssetWriter: \(error.localizedDescription)"
        case .cannotAddInput:
            return "Asset writer rejected the audio input configuration."
        case .startWritingFailed(let reason):
            return "Could not start asset writing: \(reason)"
        case .notWriting:
            return "Audio writer is not in writing state."
        case .appendFailed(let reason):
            return "Failed to append audio sample: \(reason)"
        case .invalidSampleBuffer:
            return "Sample buffer is missing format or timing information."
        }
    }
}

public final class ResilientAudioWriter: @unchecked Sendable {
    public let outputURL: URL
    public let format: AudioFormat
    public let fragmentInterval: TimeInterval

    private var assetWriter: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?

    private struct WriterState {
        var isStarted = false
        var isPaused = false
        var needsRebase = false
        var timeOffset: CMTime = .zero
        var lastSourceEnd: CMTime = .invalid
        var firstSampleTime: CMTime = .invalid
        var lastSampleTime: CMTime = .invalid
        var samplesWritten: Int64 = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: WriterState())

    public func pause() {
        state.withLock { $0.isPaused = true }
    }

    public func resume() {
        state.withLock {
            if $0.isPaused {
                $0.isPaused = false
                $0.needsRebase = true
            }
        }
    }

    public var isPaused: Bool {
        state.withLock { $0.isPaused }
    }

    public init(
        outputURL: URL,
        format: AudioFormat = .m4aAAC,
        sampleRate: Double = 48000.0,
        channels: Int = 2,
        fragmentInterval: TimeInterval = 2.0,
        bitRate: Int = 256000
    ) throws {
        self.outputURL = outputURL
        self.format = format
        self.fragmentInterval = fragmentInterval

        // Ensure parent directory exists
        let parentDir = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        // Remove any stale file at destination
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        do {
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: format.avFileType)

            // CRITICAL FOR FAULT TOLERANCE:
            // Setting movieFragmentInterval creates Fragmented MP4 (fMP4)
            // It writes self-contained movie fragments (moof + mdat) periodically.
            // If the app is killed or crashes, all fragments flushed up to that point
            // remain fully valid and immediately playable!
            if format == .m4aAAC {
                writer.movieFragmentInterval = CMTime(seconds: fragmentInterval, preferredTimescale: 600)
                writer.shouldOptimizeForNetworkUse = false
            }

            let outputSettings: [String: Any]
            switch format {
            case .m4aAAC:
                outputSettings = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitRateKey: bitRate
                ]
            case .wavPCM:
                outputSettings = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ]
            case .cafLossless:
                outputSettings = [
                    AVFormatIDKey: kAudioFormatAppleLossless,
                    AVSampleRateKey: sampleRate,
                    AVNumberOfChannelsKey: channels,
                    AVEncoderBitDepthHintKey: 16
                ]
            }

            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: outputSettings)
            input.expectsMediaDataInRealTime = true

            guard writer.canAdd(input) else {
                throw ResilientWriterError.cannotAddInput
            }

            writer.add(input)

            self.assetWriter = writer
            self.writerInput = input
        } catch {
            throw ResilientWriterError.writerCreationFailed(error)
        }
    }

    /// Appends a CMSampleBuffer to the resilient audio stream.
    @discardableResult
    public func append(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let writer = assetWriter, let input = writerInput else {
            return false
        }

        guard CMSampleBufferDataIsReady(sampleBuffer) else {
            return false
        }

        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard presentationTime.isValid else {
            return false
        }

        let prep = state.withLock { s -> (shouldStart: Bool, offset: CMTime, outTime: CMTime)? in
            if s.isPaused {
                return nil
            }
            if s.needsRebase {
                s.needsRebase = false
                if s.lastSourceEnd.isValid {
                    let gap = CMTimeSubtract(presentationTime, s.lastSourceEnd)
                    if CMTimeCompare(gap, .zero) > 0 {
                        s.timeOffset = CMTimeAdd(s.timeOffset, gap)
                    }
                }
            }
            let offset = s.timeOffset
            let outTime = CMTimeSubtract(presentationTime, offset)
            var shouldStart = false
            if !s.isStarted {
                s.isStarted = true
                s.firstSampleTime = outTime
                shouldStart = true
            }
            return (shouldStart, offset, outTime)
        }

        guard let prep else {
            return false
        }

        if prep.shouldStart {
            guard writer.startWriting() else {
                state.withLock { $0.isStarted = false }
                return false
            }
            writer.startSession(atSourceTime: prep.outTime)
        }

        guard writer.status == .writing else {
            return false
        }

        if input.isReadyForMoreMediaData {
            let bufferToAppend: CMSampleBuffer
            if CMTimeCompare(prep.offset, .zero) != 0 {
                guard let rebased = copySampleBuffer(sampleBuffer, subtracting: prep.offset) else {
                    return false
                }
                bufferToAppend = rebased
            } else {
                bufferToAppend = sampleBuffer
            }

            if input.append(bufferToAppend) {
                let sampleCount = Int64(CMSampleBufferGetNumSamples(sampleBuffer))
                let sampleRate = Self.sampleRate(of: sampleBuffer) ?? 48_000.0
                let duration = CMTime(value: sampleCount, timescale: CMTimeScale(sampleRate))
                let sourceEnd = CMTimeAdd(presentationTime, duration)
                state.withLock {
                    $0.lastSampleTime = prep.outTime
                    $0.lastSourceEnd = sourceEnd
                    $0.samplesWritten += 1
                }
                return true
            }
        }
        return false
    }

    private static func sampleRate(of sampleBuffer: CMSampleBuffer) -> Double? {
        guard let desc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) else {
            return nil
        }
        return asbd.pointee.mSampleRate > 0 ? asbd.pointee.mSampleRate : nil
    }

    private func copySampleBuffer(_ sampleBuffer: CMSampleBuffer, subtracting offset: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr,
              count > 0 else {
            return nil
        }
        var timings = Array(repeating: CMSampleTimingInfo(), count: Int(count))
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count) == noErr else {
            return nil
        }
        for i in 0..<Int(count) {
            if timings[i].presentationTimeStamp.isValid {
                timings[i].presentationTimeStamp = CMTimeSubtract(timings[i].presentationTimeStamp, offset)
            }
            if timings[i].decodeTimeStamp.isValid {
                timings[i].decodeTimeStamp = CMTimeSubtract(timings[i].decodeTimeStamp, offset)
            }
        }
        var copy: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: count,
            sampleTimingArray: &timings,
            sampleBufferOut: &copy
        ) == noErr else {
            return nil
        }
        return copy
    }

    /// Flushes any pending fragments and syncs file to disk
    public func flush() {
        // With fragmented MP4 (movieFragmentInterval), fragments are emitted automatically.
        // Synchronizing the file descriptor ensures disk writes are pushed to physical storage.
        if let fileHandle = try? FileHandle(forUpdating: outputURL) {
            try? fileHandle.synchronize()
            try? fileHandle.close()
        }
    }

    /// Finalizes the recording gracefully
    public func finish() async throws -> URL {
        guard let writer = assetWriter, let input = writerInput else {
            throw ResilientWriterError.notWriting
        }

        let started = state.withLock { $0.isStarted }
        guard started else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw ResilientWriterError.notWriting
        }

        input.markAsFinished()

        nonisolated(unsafe) let writerToFinish = writer
        return try await withCheckedThrowingContinuation { continuation in
            writerToFinish.finishWriting {
                if writerToFinish.status == .completed {
                    continuation.resume(returning: self.outputURL)
                } else if let error = writerToFinish.error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: self.outputURL)
                }
            }
        }
    }

    public var recordedDuration: TimeInterval {
        state.withLock { s in
            guard s.isStarted, s.firstSampleTime.isValid, s.lastSampleTime.isValid else { return 0 }
            let duration = CMTimeSubtract(s.lastSampleTime, s.firstSampleTime)
            return max(0, CMTimeGetSeconds(duration))
        }
    }

    public var currentFileSize: Int64 {
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            return (attrs[.size] as? Int64) ?? 0
        } catch {
            return 0
        }
    }
}
