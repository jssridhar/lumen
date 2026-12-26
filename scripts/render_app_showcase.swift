import SwiftUI
import AppKit
import Foundation

// Preview-only shim types mirroring LumenApp.swift so real SwiftUI views render with 100% DemoData.
enum DashboardTab: String, CaseIterable, Identifiable {
    case ai = "AI Usage"
    case system = "System"
    case screenTime = "Screen Time"
    case overview = "Storage"
    case hogs = "Space Hogs"
    case reclaim = "Quick Wins"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .ai:       return "sparkles"
        case .system:   return "cpu"
        case .screenTime: return "hourglass"
        case .overview: return "internaldrive"
        case .hogs:     return "chart.bar.xaxis"
        case .reclaim:  return "wand.and.stars"
        case .settings: return "gearshape"
        }
    }
}

struct TerminalCommandRequest: Identifiable, Sendable {
    let id = UUID()
    let title: String
    let command: String
    let workingDirectory: String?
    let isDestructive: Bool
    let safetyNote: String
}

@MainActor
final class AppState: ObservableObject {
    @Published var snapshot: StorageSnapshot
    @Published var history: [HistoryPoint]
    @Published var isScanning: Bool = false
    @Published var scanStatusText: String = "Updated just now"
    @Published var selectedTab: DashboardTab = .overview
    @Published var selectedCategory: StorageCategoryKind? = nil
    @Published var hasFullDiskAccess: Bool = true
    @Published var isDemoMode: Bool = false
    @Published var dismissedPermissionBanner: Bool = true
    @Published var pendingTerminalCommand: TerminalCommandRequest? = nil
    @Published var hasCompletedOnboarding: Bool = true
    @Published var scanIntervalMinutes: Int = 15
    @Published var launchAtLogin: Bool = true

    init(snapshot: StorageSnapshot, history: [HistoryPoint]) {
        self.snapshot = snapshot
        self.history = history
    }

    var delta: DeltaInfo? {
        SharedStore.computeDelta(history: history, currentFree: snapshot.freeBytes)
    }

    func triggerDeepScan(force: Bool) {}
    func refreshPermissionStatus(rescanIfGranted: Bool) {}
    func enableDemoMode() {}
    func disableDemoMode() {}
    func completeOnboarding() {}
    func toggleLaunchAtLogin(_ enabled: Bool) {}
    func resolveExpandedPath(_ path: String) -> String { path }
    func revealInFinder(path: String) {}
    func openInTerminal(path: String) {}
    func requestRunInTerminal(title: String, command: String, workingDirectory: String? = nil, isDestructive: Bool? = nil, safetyNote: String? = nil) {}
    func executeInTerminal(_ req: TerminalCommandRequest) {}
    func revealAppInFinder() {}
    func openStorageSettings() {}
    func openFullDiskAccessSettings() {}
    func restartApp(reopenDashboard: Bool = true) {}
    func quitExplicitly() {}
    func copyToClipboard(_ text: String) {}
}

@MainActor
func renderPNG<V: View>(_ view: V, to url: URL, width: CGFloat, height: CGFloat, colorScheme: ColorScheme, scale: CGFloat = 2.0) throws {
    let wrapped = view
        .frame(width: width, height: height)
        .environment(\.colorScheme, colorScheme)
        .environment(\.controlActiveState, .key)
        .preferredColorScheme(colorScheme)

    let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
    let hosting = NSHostingView(rootView: wrapped)
    hosting.appearance = appearance
    hosting.frame = CGRect(x: 0, y: 0, width: width, height: height)

    let win = NSWindow(
        contentRect: CGRect(x: -4000, y: -4000, width: width, height: height),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    win.appearance = appearance
    win.contentView = hosting
    win.isOpaque = false
    win.backgroundColor = .clear
    win.makeKeyAndOrderFront(nil)

    // Let SwiftUI, AppKit NavigationSplitView, Charts, and Lists settle
    for _ in 0..<8 {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    let pixW = Int(width * scale)
    let pixH = Int(height * scale)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixW,
        pixelsHigh: pixH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "RenderError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed bitmap alloc"])
    }
    rep.size = NSSize(width: width, height: height)
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    win.orderOut(nil)

    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "RenderError", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed PNG encode"])
    }
    try png.write(to: url)
    print("Rendered \(url.lastPathComponent) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
}

