import SwiftUI

struct WelcomeView: View {
    let onDone: () -> Void
    @State private var trusted = PermissionManager.isTrusted

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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

            HStack(spacing: 10) {
                Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(trusted ? .green : .orange)
                Text(trusted
                     ? "Accessibility access granted — you're ready."
                     : "Accessibility access is required to detect ⌥ while you drag.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if !trusted {
                    Button("Grant Access") {
                        PermissionManager.requestAccessibilityPrompt()
                        PermissionManager.openAccessibilitySettings()
                        trusted = PermissionManager.isTrusted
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
        .frame(width: 540, height: 460)
        .onAppear { trusted = PermissionManager.isTrusted }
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
