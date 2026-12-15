import SwiftUI

struct WelcomeView: View {
    let onDone: () -> Void
    @State private var trusted = PermissionManager.isTrusted
    @State private var screenRecording = PermissionManager.screenRecordingGranted

    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "command.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("QuickCast").font(.title.bold())
                    Text("A radial menu under your cursor").foregroundStyle(.secondary)
                }
            }

            gestureCard(
                icon: "cursorarrow.click.2",
                title: "Contextual ring",
                detail: "In Finder, drag a file (hold the mouse button down), then press ⌥ Option. Hover a segment and release Option to run it."
            )
            gestureCard(
                icon: "command.circle",
                title: "Quick Tools",
                detail: "Hold ⌥ Option + ⌘ Command with nothing selected."
            )

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Permissions").font(.headline)
                permissionRow(
                    title: "Accessibility",
                    detail: trusted ? "Granted" : "Required to detect ⌥ while dragging",
                    granted: trusted
                )
                permissionRow(
                    title: "Screen Recording",
                    detail: screenRecording ? "Granted" : "Used by the Screenshot tool",
                    granted: screenRecording
                )
                Text("First-run prompts also request Automation (Dark/Light, Lock, Mute, Mission Control) and access to Desktop / Documents / Downloads.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Grant All Access") {
                        PermissionManager.requestAllNow()
                    }
                    Button("Full Disk Access…") {
                        PermissionManager.openFullDiskAccessSettings()
                    }
                }
            }

            Spacer()

            HStack {
                Text("Everything runs locally on your Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 540)
        .onAppear { refresh() }
        .onReceive(timer) { _ in refresh() }
    }

    private func refresh() {
        trusted = PermissionManager.isTrusted
        screenRecording = PermissionManager.screenRecordingGranted
    }

    private func permissionRow(title: String, detail: String, granted: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
            Text(title).font(.callout.weight(.medium))
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func gestureCard(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 34)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}
