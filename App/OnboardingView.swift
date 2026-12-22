import SwiftUI

struct OnboardingView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    let onFinish: () -> Void
    @State private var step: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            // Top step progress header
            HStack(spacing: 12) {
                DPAppGlyph(size: 28)
                Text("DiskPulse")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= step ? AdaptiveTone.info.accent : DPColors.trackFill(scheme))
                            .frame(width: idx == step ? 22 : 8, height: 5)
                            .animation(.easeInOut(duration: 0.22), value: step)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 16)

            Divider().overlay(DPColors.divider(scheme))

            // Main step content
            Group {
                switch step {
                case 0:
                    welcomeStep
                case 1:
                    permissionsStep
                default:
                    widgetStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 30)
            .padding(.vertical, 22)

            Divider().overlay(DPColors.divider(scheme))

            // Footer Navigation
            HStack(spacing: 12) {
                if step > 0 {
                    Button("Back") {
                        withAnimation(.easeInOut(duration: 0.2)) { step -= 1 }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                } else {
                    Button("Try Demo Mode") {
                        state.enableDemoMode()
                        state.completeOnboarding()
                        onFinish()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                Spacer()

                if step < 2 {
                    if step == 1 && !state.hasFullDiskAccess {
                        Button("Skip for Now") {
                            withAnimation(.easeInOut(duration: 0.2)) { step = 2 }
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                    }
                    Button(step == 0 ? "Get Started" : "Continue") {
                        withAnimation(.easeInOut(duration: 0.2)) { step += 1 }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    Button("Open Dashboard") {
                        state.completeOnboarding()
                        onFinish()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(width: 600, height: 540)
        .background(DPColors.windowCanvas(scheme))
    }

    // MARK: - Step 1: Welcome & Privacy

    private var welcomeStep: some View {
        VStack(spacing: 20) {
            DPAppGlyph(size: 76)
                .shadow(color: AdaptiveTone.violet.accent.opacity(0.28), radius: 18, x: 0, y: 8)

            VStack(spacing: 6) {
                Text("Instant Mac storage clarity — 100% private.")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                    .multilineTextAlignment(.center)
                Text("Pinpoints real space hogs, differentiates macOS & VM storage, and puts live APFS metrics on your Desktop & Menu Bar.")
                    .font(.callout)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            HStack(alignment: .top, spacing: 12) {
                TrustCard(
                    symbol: "wifi.slash",
                    tone: .positive,
                    title: "100% Offline",
                    detail: "Zero network entitlements, zero telemetry, zero accounts."
                )
                TrustCard(
                    symbol: "lock.shield.fill",
                    tone: .info,
                    title: "Read-Only Always",
                    detail: "Never reads file contents and never auto-deletes files."
                )
                TrustCard(
                    symbol: "internaldrive.fill",
                    tone: .violet,
                    title: "APFS Accurate",
                    detail: "Real allocated blocks, skipping cloud-only Drive & iCloud stubs."
                )
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)

            HStack(spacing: 8) {
                DPBadge(text: "Open Source · MIT", tone: .neutral, compact: false)
                DPBadge(text: "macOS 14+ · Native Swift", tone: .teal, compact: false)
            }
        }
    }

    // MARK: - Step 2: Optional Full Disk Access

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Folder Access (Optional)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("DiskPulse works immediately in Standard Mode. Grant Full Disk Access only if you want Trash, Mail, and protected folders measured accurately.")
                        .font(.callout)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
                Spacer()
                DPBadge(
                    text: state.hasFullDiskAccess ? "Full Disk Access ✓" : "Standard Mode",
                    tone: state.hasFullDiskAccess ? .positive : .neutral
                )
            }

            HStack(alignment: .top, spacing: 12) {
                ModeComparisonCard(
                    title: "Standard Mode",
                    badgeText: "Ready Now",
                    badgeTone: .info,
                    items: [
                        "APFS capacity, VM Swap & Purgeable",
                        "Applications, Caches & Simulator Runtimes",
                        "Projects & ~/Documents (prompts once)",
                        "Shows protected OS bucket honestly",
                    ]
                )
                ModeComparisonCard(
                    title: "Full Disk Access",
                    badgeText: "Optional",
                    badgeTone: .positive,
                    items: [
                        "Everything in Standard Mode",
                        "Measures ~/.Trash accurately",
                        "Includes Mail, Safari & Messages sizes",
                        "Minimizes unexplained Protected OS data",
                    ]
                )
            }

            HStack(spacing: 10) {
                Button {
                    state.openFullDiskAccessSettings()
                } label: {
                    Label("Open Full Disk Access Settings", systemImage: "gearshape.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button {
                    state.revealAppInFinder()
                } label: {
                    Label("Reveal DiskPulse.app", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button {
                    state.refreshPermissionStatus(rescanIfGranted: true)
                } label: {
                    Label("Check Status", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    state.restartApp(reopenDashboard: true)
                } label: {
                    Label("Restart to Apply", systemImage: "power")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.top, 2)

            Text("Tip: Click \"Reveal DiskPulse.app\" and drag it into Privacy & Security → Full Disk Access, then switch the toggle on.")
                .font(.caption)
                .foregroundStyle(DPColors.tertiaryInk(scheme))
        }
    }

    // MARK: - Step 3: Desktop Widgets & Launch at Login

    private var widgetStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add Live Widgets to Your Desktop")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                Text("Keep free space, trend sparklines, and top space hogs visible without opening an app.")
                    .font(.callout)
                    .foregroundStyle(DPColors.secondaryInk(scheme))
            }

            HStack(spacing: 16) {
                // Miniature stylized widget preview
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: "#0D1117"), Color(hex: "#151D2E")], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 82, height: 82)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                        Circle()
                            .stroke(Color.white.opacity(0.12), lineWidth: 6)
                            .frame(width: 48, height: 48)
                        Circle()
                            .trim(from: 0, to: 0.78)
                            .stroke(AdaptiveTone.warning.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 48, height: 48)
                        Text("68G")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Circle().fill(AdaptiveTone.violet.accent).frame(width: 6, height: 6)
                            RoundedRectangle(cornerRadius: 2).fill(AdaptiveTone.violet.accent).frame(width: 62, height: 5)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(AdaptiveTone.warning.accent).frame(width: 6, height: 6)
                            RoundedRectangle(cornerRadius: 2).fill(AdaptiveTone.warning.accent).frame(width: 46, height: 5)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(AdaptiveTone.info.accent).frame(width: 6, height: 6)
                            RoundedRectangle(cornerRadius: 2).fill(AdaptiveTone.info.accent).frame(width: 34, height: 5)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(AdaptiveTone.teal.accent).frame(width: 6, height: 6)
                            RoundedRectangle(cornerRadius: 2).fill(AdaptiveTone.teal.accent).frame(width: 24, height: 5)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: "#0D1117"), Color(hex: "#151D2E")], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .dpCard(cornerRadius: 14, padding: 14, elevated: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                OnboardingStepLine(number: "1", text: "Right-click any empty spot on your macOS Desktop.")
                OnboardingStepLine(number: "2", text: "Choose Edit Widgets… from the context menu.")
                OnboardingStepLine(number: "3", text: "Search for DiskPulse and drag Small, Medium, or Large onto your Desktop.")
            }

            Toggle(isOn: Binding(
                get: { state.launchAtLogin },
                set: { state.toggleLaunchAtLogin($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Launch DiskPulse at login")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Text("Keeps your Menu Bar gauge and Desktop Widgets silently fresh.")
                        .font(.caption)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                }
            }
            .toggleStyle(.switch)
            .padding(12)
            .dpCard(cornerRadius: 12, padding: 12)
        }
    }
}

private struct TrustCard: View {
    @Environment(\.colorScheme) private var scheme
    let symbol: String
    let tone: AdaptiveTone
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tone.ink(for: scheme))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tone.badgeFill(for: scheme)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tone.badgeStroke(for: scheme), lineWidth: 1))
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(DPColors.primaryInk(scheme))
            Text(detail)
                .font(.caption)
                .foregroundStyle(DPColors.secondaryInk(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dpCard(cornerRadius: 12, padding: 14)
    }
}

private struct ModeComparisonCard: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let badgeText: String
    let badgeTone: AdaptiveTone
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DPColors.primaryInk(scheme))
                Spacer()
                DPBadge(text: badgeText, tone: badgeTone, compact: true)
            }
            ForEach(items, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(badgeTone.ink(for: scheme))
                        .padding(.top, 2)
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dpCard(cornerRadius: 12, padding: 14)
    }
}

private struct OnboardingStepLine: View {
    @Environment(\.colorScheme) private var scheme
    let number: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(AdaptiveTone.info.accent))
            Text(text)
                .font(.callout)
                .foregroundStyle(DPColors.primaryInk(scheme))
        }
    }
}