struct MenuBarShowcaseFrame: View {
    @ObservedObject var state: AppState
    let darkBackdrop: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Simulated desktop & menu bar context showing anti-washout contrast
            LinearGradient(
                colors: darkBackdrop
                    ? [Color(hex: "#070B14"), Color(hex: "#111A2E"), Color(hex: "#09131F")]
                    : [Color(hex: "#DDE6F5"), Color(hex: "#EEF2FA"), Color(hex: "#D6E2F0")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Subtle simulated background window chrome to prove zero Liquid Glass bleed-through
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(Color.red.opacity(0.65)).frame(width: 9, height: 9)
                    Circle().fill(Color.yellow.opacity(0.65)).frame(width: 9, height: 9)
                    Circle().fill(Color.green.opacity(0.65)).frame(width: 9, height: 9)
                    Text("Terminal — zsh")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(darkBackdrop ? Color.white.opacity(0.42) : Color.black.opacity(0.42))
                        .padding(.leading, 8)
                }
                .padding(.top, 10)
                .padding(.horizontal, 12)
                ForEach(0..<12, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(darkBackdrop ? Color.white.opacity(idx % 3 == 0 ? 0.14 : 0.06) : Color.black.opacity(idx % 3 == 0 ? 0.10 : 0.05))
                        .frame(width: CGFloat(140 + ((idx * 37) % 180)), height: 7)
                        .padding(.horizontal, 14)
                }
                Spacer()
            }
            .frame(width: 460, height: 560)
            .background(RoundedRectangle(cornerRadius: 12).fill(darkBackdrop ? Color(hex: "#0D1117").opacity(0.88) : Color.white.opacity(0.75)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(darkBackdrop ? Color.white.opacity(0.10) : Color.black.opacity(0.10), lineWidth: 1))
            .position(x: 190, y: 340)

            // Top macOS menu bar strip
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "apple.logo").font(.system(size: 12))
                    Text("Lumen").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "internaldrive.fill")
                            .foregroundStyle(AdaptiveTone.critical.accent)
                        Text("68.4 GB")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(darkBackdrop ? Color.white.opacity(0.16) : Color.black.opacity(0.10)))
                    Text("Thu 4:12 PM").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(darkBackdrop ? Color.white.opacity(0.92) : Color(hex: "#0F172A"))
                .padding(.horizontal, 18)
                .frame(height: 28)
                .background(darkBackdrop ? Color(hex: "#0B0F19").opacity(0.90) : Color.white.opacity(0.86))

                Spacer()
            }

            // Real MenuBarPopoverView
            MenuBarPopoverView(state: state) { _, _ in }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(darkBackdrop ? Color(hex: "#2D3343") : Color(hex: "#CBD5E1"), lineWidth: 1))
                .shadow(color: Color.black.opacity(darkBackdrop ? 0.55 : 0.22), radius: 26, x: 0, y: 12)
                .padding(.top, 38)
                .padding(.trailing, 34)
        }
        .frame(width: 560, height: 730)
    }
}

/// Window only, transparent around it, with traffic lights: for the website, which adds its own stage and shadow.
struct MarketingWindow<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let content: Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                // Unified toolbar strip, as the real window has
                Rectangle().fill(scheme == .dark ? Color(hex: "#232325") : Color(hex: "#EDEDEF")).frame(height: 40)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color(nsColor: .separatorColor)).frame(height: 0.5) }
                content
            }
            HStack(spacing: 8) {
                Circle().fill(Color(hex: "#FF5F57"))
                Circle().fill(Color(hex: "#FEBC2E"))
                Circle().fill(Color(hex: "#28C840"))
            }
            .frame(height: 12)
            .frame(width: 52)
            .padding(.leading, 16)
            .padding(.top, 14)
        }
        .frame(width: 1240, height: 800)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.12), lineWidth: 1))
    }
}

struct DashboardWindowFrame<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let content: Content

    var body: some View {
        ZStack {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(hex: "#05080F"), Color(hex: "#0E1526")]
                    : [Color(hex: "#DCE4F2"), Color(hex: "#EDF1F8")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(spacing: 0) {
                content
            }
            .frame(width: 1080, height: 716)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 1))
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.52 : 0.16), radius: 26, x: 0, y: 14)
        }
        .frame(width: 1136, height: 772)
    }
}

struct SocialPreviewBanner: View {
    let snapshot: StorageSnapshot
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#070B14"), Color(hex: "#101829"), Color(hex: "#14102A")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(RadialGradient(colors: [AdaptiveTone.violet.accent.opacity(0.28), .clear], center: .center, startRadius: 10, endRadius: 280))
                .frame(width: 560, height: 560)
                .offset(x: -360, y: -60)
            Circle()
                .fill(RadialGradient(colors: [AdaptiveTone.teal.accent.opacity(0.22), .clear], center: .center, startRadius: 10, endRadius: 260))
                .frame(width: 520, height: 520)
                .offset(x: 420, y: 140)

