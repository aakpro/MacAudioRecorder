import SwiftUI
import AppKit
import InternalSoundRecorderCore

@main
struct InternalSoundRecorderApp: App {
    @StateObject private var manager = RecordingManager()

    init() {
        // Guarantee menu-bar accessory behavior even when launched directly as an SPM binary in Xcode
        NSApplication.shared.setActivationPolicy(.accessory)

        // Terminate any duplicate or stale background instances so only this active instance runs
        SingleInstanceManager.shared.enforceSingleInstance()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(manager: manager)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        HStack(spacing: 4) {
            if manager.status == .recording {
                Image(systemName: "record.circle.fill")
                    .foregroundColor(.red)
                Text(formatDuration(manager.recordedDuration))
                    .monospacedDigit()
                    .font(.system(size: 11, weight: .semibold))
            } else if manager.status == .paused {
                Image(systemName: "pause.circle.fill")
                    .foregroundColor(.orange)
            } else if manager.status == .recovering {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .foregroundColor(.yellow)
            } else {
                Image(systemName: "waveform")
            }
        }
        .task(priority: .utility) {
            let preferred = WhisperModel(setting: manager.settings.whisperModel)
            if WhisperKitModelInstaller.shared.installedFolder(for: preferred) != nil {
                await manager.modelManager.install(preferred)
            }
        }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = Int(duration)
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
