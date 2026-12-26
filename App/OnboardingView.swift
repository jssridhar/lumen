import SwiftUI
import AppKit

/// Two steps: what Lumen shows, then Full Disk Access. Access is detected automatically while the user is in System Settings.
struct OnboardingView: View {
    @ObservedObject var state: AppState
    let onFinish: () -> Void
    @State private var step = 0
    @State private var openedSettings = false
    @State private var poll: Timer?

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if step == 0 { welcome } else { access }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 40)
            .padding(.top, 36)

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
        }
        .frame(width: 520, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .onDisappear { poll?.invalidate() }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 22) {
            DPAppGlyph(size: 64)
            VStack(spacing: 6) {
                Text("Welcome to Lumen")
                    .font(.system(size: 22, weight: .semibold))
                Text("Your AI usage and your Mac, in the menu bar.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 14) {
                row("sparkles", .orange, "AI usage", "Tokens, cost and speed for Claude, Codex, Antigravity and more.")
                row("cpu", .blue, "System", "CPU, memory, network and the apps using them.")
                row("internaldrive", .purple, "Storage", "What's filling your disk and what's safe to clear.")
            }
            .frame(maxWidth: 380, alignment: .leading)
            Spacer(minLength: 0)
        }
    }

    private var access: some View {
        VStack(spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(state.hasFullDiskAccess ? Color.green.opacity(0.15) : Color.accentColor.opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: state.hasFullDiskAccess ? "checkmark.shield.fill" : "lock.shield")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(state.hasFullDiskAccess ? Color.green : Color.accentColor)
            }
            VStack(spacing: 6) {
                Text(state.hasFullDiskAccess ? "You're all set" : "Allow Full Disk Access")
                    .font(.system(size: 22, weight: .semibold))
                Text(state.hasFullDiskAccess
                     ? "Lumen can see your whole disk."
                     : "So Lumen can measure every folder. Nothing leaves your Mac.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if !state.hasFullDiskAccess {
                VStack(alignment: .leading, spacing: 10) {
                    numbered(1, "Click **Open System Settings**.")
                    numbered(2, "Turn on **Lumen** in the list.")
                    numbered(3, "Click **Quit & Reopen** if macOS asks—Lumen reopens automatically.")
                }
                .frame(maxWidth: 340, alignment: .leading)

                Button {
                    openSettings()
                } label: {
                    Text("Open System Settings").frame(minWidth: 180)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)

                if openedSettings {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Waiting for access…")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            Button("Lumen isn't in the list?") { state.revealAppInFinder() }
                                .buttonStyle(.link)
                                .font(.system(size: 12))
                                .help("Drag Lumen from Finder into the Full Disk Access list")
                            Button("Relaunch Now") { state.restartApp(reopenDashboard: true) }
                                .buttonStyle(.link)
                                .font(.system(size: 12))
                                .help("Relaunch Lumen to apply Full Disk Access if you clicked Later")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        HStack {
            if step == 1 {
                Button("Back") { step = 0 }
                    .buttonStyle(.borderless)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<2) { i in
                    Circle().fill(i == step ? Color.primary.opacity(0.7) : Color.primary.opacity(0.2)).frame(width: 6, height: 6)
                }
            }
            Spacer()
            if step == 0 {
                Button("Continue") { step = 1 }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            } else if state.hasFullDiskAccess {
                Button("Start Using Lumen") { finish() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            } else {
                Button("Not Now") { finish() }
                    .controlSize(.large)
            }
        }
    }

    // MARK: Pieces

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private func numbered(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            Text("\(n)")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(0.08)))
            Text(text).font(.system(size: 13))
        }
    }

    // MARK: Actions

    private func openSettings() {
        openedSettings = true
        state.openFullDiskAccessSettings()
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { t in
            Task { @MainActor in
                state.refreshPermissionStatus(rescanIfGranted: true)
                if state.hasFullDiskAccess {
                    t.invalidate()
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    private func finish() {
        poll?.invalidate()
        state.completeOnboarding()
        onFinish()
    }
}