            HStack(spacing: 48) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        DPAppGlyph(size: 72)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lumen")
                                .font(.system(size: 52, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                            Text("for macOS")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Color(hex: "#94A3B8"))
                        }
                    }
                    Text("Live APFS Desktop Widgets,\nMenu Bar & Storage Intelligence.")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#E2E8F0"))
                        .lineSpacing(4)

                    HStack(spacing: 10) {
                        DPBadge(text: "100% Private · Zero Network", tone: .positive)
                        DPBadge(text: "Read-Only", tone: .info)
                        DPBadge(text: "MIT Open Source", tone: .violet)
                    }
                    .environment(\.colorScheme, .dark)
                }
                Spacer()
                // Clean hero storage card snippet
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Macintosh HD")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        Spacer()
                        DPBadge(text: "+18.4 GB (1h)", tone: .positive, compact: true)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ByteFmt.format(snapshot.freeBytes))
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text("free")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color(hex: "#94A3B8"))
                    }
                    SegmentedStorageBar(snapshot: snapshot, height: 12)
                    VStack(spacing: 8) {
                        ForEach(snapshot.topHogs.prefix(3)) { hog in
                            HStack(spacing: 8) {
                                Circle().fill(hog.smartTag.map(DPColors.tone(for:))?.accent ?? hog.category.color).frame(width: 7, height: 7)
                                Text(hog.pinpointedTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(Color(hex: "#F1F5F9"))
                                    .lineLimit(1)
                                Spacer()
                                Text(ByteFmt.format(hog.bytes))
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color(hex: "#CBD5E1"))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .padding(24)
                .frame(width: 390)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(hex: "#151B29").opacity(0.96)))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color(hex: "#283248"), lineWidth: 1.5))
                .shadow(color: Color.black.opacity(0.55), radius: 30, x: 0, y: 18)
                .environment(\.colorScheme, .dark)
            }
            .padding(.horizontal, 68)
        }
        .frame(width: 1280, height: 640)
    }
}

