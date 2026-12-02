import Foundation
import AVFoundation

public struct AudioActivity: Equatable, Sendable {
    public let frameDuration: Double
    public let active: [Bool]
    public let noiseFloor: Float

    public var duration: Double {
        Double(active.count) * frameDuration
    }

    public var activeSeconds: Double {
        Double(active.reduce(0) { $0 + ($1 ? 1 : 0) }) * frameDuration
    }

    public init(frameDuration: Double, active: [Bool], noiseFloor: Float) {
        self.frameDuration = frameDuration
        self.active = active
        self.noiseFloor = noiseFloor
    }
}

public enum AudioActivityAnalyzer {
    public static func analyze(url: URL, frameDuration: Double = 0.5) throws -> AudioActivity {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let channels = max(1, Int(format.channelCount))
        let frameSamples = max(1, Int((sampleRate * frameDuration).rounded()))
        let framesPerChunk = max(1, Int((10.0 / frameDuration).rounded()))
        let chunkCapacity = AVAudioFrameCount(frameSamples * framesPerChunk)

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkCapacity) else {
            return activity(levels: [], frameDuration: frameDuration)
        }

        var levels: [Float] = []
        while file.framePosition < file.length {
            buffer.frameLength = 0
            try file.read(into: buffer, frameCount: chunkCapacity)
            let count = Int(buffer.frameLength)
            if count == 0 { break }
            guard let channelData = buffer.floatChannelData else { break }

            var offset = 0
            while offset < count {
                let end = min(count, offset + frameSamples)
                let len = end - offset
                if len < frameSamples / 2 && !levels.isEmpty {
                    break
                }
                var sumSq: Double = 0
                for i in offset..<end {
                    var sampleSum: Double = 0
                    for ch in 0..<channels {
                        sampleSum += Double(channelData[ch][i])
                    }
                    let avg = sampleSum / Double(channels)
                    sumSq += avg * avg
                }
                let rms = sqrt(sumSq / Double(len))
                let db: Float = rms <= 1e-6 ? -120.0 : Float(20.0 * log10(rms))
                levels.append(db)
                offset = end
            }
        }

        return activity(levels: levels, frameDuration: frameDuration)
    }

    public static func activity(levels: [Float], frameDuration: Double) -> AudioActivity {
        guard !levels.isEmpty else {
            return AudioActivity(frameDuration: frameDuration, active: [], noiseFloor: -120.0)
        }
        let sorted = levels.sorted()
        let p10 = sorted[sorted.count / 10]
        let noiseFloor = min(p10, -40.0)
        let active = levels.map { $0 > noiseFloor + 10.0 && $0 > -65.0 }
        return AudioActivity(frameDuration: frameDuration, active: active, noiseFloor: noiseFloor)
    }
}
