import Foundation
import CoreMedia
import AVFoundation

public final class MicrophoneResampler: @unchecked Sendable {
    private let targetSampleRate: Double
    private var converter: AVAudioConverter?
    private var sourceSampleRate: Double = 0

    public init(targetSampleRate: Double = 48_000.0) {
        self.targetSampleRate = targetSampleRate
    }

    public func reset() {
        converter = nil
        sourceSampleRate = 0
    }

    public func process(_ sampleBuffer: CMSampleBuffer) -> (left: [Float], right: [Float])? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc)?.pointee,
              asbd.mSampleRate > 0 else {
            return nil
        }

        guard let (leftSamples, rightSamples) = extractSamples(from: sampleBuffer, asbd: asbd),
              !leftSamples.isEmpty else {
            return nil
        }

        if asbd.mSampleRate == targetSampleRate {
            return (leftSamples, rightSamples)
        }

        return resample(left: leftSamples, right: rightSamples, from: asbd.mSampleRate)
    }

    private func resample(left: [Float], right: [Float], from inputRate: Double) -> (left: [Float], right: [Float])? {
        guard let inputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: inputRate, channels: 2, interleaved: false),
              let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetSampleRate, channels: 2, interleaved: false) else {
            return nil
        }

        if converter == nil || sourceSampleRate != inputRate {
            converter = AVAudioConverter(from: inputFormat, to: outputFormat)
            sourceSampleRate = inputRate
        }
        guard let converter else { return nil }

        let inputFrames = AVAudioFrameCount(left.count)
        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inputFrames),
              let inData = inputBuffer.floatChannelData else {
            return nil
        }
        inputBuffer.frameLength = inputFrames
        left.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress { inData[0].update(from: base, count: left.count) }
        }
        right.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress { inData[1].update(from: base, count: right.count) }
        }

        let outputCapacity = AVAudioFrameCount(ceil(Double(left.count) * targetSampleRate / inputRate) + 64)
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity),
              let outData = outputBuffer.floatChannelData else {
            return nil
        }

        var handedOver = false
        var convError: NSError?
        let status = converter.convert(to: outputBuffer, error: &convError) { _, outStatus in
            if handedOver {
                outStatus.pointee = .noDataNow
                return nil
            }
            handedOver = true
            outStatus.pointee = .haveData
            return inputBuffer
        }

        guard status != .error, outputBuffer.frameLength > 0 else {
            return nil
        }

        let count = Int(outputBuffer.frameLength)
        let outLeft = Array(UnsafeBufferPointer(start: outData[0], count: count))
        let outRight = Array(UnsafeBufferPointer(start: outData[1], count: count))
        return (outLeft, outRight)
    }

    private func extractSamples(from sampleBuffer: CMSampleBuffer, asbd: AudioStreamBasicDescription) -> ([Float], [Float])? {
        var blockBuffer: CMBlockBuffer?
        var bufferListSizeNeeded = 0

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &bufferListSizeNeeded,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard status == noErr, bufferListSizeNeeded > 0 else { return nil }

        let bufferListPointer = AudioBufferList.allocate(maximumBuffers: bufferListSizeNeeded)
        defer { free(bufferListPointer.unsafeMutablePointer) }

        let extractStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: bufferListPointer.unsafeMutablePointer,
            bufferListSize: bufferListSizeNeeded,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard extractStatus == noErr else { return nil }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isSignedInt = (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0
        let isInt16 = isSignedInt && asbd.mBitsPerChannel == 16
        let isInt32 = isSignedInt && asbd.mBitsPerChannel == 32
        let channelsPerFrame = Int(asbd.mChannelsPerFrame)

        var leftSamples: [Float] = []
        var rightSamples: [Float] = []

        if bufferListPointer.count >= 2 {
            let leftBuffer = bufferListPointer[0]
            let rightBuffer = bufferListPointer[1]
            guard let leftData = leftBuffer.mData, let rightData = rightBuffer.mData else { return nil }

            if isFloat {
                let frameCount = Int(leftBuffer.mDataByteSize) / MemoryLayout<Float>.size
                leftSamples = Array(UnsafeBufferPointer(start: leftData.assumingMemoryBound(to: Float.self), count: frameCount))
                rightSamples = Array(UnsafeBufferPointer(start: rightData.assumingMemoryBound(to: Float.self), count: frameCount))
            } else if isInt16 {
                let frameCount = Int(leftBuffer.mDataByteSize) / MemoryLayout<Int16>.size
                let lPtr = leftData.assumingMemoryBound(to: Int16.self)
                let rPtr = rightData.assumingMemoryBound(to: Int16.self)
                leftSamples.reserveCapacity(frameCount)
                rightSamples.reserveCapacity(frameCount)
                for i in 0..<frameCount {
                    leftSamples.append(Float(lPtr[i]) / 32768.0)
                    rightSamples.append(Float(rPtr[i]) / 32768.0)
                }
            } else if isInt32 {
                let frameCount = Int(leftBuffer.mDataByteSize) / MemoryLayout<Int32>.size
                let lPtr = leftData.assumingMemoryBound(to: Int32.self)
                let rPtr = rightData.assumingMemoryBound(to: Int32.self)
                leftSamples.reserveCapacity(frameCount)
                rightSamples.reserveCapacity(frameCount)
                for i in 0..<frameCount {
                    leftSamples.append(Float(lPtr[i]) / 2147483648.0)
                    rightSamples.append(Float(rPtr[i]) / 2147483648.0)
                }
            } else {
                return nil
            }
        } else if let firstBuffer = bufferListPointer.first, let data = firstBuffer.mData {
            let byteCount = Int(firstBuffer.mDataByteSize)

            if isFloat {
                let floatCount = byteCount / MemoryLayout<Float>.size
                let ptr = data.assumingMemoryBound(to: Float.self)
                if channelsPerFrame <= 1 {
                    leftSamples = Array(UnsafeBufferPointer(start: ptr, count: floatCount))
                    rightSamples = leftSamples
                } else {
                    let frameCount = floatCount / channelsPerFrame
                    leftSamples.reserveCapacity(frameCount)
                    rightSamples.reserveCapacity(frameCount)
                    for i in 0..<frameCount {
                        leftSamples.append(ptr[i * channelsPerFrame])
                        rightSamples.append(ptr[i * channelsPerFrame + 1])
                    }
                }
            } else if isInt16 {
                let int16Count = byteCount / MemoryLayout<Int16>.size
                let ptr = data.assumingMemoryBound(to: Int16.self)
                if channelsPerFrame <= 1 {
                    leftSamples.reserveCapacity(int16Count)
                    for i in 0..<int16Count { leftSamples.append(Float(ptr[i]) / 32768.0) }
                    rightSamples = leftSamples
                } else {
                    let frameCount = int16Count / channelsPerFrame
                    leftSamples.reserveCapacity(frameCount)
                    rightSamples.reserveCapacity(frameCount)
                    for i in 0..<frameCount {
                        leftSamples.append(Float(ptr[i * channelsPerFrame]) / 32768.0)
                        rightSamples.append(Float(ptr[i * channelsPerFrame + 1]) / 32768.0)
                    }
                }
            } else if isInt32 {
                let int32Count = byteCount / MemoryLayout<Int32>.size
                let ptr = data.assumingMemoryBound(to: Int32.self)
                if channelsPerFrame <= 1 {
                    leftSamples.reserveCapacity(int32Count)
                    for i in 0..<int32Count { leftSamples.append(Float(ptr[i]) / 2147483648.0) }
                    rightSamples = leftSamples
                } else {
                    let frameCount = int32Count / channelsPerFrame
                    leftSamples.reserveCapacity(frameCount)
                    rightSamples.reserveCapacity(frameCount)
                    for i in 0..<frameCount {
                        leftSamples.append(Float(ptr[i * channelsPerFrame]) / 2147483648.0)
                        rightSamples.append(Float(ptr[i * channelsPerFrame + 1]) / 2147483648.0)
                    }
                }
            } else {
                return nil
            }
        } else {
            return nil
        }

        return (leftSamples, rightSamples)
    }
}
