# Phase 3: Microphone and audio quality (v1.10.0)

**Goal:** correct microphone speed and pitch for every device, no hard clipping, and clean stems. This comes early because bad audio cannot be repaired later.

**Read:** `AudioMixer.swift`, `AudioCaptureService.swift`, `AudioMixerTests.swift`, `MockAudioGenerator.swift`, `RecordingSettings.swift`, `RecordingManager.swift` lines 107–180 and 335–385, `SettingsView.swift` (audio format section).

## 1. `Core/MicrophoneResampler.swift` (new)

```swift
public final class MicrophoneResampler {
    public init(targetSampleRate: Double)
    public func process(_ sampleBuffer: CMSampleBuffer) -> (left: [Float], right: [Float])?
    public func reset()
}
```
- Step 1, extract: **move** today's extraction code from `AudioMixer.ingestMicrophoneBuffer` here unchanged (Float32 and Int16, mono or stereo, interleaved or not; mono is copied to both sides). Add Int32 (divide by 2147483648). Any other format returns `nil`.
- Step 2, resample: if the source rate equals the target rate, return the samples untouched. Otherwise use one `AVAudioConverter` (Float32, 2 channels, non-interleaved, source rate to target rate), kept between buffers so there are no clicks. Output capacity: `ceil(n × target / source) + 64`. In the input block hand over the buffer once, then set `.noDataNow` and return `nil`.
- When the source rate changes, build a new converter. `reset()` drops it. No data returns `nil`.

Measured with this design: one second at 16, 24 or 44.1 kHz gives 47,952 to 47,982 frames and keeps 440 Hz.

## 2. `AudioMixer`

`init(systemVolume: Float = 1, micVolume: Float = 1, targetSampleRate: Double = 48_000)`. `ingestMicrophoneBuffer` uses the resampler. `reset()` also resets it. The capture queue is serial, but keep the resampler behind the existing lock or use it only from `ingestMicrophoneBuffer` and `reset()`. Change `reset()` to `reset(targetSampleRate: Double? = nil)`; `AudioCaptureService.startCapture` passes the sample rate it captures with. Keep the 4-second buffer, in frames of the target rate.

## 3. `SoftLimiter` (new, same folder)

```swift
public enum SoftLimiter { public static func apply(_ x: Float) -> Float }
```
`|x| <= 0.8` is returned unchanged. Above: `sign(x) × (0.8 + 0.2 × tanh((|x| − 0.8) / 0.2))`. Use it in all three mixing paths instead of `vDSP_vclip` and `max(-1, min(1, …))`. Add a fast path that skips samples at or below 0.8.

## 4. Clean stems

```swift
public extension CMSampleBuffer { func deepCopyPCM() -> CMSampleBuffer? }
```
Copy the data into a new block buffer and create a new ready sample buffer with the same format, sample count and timing entries. In `AudioCaptureService`, give the system-stem handler `sampleBuffer.deepCopyPCM() ?? sampleBuffer` **before** mixing, and only when a handler exists. `RecordingManager` passes `nil` handlers when there is no stem writer (start and recovery), so nothing is copied in the normal case.

## 5. Recording quality

```swift
public enum RecordingQuality: String, Codable, CaseIterable, Identifiable, Sendable { case music, meeting }
```
`music`: 2 channels, 256,000 bit/s (today's default, unchanged). `meeting`: 1 channel, 96,000 bit/s. Add `quality` to `RecordingSettings` as a computed property over `channelCount` and `aacBitRate`. In `SettingsView`, show a picker for M4A only, disabled while recording: "Music and system audio (stereo, 256 kbps)" and "Meetings (mono, 96 kbps, about 3× smaller)".

## Own tests to add

Int32 microphone input keeps its level. `quality` round trip on settings.

## Don't

Change the default quality. Touch transcription.

## User looks at once

Record a few seconds with AirPods or another headset microphone, if available: the voice has normal speed and pitch.

## Release notes: bullets

- Headset and Bluetooth microphones now record at the right speed and pitch.
- Loud moments are limited softly instead of clipping.
- The system-only stem no longer contains your microphone.
- New recording quality setting: meetings in mono are about three times smaller.

## Done when

`Scripts/check.sh 3` passes, the user says passed, v1.10.0 is a pre-release.
