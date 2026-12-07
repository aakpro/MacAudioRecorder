import SwiftUI
import InternalSoundRecorderCore

public struct PermissionBannerView: View {
    @ObservedObject var permissionManager: PermissionManager

    public init(permissionManager: PermissionManager) {
        self.permissionManager = permissionManager
    }

    public var body: some View {
        if !permissionManager.hasScreenCapturePermission {
            screenCaptureBanner
        }
    }

    private var screenCaptureBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Permission Required")
                        .font(.headline)
                        .foregroundColor(.primary)
                    Text("macOS requires 'Screen & System Audio Recording' (top list, not 'System Audio Recording Only') to capture internal audio without virtual drivers.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if permissionManager.needsResetOrRelaunch {
                Text(
                    permissionManager.lastResetFailed
                        ? "Automatic reset was blocked. In System Settings, select InternalSoundRecorder.app, remove it with '−', re-add it with '+', then relaunch."
                        : "Already toggled ON? An older build's signature may still be saved. Remove it with '−' in System Settings and re-add it, or click Reset & Relaunch."
                )
                .font(.caption2)
                .foregroundColor(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Button(action: {
                    permissionManager.openSystemSettings()
                }) {
                    Label("Open System Settings", systemImage: "gearshape")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)

                Button(action: {
                    permissionManager.checkPermission(fromUserAction: true)
                }) {
                    Text("Check Again")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }

            if permissionManager.needsResetOrRelaunch {
                HStack(spacing: 6) {
                    Button(action: {
                        permissionManager.resetAndRelaunch()
                    }) {
                        Label("Reset & Relaunch", systemImage: "arrow.counterclockwise")
                            .font(.caption2.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(action: {
                        permissionManager.relaunch()
                    }) {
                        Text("Relaunch")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
}
