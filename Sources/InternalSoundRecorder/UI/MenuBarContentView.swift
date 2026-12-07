import SwiftUI
import AppKit
import InternalSoundRecorderCore

public struct MenuBarContentView: View {
    @ObservedObject var manager: RecordingManager
    @State private var showingSettings = false
    @State private var showingVolumeControls = false

    public init(manager: RecordingManager) {
        self.manager = manager
    }

    public var body: some View {
        VStack(spacing: 12) {
            // Header
            headerView

            // Meeting App Detection Notice
            if let meetingApp = manager.meetingDetector.detectedMeetingApp, manager.status == .idle {
                HStack(spacing: 6) {
                    Image(systemName: "video.fill")
                        .font(.caption2)
                        .foregroundColor(.green)
                    Text("\(meetingApp) active — ready to record")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.primary)
                    Spacer()
                }
                .padding(6)
                .background(Color.green.opacity(0.12))
                .cornerRadius(6)
            }

            // Permission Warning if missing
            if !manager.permissionManager.hasScreenCapturePermission {
                PermissionBannerView(permissionManager: manager.permissionManager)
            }

            // Visible Recording Error Banner
            if case .error(let errMsg) = manager.status {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundColor(.red)
                        .font(.caption)
                    Text(errMsg)
                        .font(.caption2)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(8)
                .background(Color.red.opacity(0.12))
                .cornerRadius(6)
            }

            // Turbo Model Prompt
            if manager.settings.transcriptionEngine == .whisper,
               WhisperModel(setting: manager.settings.whisperModel) == .turbo,
               manager.modelManager.state(of: .turbo) == .notInstalled,
               !manager.settings.turboPromptDismissed {
                HStack(spacing: 8) {
                    Text("Better transcription: download Large v3 Turbo (1.6 GB)")
                        .font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Download") {
                        Task { await manager.modelManager.install(.turbo) }
                    }
                    .controlSize(.mini)
                    Button("Not now") {
                        manager.settings.turboPromptDismissed = true
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(Color.accentColor.opacity(0.12))
                .cornerRadius(6)
            }

            // Transcription Notice / Error Banner
            if let err = manager.lastTranscriptionError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundColor(.orange)
                        .font(.caption)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Transcription Notice")
                            .font(.caption2.bold())
                        Text(err)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button(action: {
                        manager.clearTranscriptionError()
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(6)
            }

            // Live Audio Level & Waveform
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("System Audio Monitor")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    if manager.status == .recording {
                        Text(String(format: "%.0f dBFS", manager.audioLevels.decibels))
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
                AudioWaveformView(
                    levels: manager.audioLevels,
                    isRecording: manager.status == .recording
                )
            }

            // Two-Way Meeting Mode (Include My Voice)
            Toggle(isOn: $manager.settings.includeMicrophone) {
                HStack(spacing: 5) {
                    Image(systemName: manager.settings.includeMicrophone ? "mic.fill" : "mic.slash")
                        .foregroundColor(manager.settings.includeMicrophone ? .green : .secondary)
                        .font(.caption)
                    Text("Include My Voice (Two-Way Meeting Mode)")
                        .font(.caption.weight(.medium))
                }
            }
            .toggleStyle(.checkbox)
            .disabled(manager.status.isRecordingOrPaused || !AudioCaptureService.supportsMicrophoneCapture)

            if !AudioCaptureService.supportsMicrophoneCapture {
                Text("Recording your voice needs macOS 15 or later.")
                    .font(.caption2)
                    .foregroundColor(.orange)
            }

            // Audio Balance Controls
            volumeControlsSection

            // Recording Status, Counter & Markers
            if manager.status.isRecordingOrPaused {
                recordingMetricsView
                markerControlBar
            }

            // Controls (Start / Pause / Stop)
            controlsView

            Divider()

            // Recent Recordings Section
            recentRecordingsSection

            Divider()

            // Footer
            footerView
        }
        .padding(14)
        .frame(width: 360)
        .onAppear {
            manager.permissionManager.checkPermission()
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(manager: manager)
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack {
            Image(systemName: "waveform.circle.fill")
                .font(.title2)
                .foregroundColor(.accentColor)
            Text("MacAudioRecorder")
                .font(.headline)
            Spacer()
            statusBadge
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if manager.isTranscribing {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("TRANSCRIBING...")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.purple)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.purple.opacity(0.15))
            .cornerRadius(4)
        } else if manager.isWritingNotes {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("WRITING NOTES…")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.blue)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.blue.opacity(0.15))
            .cornerRadius(4)
        } else {
            switch manager.status {
            case .idle:
                if let err = manager.lastTranscriptionError {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.system(size: 9))
                        Text("Ready (Notes notice)")
                            .font(.caption2.weight(.semibold))
                    }
                    .help(err)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15))
                    .cornerRadius(4)
                } else {
                    Text("Ready")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.2))
                        .cornerRadius(4)
                }
            case .recording:
                HStack(spacing: 4) {
                    Circle().fill(Color.red).frame(width: 6, height: 6)
                    Text("REC")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.red)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.15))
                .cornerRadius(4)
            case .paused:
                Text("PAUSED")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15))
                    .cornerRadius(4)
            case .recovering:
                Text("RECOVERING...")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.yellow)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.yellow.opacity(0.15))
                    .cornerRadius(4)
            case .stopping:
                Text("SAVING...")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.2))
                    .cornerRadius(4)
            case .error(let msg):
                Text("Error")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.red)
                    .help(msg)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.red.opacity(0.15))
                    .cornerRadius(4)
            }
        }
    }

    // MARK: - Volume Controls

    private var volumeControlsSection: some View {
        DisclosureGroup(isExpanded: $showingVolumeControls) {
            VStack(spacing: 6) {
                HStack {
                    Image(systemName: "speaker.wave.2")
                        .font(.caption)
                        .frame(width: 16)
                    Slider(value: Binding(
                        get: { manager.settings.systemVolume },
                        set: { manager.updateVolumes(system: $0) }
                    ), in: 0.0...2.0, step: 0.05)
                    Text("\(Int(manager.settings.systemVolume * 100))%")
                        .font(.caption2.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }

                if manager.settings.includeMicrophone {
                    HStack {
                        Image(systemName: "mic")
                            .font(.caption)
                            .frame(width: 16)
                        Slider(value: Binding(
                            get: { manager.settings.microphoneVolume },
                            set: { manager.updateVolumes(mic: $0) }
                        ), in: 0.0...2.0, step: 0.05)
                        Text("\(Int(manager.settings.microphoneVolume * 100))%")
                            .font(.caption2.monospacedDigit())
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
            .padding(.top, 4)
        } label: {
            Text("Audio Balance & Gain")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - Recording Metrics & Markers

    private var recordingMetricsView: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("DURATION")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary)
                Text(formatDuration(manager.recordedDuration))
                    .font(.title2.monospacedDigit().bold())
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("FILE SIZE")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary)
                Text(ByteCountFormatter.string(fromByteCount: manager.currentFileSize, countStyle: .file))
                    .font(.subheadline.monospacedDigit().bold())
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private var markerControlBar: some View {
        HStack {
            Button(action: {
                manager.addMarker()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "bookmark.fill")
                        .foregroundColor(.yellow)
                        .font(.caption2)
                    Text("Add Marker (⌘M)")
                        .font(.caption.weight(.medium))
                }
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("m", modifiers: [.command])

            Spacer()

            if let last = manager.lastDroppedMarker {
                Text("Saved [\(last.formattedTimestamp)]")
                    .font(.caption2.bold())
                    .foregroundColor(.green)
            } else if !manager.activeMarkers.isEmpty {
                Text("\(manager.activeMarkers.count) markers")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Controls

    private var controlsView: some View {
        HStack(spacing: 12) {
            if manager.status == .idle || isCaseError(manager.status) {
                Button(action: {
                    Task {
                        try? await manager.startRecording()
                    }
                }) {
                    HStack {
                        Image(systemName: "record.circle.fill")
                            .font(.title3)
                            .foregroundColor(.red)
                        Text("Start Recording")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red.opacity(0.85))
                .keyboardShortcut("r", modifiers: [.command, .shift])
            } else {
                // Pause / Resume Button
                Button(action: {
                    if manager.status == .paused {
                        manager.resumeRecording()
                    } else {
                        manager.pauseRecording()
                    }
                }) {
                    Image(systemName: manager.status == .paused ? "play.fill" : "pause.fill")
                        .frame(width: 32, height: 28)
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("p", modifiers: [.command, .shift])

                // Stop & Save Button
                Button(action: {
                    Task {
                        _ = try? await manager.stopRecording()
                    }
                }) {
                    HStack {
                        Image(systemName: "stop.fill")
                            .foregroundColor(.white)
                        Text("Stop & Save")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }
    }

    // MARK: - Recent Recordings

    private var recentRecordingsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent Recordings")
                    .font(.subheadline.bold())
                Spacer()
                if !manager.recentRecordings.isEmpty {
                    Text("\(manager.recentRecordings.count)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if manager.recentRecordings.isEmpty {
                Text("No recordings yet. Recorded audio is automatically saved to your disk.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 4) {
                    ForEach(manager.recentRecordings.prefix(3)) { item in
                        recordingRow(item)
                    }
                }
            }
        }
    }

    private func recordingRow(_ item: RecordingItem) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .foregroundColor(.accentColor)
                .font(.caption)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.filename)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(item.formattedDuration)
                    Text("•")
                    Text(item.formattedSize)
                    Text("•")
                    Text(item.format.fileExtension.uppercased())
                }
                .font(.system(size: 10))
                .foregroundColor(.secondary)
            }

            Spacer()

            // Quick Actions: Notes (.md)
            if item.hasNotes {
                Button(action: {
                    NSWorkspace.shared.open(item.notesURL)
                }) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 13))
                        .foregroundColor(.purple)
                }
                .buttonStyle(.plain)
                .help("Open Meeting Notes (.md)")
            }

            // Quick Actions: Subtitles (.srt)
            if item.hasSubtitles {
                Button(action: {
                    NSWorkspace.shared.open(item.srtURL)
                }) {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 13))
                        .foregroundColor(.blue)
                }
                .buttonStyle(.plain)
                .help("Open Subtitles (.srt)")
            }

            // Quick Actions: Raw Transcript (.txt)
            if item.hasTranscript {
                Button(action: {
                    NSWorkspace.shared.open(item.transcriptURL)
                }) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open Transcript (.txt)")
            }

            // Play / Open Audio
            Button(action: {
                NSWorkspace.shared.open(item.url)
            }) {
                Image(systemName: "play.circle")
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)
            .help("Play recording")

            // Reveal in Finder
            Button(action: {
                manager.revealInFinder(url: item.url)
            }) {
                Image(systemName: "folder")
                    .font(.system(size: 14))
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
        }
        .padding(6)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack {
            Button(action: {
                manager.openSaveDirectory()
            }) {
                Image(systemName: "folder")
                Text("Recordings Folder")
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundColor(.secondary)

            Spacer()

            Button(action: {
                showingSettings = true
            }) {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundColor(.secondary)
            .help("Settings")

            Button(action: {
                NSApplication.shared.terminate(nil)
            }) {
                Text("Quit")
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundColor(.secondary)
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    private func isCaseError(_ s: RecordingStatus) -> Bool {
        if case .error = s { return true }
        return false
    }
}