@main
struct AppShowcaseRenderer {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            fputs("Usage: render_app_showcase <assets-dir>\n", stderr)
            exit(2)
        }
        let assetsDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let shotsDir = assetsDir.appendingPathComponent("screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)

        // Ensure NSApplication exists for NSHostingView / NSWindow rendering of AppKit controls & NavigationSplitView
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)

        let snap = DemoData.snapshot
        let hist = DemoData.history
        AIUsageStore.shared.injectPreview(DemoAI.summary())
        DemoAI.injectSystem()
        DemoAI.injectScreenTime()
        LocalIntelligence.shared.injectPreview(status: .unsupportedOS)
        for (tab, file, scheme) in [(DashboardTab.screenTime, "dashboard-screen-time-dark.png", ColorScheme.dark), (.screenTime, "dashboard-screen-time-light.png", .light),
                                    (.settings, "dashboard-settings-light.png", .light), (.settings, "dashboard-settings-dark.png", .dark)] {
            let st = AppState(snapshot: snap, history: hist)
            st.selectedTab = tab
            try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: st, onShowOnboarding: {})),
                          to: shotsDir.appendingPathComponent(file), width: 1136, height: 772, colorScheme: scheme)
        }

        // Website renders: bare windows on a transparent background (synthetic data)
        let marketingDir = assetsDir.appendingPathComponent("marketing", isDirectory: true)
        try FileManager.default.createDirectory(at: marketingDir, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            let tag = scheme == .dark ? "dark" : "light"
            for (tab, name) in [(DashboardTab.ai, "ai-usage"), (.system, "system"), (.screenTime, "screen-time"),
                                (.overview, "storage"), (.hogs, "space-hogs"), (.reclaim, "quick-wins"), (.settings, "settings")] {
                let st = AppState(snapshot: snap, history: hist)
                st.selectedTab = tab
                try renderPNG(MarketingWindow(content: DashboardView(state: st, onShowOnboarding: {})),
                              to: marketingDir.appendingPathComponent("\(name)-\(tag).png"), width: 1240, height: 800, colorScheme: scheme)
            }
            let popState = AppState(snapshot: snap, history: hist)
            let pop = MenuBarPopoverView(state: popState) { _, _ in }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(scheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 1))
                .fixedSize()
            try renderPNG(pop, to: marketingDir.appendingPathComponent("menu-bar-\(tag).png"), width: 360, height: 606, colorScheme: scheme)
            let onb = OnboardingView(state: AppState(snapshot: snap, history: hist)) {}
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            try renderPNG(onb, to: marketingDir.appendingPathComponent("welcome-\(tag).png"), width: 520, height: 460, colorScheme: scheme)
        }

        // Full-length AI Usage page for the website (synthetic data)
        for (file, scheme) in [("ai-usage-full-dark.png", ColorScheme.dark), ("ai-usage-full-light.png", .light)] {
            let page = AIUsagePage().padding(28).frame(width: 1100, height: 1860, alignment: .top).background(DPColors.windowCanvas(scheme))
            try renderPNG(page, to: shotsDir.appendingPathComponent(file), width: 1100, height: 1860, colorScheme: scheme)
        }

        // AI Usage and System pages (synthetic data)
        for (tab, file, scheme) in [(DashboardTab.ai, "dashboard-ai-usage-dark.png", ColorScheme.dark), (.ai, "dashboard-ai-usage-light.png", .light),
                                    (.system, "dashboard-system-dark.png", .dark), (.system, "dashboard-system-light.png", .light)] {
            let st = AppState(snapshot: snap, history: hist)
            st.selectedTab = tab
            try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: st)),
                          to: shotsDir.appendingPathComponent(file), width: 1136, height: 772, colorScheme: scheme)
        }

        // 1. Menu Bar Popover (Dark)
        let popDarkState = AppState(snapshot: snap, history: hist)
        try renderPNG(MenuBarShowcaseFrame(state: popDarkState, darkBackdrop: true),
                      to: shotsDir.appendingPathComponent("menubar-popover-dark.png"),
                      width: 560, height: 730, colorScheme: .dark)

        // 2. Menu Bar Popover (Light)
        let popLightState = AppState(snapshot: snap, history: hist)
        try renderPNG(MenuBarShowcaseFrame(state: popLightState, darkBackdrop: false),
                      to: shotsDir.appendingPathComponent("menubar-popover-light.png"),
                      width: 560, height: 730, colorScheme: .light)

        // 3. Dashboard Overview (Dark)
        let ovState = AppState(snapshot: snap, history: hist)
        ovState.selectedTab = .overview
        try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: ovState)),
                      to: shotsDir.appendingPathComponent("dashboard-overview.png"),
                      width: 1136, height: 772, colorScheme: .dark)

        // 4. Pinpointed Space Hogs (with 4K-Launch-Video expanded)
        let hogsState = AppState(snapshot: snap, history: hist)
        hogsState.selectedTab = .hogs
        hogsState.selectedCategory = nil
        try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: hogsState, initialExpandedHogIDs: ["demo-video"])),
                      to: shotsDir.appendingPathComponent("dashboard-hogs.png"),
                      width: 1136, height: 772, colorScheme: .dark)

        // 5. Differentiated macOS & VM Breakdown
        let sysState = AppState(snapshot: snap, history: hist)
        sysState.selectedTab = .hogs
        sysState.selectedCategory = .system
        try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: sysState)),
                      to: shotsDir.appendingPathComponent("dashboard-system-breakdown.png"),
                      width: 1136, height: 772, colorScheme: .dark)

        // 6. Reclaimable Quick Wins (Light Mode proof + Run in Terminal buttons)
        let recState = AppState(snapshot: snap, history: hist)
        recState.selectedTab = .reclaim
        try renderPNG(DashboardWindowFrame(title: "Lumen", content: DashboardView(state: recState)),
                      to: shotsDir.appendingPathComponent("dashboard-reclaim.png"),
                      width: 1136, height: 772, colorScheme: .light)

        // 7. Onboarding Privacy & Access screen
        let onbState = AppState(snapshot: snap, history: hist)
        let onbFrame = ZStack {
            LinearGradient(colors: [Color(hex: "#080D18"), Color(hex: "#131C30")], startPoint: .topLeading, endPoint: .bottomTrailing)
            OnboardingView(state: onbState) {}
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: "#283248"), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.5), radius: 28, x: 0, y: 14)
        }
        .frame(width: 680, height: 610)
        try renderPNG(onbFrame, to: shotsDir.appendingPathComponent("onboarding-access.png"),
                      width: 680, height: 610, colorScheme: .dark)

        // 8. GitHub Social Preview Banner (1280x640 at 1x)
        try renderPNG(SocialPreviewBanner(snapshot: snap),
                      to: assetsDir.appendingPathComponent("social-preview.png"),
                      width: 1280, height: 640, colorScheme: .dark, scale: 1.0)
    }
}
