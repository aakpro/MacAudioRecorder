import Foundation
import InternalSoundRecorderCore

struct EvalSegment: Encodable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

var model = "openai_whisper-base"
var outDir: String?
var language = "auto"
var files: [String] = []

var i = 1
let args = CommandLine.arguments
while i < args.count {
    switch args[i] {
    case "--model":
        i += 1
        guard i < args.count else { fputs("Missing value for --model\n", stderr); exit(1) }
        model = args[i]
    case "--out":
        i += 1
        guard i < args.count else { fputs("Missing value for --out\n", stderr); exit(1) }
        outDir = args[i]
    case "--language":
        i += 1
        guard i < args.count else { fputs("Missing value for --language\n", stderr); exit(1) }
        language = args[i]
    default:
        files.append(args[i])
    }
    i += 1
}

guard let outDir, !files.isEmpty else {
    fputs("Usage: TranscribeEval [--model <id>] [--language <code>] --out <folder> <files...>\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: outDir, isDirectory: true)
try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

let service = SpeechTranscriptionService()
let useApple = (model == "apple")
let selectedModel = WhisperModel(setting: model)
if !useApple {
    let installer = WhisperKitModelInstaller.shared
    if installer.installedFolder(for: selectedModel) == nil {
        print("Downloading \(selectedModel.engineName)...")
        _ = try await installer.download(selectedModel) { _ in }
        print("Downloaded \(selectedModel.engineName).")
    }
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

for path in files {
    let fileURL = URL(fileURLWithPath: path)
    let name = fileURL.deletingPathExtension().lastPathComponent
    let start = Date()
    let result: TranscriptionResult
    if useApple {
        guard #available(macOS 26.0, *) else {
            fputs("Apple Speech engine requires macOS 26+\n", stderr)
            exit(1)
        }
        let locale = name.hasPrefix("de") ? "de-DE" : "en-US"
        let (segments, coverage) = try await AppleSpeechEngine.transcribe(audioURL: fileURL, localeIdentifier: locale)
        result = TranscriptionResult(
            fullText: segments.map(\.text).joined(separator: " "),
            segments: segments,
            coverage: coverage
        )
    } else {
        result = try await service.transcribeWithWhisper(
            audioURL: fileURL,
            model: selectedModel,
            targetLanguage: language
        )
    }
    let elapsed = Date().timeIntervalSince(start)
    let payload = result.segments.filter { $0.isGap != true }.map { EvalSegment(start: $0.timestamp, end: $0.endTimestamp, text: $0.text) }
    try encoder.encode(payload).write(to: outURL.appendingPathComponent("\(name).json"))
    try result.srtFormat.write(to: outURL.appendingPathComponent("\(name).srt"), atomically: true, encoding: .utf8)
    let covPct = result.coverage.map { Int(($0 * 100.0).rounded()) } ?? 0
    let gapsLeft = result.segments.filter { $0.isGap == true }.count
    let gapsRecovered = result.recoveredGaps ?? 0
    print(String(format: "%@  segments=%d  coverage=%d%%  gaps=%d  recovered=%d  elapsed=%.2fs", name, result.segments.count, covPct, gapsLeft, gapsRecovered, elapsed))
}
