import XCTest
import CoreMedia
@testable import InternalSoundRecorderCore

// Part of the plan. Copy unchanged. Scripts/check.sh compares this file with docs/plan/acceptance.
final class P03AcceptanceTests: XCTestCase {

    /// Feeds one second of a 440 Hz tone and returns the resampled left and right channels.
    private func resampleOneSecond(rate: Double, chunk: Int) throws -> (left: [Float], right: [Float]) {
        let resampler = MicrophoneResampler(targetSampleRate: 48_000)
        var left: [Float] = []
        var right: [Float] = []
        for index in 0..<(Int(rate) / chunk) {
            let buffer = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
                frameCount: chunk, sampleRate: rate, channels: 1, frequency: 440,
                presentationTime: CMTime(value: Int64(index * chunk), timescale: CMTimeScale(rate))
            ))
            if let out = resampler.process(buffer) {
                left += out.left
                right += out.right
            }
        }
        return (left, right)
    }

    private func frequency(of samples: ArraySlice<Float>, rate: Double = 48_000) -> Double {
        let values = Array(samples)
        var crossings = 0
        for index in 1..<values.count where values[index - 1] < 0 && values[index] >= 0 { crossings += 1 }
        return Double(crossings) / (Double(values.count) / rate)
    }

    func testHeadsetMicrophonesKeepPitchAndLength() throws {
        for (rate, chunk) in [(16_000.0, 320), (24_000.0, 480), (44_100.0, 441)] {
            let (left, right) = try resampleOneSecond(rate: rate, chunk: chunk)
            XCTAssertEqual(left.count, right.count)
            XCTAssertEqual(Double(left.count), 48_000, accuracy: 480, "\(rate) Hz must stay one second long")
            XCTAssertEqual(frequency(of: left[4_800..<(left.count - 4_800)]), 440, accuracy: 5, "\(rate) Hz must keep its pitch")
        }
    }

    func testMatchingRatePassesThroughUnchanged() throws {
        let buffer = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
            frameCount: 1_024, sampleRate: 48_000, channels: 1, presentationTime: .zero
        ))
        let out = try XCTUnwrap(MicrophoneResampler(targetSampleRate: 48_000).process(buffer))
        XCTAssertEqual(out.left.count, 1_024)
        XCTAssertEqual(out.left, out.right)
        XCTAssertEqual(out.left[10], Float(sin(2.0 * .pi * 440.0 * 10.0 / 48_000.0) * 0.8), accuracy: 0.0001)
    }

    func testDeviceChangeWhileRecording() throws {
        let resampler = MicrophoneResampler(targetSampleRate: 48_000)
        let builtIn = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
            frameCount: 1_024, sampleRate: 48_000, channels: 1, presentationTime: .zero
        ))
        XCTAssertEqual(resampler.process(builtIn)?.left.count, 1_024)
        var headsetFrames = 0
        for index in 0..<50 {
            let headset = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
                frameCount: 320, sampleRate: 16_000, channels: 1,
                presentationTime: CMTime(value: Int64(index * 320), timescale: 16_000)
            ))
            headsetFrames += resampler.process(headset)?.left.count ?? 0
        }
        XCTAssertEqual(Double(headsetFrames), 48_000, accuracy: 480)
    }

    func testMixerUsesTheResampler() throws {
        let mixer = AudioMixer(systemVolume: 0, micVolume: 1)
        for index in 0..<50 {
            let mic = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(
                frameCount: 320, sampleRate: 16_000, channels: 1,
                presentationTime: CMTime(value: Int64(index * 320), timescale: 16_000)
            ))
            mixer.ingestMicrophoneBuffer(mic)
        }
        // One second of 16 kHz microphone audio must fill about 46 system buffers, not 15.
        var loudBuffers = 0
        for index in 0..<46 {
            let system = try XCTUnwrap(MockAudioGenerator.makeNonInterleavedAudioSampleBuffer(
                leftFrequency: 0, rightFrequency: 0,
                presentationTime: CMTime(value: Int64(index * 1_024), timescale: 48_000)
            ))
            if AudioLevelMeter().processSampleBuffer(mixer.mixSystemAudioBuffer(system)).peak > 0.5 { loudBuffers += 1 }
        }
        XCTAssertGreaterThanOrEqual(loudBuffers, 44)
    }

    func testLimiterLeavesNormalAudioAloneAndNeverExceedsFullScale() {
        for value: Float in [0, 0.1, -0.5, 0.8, -0.8] { XCTAssertEqual(SoftLimiter.apply(value), value, accuracy: 0.00001) }
        var previous: Float = 0
        for step in 1...400 {
            let input = Float(step) / 100
            let output = SoftLimiter.apply(input)
            XCTAssertLessThanOrEqual(output, 1.0)
            XCTAssertGreaterThanOrEqual(output, previous, "The limiter must never go down when the input goes up")
            XCTAssertEqual(SoftLimiter.apply(-input), -output, accuracy: 0.00001)
            previous = output
        }
        XCTAssertLessThan(SoftLimiter.apply(0.95), 0.95)
    }

    func testStemCopyDoesNotChangeWhenTheMixIsWritten() throws {
        let mixer = AudioMixer()
        let mic = try XCTUnwrap(MockAudioGenerator.makeAudioSampleBuffer(presentationTime: .zero))
        let system = try XCTUnwrap(MockAudioGenerator.makeNonInterleavedAudioSampleBuffer(
            leftFrequency: 0, rightFrequency: 0, presentationTime: .zero
        ))
        let stem = try XCTUnwrap(system.deepCopyPCM())
        mixer.ingestMicrophoneBuffer(mic)
        _ = mixer.mixSystemAudioBuffer(system)
        XCTAssertGreaterThan(AudioLevelMeter().processSampleBuffer(system).peak, 0.5)
        XCTAssertLessThan(AudioLevelMeter().processSampleBuffer(stem).peak, 0.001, "The system stem must not contain the microphone")
        XCTAssertEqual(CMSampleBufferGetPresentationTimeStamp(stem), CMSampleBufferGetPresentationTimeStamp(system))
        XCTAssertEqual(CMSampleBufferGetNumSamples(stem), CMSampleBufferGetNumSamples(system))
    }

    func testRecordingQualityPresets() {
        XCTAssertEqual(RecordingQuality.music.channelCount, 2)
        XCTAssertEqual(RecordingQuality.music.aacBitRate, 256_000)
        XCTAssertEqual(RecordingQuality.meeting.channelCount, 1)
        XCTAssertEqual(RecordingQuality.meeting.aacBitRate, 96_000)
        XCTAssertEqual(RecordingSettings.default.channelCount, 2, "The default must not change")
    }
}
