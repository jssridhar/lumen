import SwiftUI
import AppKit
import WidgetKit
import ServiceManagement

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
    @Published var scanStatusText: String = "Ready"
    @Published var selectedTab: DashboardTab = .ai
    @Published var selectedCategory: StorageCategoryKind? = nil
    @Published var hasFullDiskAccess: Bool = false
    @Published var isDemoMode: Bool = false
    @Published var dismissedPermissionBanner: Bool = false
    @Published var pendingTerminalCommand: TerminalCommandRequest? = nil
    @Published var hasCompletedOnboarding: Bool
    @Published var isDashboardOpen: Bool = false
    private(set) var isExplicitQuit: Bool = false
    private(set) var isTerminatingBySystem: Bool = false
    @Published var scanIntervalMinutes: Int {
        didSet {
            guard !isPreviewInstance else { return }
            UserDefaults.standard.set(scanIntervalMinutes, forKey: "scanIntervalMinutes")
            restartTimers()
        }
    }
    @Published var launchAtLogin: Bool = false

    let shouldAutoOpenOnboarding: Bool
    private let isDumpMode: Bool
    private let isPreviewInstance: Bool
    private var lightTimer: Timer?
    private var deepTimer: Timer?
    private var darwinToken: SharedStore.DarwinObserverToken?
    private var activeObserver: NSObjectProtocol?
    private var lastDeepScan: Date = .distantPast
    private var fdaSettingsOpenedAt: Date? = nil

    /// Preview-only initializer used by `scripts/render_showcase.swift` (zero live disk I/O or timers).
    init(previewSnapshot: StorageSnapshot, previewHistory: [HistoryPoint], isDemoMode: Bool = true) {
        self.snapshot = previewSnapshot
        self.history = previewHistory
        self.isDemoMode = isDemoMode
        self.hasFullDiskAccess = false
        self.hasCompletedOnboarding = true
        self.shouldAutoOpenOnboarding = false
        self.isDumpMode = false
        self.isPreviewInstance = true
        self.scanIntervalMinutes = 15
    }

    init() {
        self.isPreviewInstance = false
        let args = CommandLine.arguments
        let demoArg = args.contains("--demo")
        let noOnboardingArg = args.contains("--no-onboarding")
        var dumpPath: String? = nil
        if let idx = args.firstIndex(of: "--dump-json"), idx + 1 < args.count {
            dumpPath = args[idx + 1]
        }
        self.isDumpMode = (dumpPath != nil)

        var completed = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        let grantedNow = PermissionChecker.hasFullDiskAccess()
        if UserDefaults.standard.bool(forKey: "reopenAfterFDAGrant") {
            UserDefaults.standard.set(false, forKey: "reopenAfterFDAGrant")
            if grantedNow && !completed {
                completed = true
                UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
            }
        }
        self.hasCompletedOnboarding = completed
        self.shouldAutoOpenOnboarding = !completed && !noOnboardingArg && !self.isDumpMode
        self.hasFullDiskAccess = grantedNow

        let savedInterval = UserDefaults.standard.integer(forKey: "scanIntervalMinutes")
        self.scanIntervalMinutes = savedInterval > 0 ? savedInterval : 15

        if demoArg {
            self.isDemoMode = true
            self.snapshot = DemoData.snapshot
            self.history = DemoData.history
            self.scanStatusText = "Demo mode (synthetic data)"
            return
        }

        let existing = SharedStore.loadSnapshot()
        let live = SharedStore.readLiveVolumeStats()
        if var snap = existing {
            if let live {
                snap.freeBytes = live.freeBytes
                snap.totalBytes = live.totalBytes
                snap.usedBytes = live.usedBytes
                snap.purgeableBytes = live.purgeableBytes
                snap.volumeName = live.volumeName
            }
            self.snapshot = snap
        } else if let live {
            self.snapshot = StorageSnapshot(
                scannedAt: Date(),
                volumeName: live.volumeName,
                totalBytes: live.totalBytes,
                usedBytes: live.usedBytes,
                freeBytes: live.freeBytes,
                purgeableBytes: live.purgeableBytes,
                vmSwapBytes: 0,
                categories: [],
                topHogs: [],
                reclaimables: [],
                totalReclaimableBytes: 0,
                permissionWarnings: [],
                scanDurationSeconds: 0
            )
        } else {
            self.snapshot = DemoData.snapshot
        }

        self.history = SharedStore.loadHistory()
        if #available(macOS 13.0, *) {
            self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }

        if let dumpPath {
            let dumpURL = URL(fileURLWithPath: dumpPath)
            self.isScanning = true
            self.scanStatusText = "Scanning for JSON export…"
            Task.detached(priority: .utility) {
                DiskScanner.scan(previous: nil) { snap, _, isComplete in
                    if isComplete {
                        do {
                            try SharedStore.dumpSnapshot(snap, to: dumpURL)
                            exit(0)
                        } catch {
                            fputs("Failed to write JSON dump: \(error)\n", stderr)
                            exit(1)
                        }
                    }
                }
            }
            return
        }

        self.darwinToken = SharedStore.observeScanRequests { [weak self] in
            Task { @MainActor in
                self?.triggerDeepScan(force: true)
            }
        }

        self.activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissionStatus(rescanIfGranted: true)
            }
        }

        // First launch: nothing touches the disk until onboarding is done, so macOS shows one
        // Full Disk Access request instead of a prompt per folder.
        if hasCompletedOnboarding {
            restartTimers()
            triggerDeepScan(force: true)
        }
        SystemMonitor.shared.start()
        AIUsageStore.shared.start()
        ScreenTimeTracker.shared.start()
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    var delta: DeltaInfo? {
        SharedStore.computeDelta(history: history, currentFree: snapshot.freeBytes)
    }

    func completeOnboarding() {
        let first = !hasCompletedOnboarding
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        if first && !isPreviewInstance && !isDemoMode {
            restartTimers()
            triggerDeepScan(force: true)
        }
    }

    func enableDemoMode() {
        isDemoMode = true
        isScanning = false
        lightTimer?.invalidate()
        deepTimer?.invalidate()
        snapshot = DemoData.snapshot
        history = DemoData.history
        scanStatusText = "Demo mode (synthetic data)"
    }

    func disableDemoMode() {
        isDemoMode = false
        history = SharedStore.loadHistory()
        if let saved = SharedStore.loadSnapshot() {
            snapshot = saved
        }
        restartTimers()
        triggerDeepScan(force: true)
    }

    func refreshPermissionStatus(rescanIfGranted: Bool) {
        let wasGranted = hasFullDiskAccess
        let nowGranted = PermissionChecker.hasFullDiskAccess()
        hasFullDiskAccess = nowGranted
        if nowGranted {
            snapshot.permissionWarnings = []
            dismissedPermissionBanner = true
            if rescanIfGranted && !wasGranted && !isDemoMode {
                triggerDeepScan(force: true)
            }
        } else if !isDemoMode {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let blocked = PermissionChecker.blockedUserFolders(home: home)
            snapshot.permissionWarnings = blocked
            if blocked.isEmpty { dismissedPermissionBanner = true }
        }
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            } catch {
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            }
        }
    }

    func restartTimers() {
        lightTimer?.invalidate()
        deepTimer?.invalidate()
        guard !isDemoMode && !isDumpMode && !isPreviewInstance else { return }

        lightTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLiveStatsOnly()
            }
        }
        let intervalSec = max(300, TimeInterval(scanIntervalMinutes * 60))
        deepTimer = Timer.scheduledTimer(withTimeInterval: intervalSec, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.triggerDeepScan(force: false)
            }
        }
    }

    func refreshLiveStatsOnly() {
        guard !isDemoMode && !isPreviewInstance else { return }
        guard let live = SharedStore.readLiveVolumeStats() else { return }
        snapshot.freeBytes = live.freeBytes
        snapshot.usedBytes = live.usedBytes
        snapshot.totalBytes = live.totalBytes
        snapshot.purgeableBytes = live.purgeableBytes
        snapshot.volumeName = live.volumeName
        SharedStore.saveSnapshot(snapshot)
        history = SharedStore.appendHistory(freeBytes: live.freeBytes, usedBytes: live.usedBytes, purgeableBytes: live.purgeableBytes)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func triggerDeepScan(force: Bool) {
        guard !isDemoMode && !isDumpMode && !isPreviewInstance else { return }
        if isScanning { return }
        if !force && Date().timeIntervalSince(lastDeepScan) < 60 { return }
        isScanning = true
        scanStatusText = "Starting scan…"
        let previousSnapshot = self.snapshot

        Task.detached(priority: .utility) { [weak self] in
            let stateRef = self
            DiskScanner.scan(previous: previousSnapshot) { snap, statusText, isComplete in
                SharedStore.saveSnapshot(snap)
                let updatedHist: [HistoryPoint]
                if isComplete {
                    updatedHist = SharedStore.appendHistory(
                        freeBytes: snap.freeBytes,
                        usedBytes: snap.usedBytes,
                        purgeableBytes: snap.purgeableBytes,
                        at: snap.scannedAt
                    )
                } else {
                    updatedHist = SharedStore.loadHistory()
                }
                WidgetCenter.shared.reloadAllTimelines()
                Task { @MainActor in
                    guard let stateRef, !stateRef.isDemoMode else { return }
                    stateRef.snapshot = snap
                    stateRef.hasFullDiskAccess = PermissionChecker.hasFullDiskAccess()
                    if isComplete {
                        stateRef.history = updatedHist
                        stateRef.lastDeepScan = Date()
                        stateRef.isScanning = false
                        AIUsageScanner.releaseMemory()
                    }
                    stateRef.scanStatusText = statusText
                }
            }
        }
    }

    // MARK: - Finder & Terminal Actions (Zero Automation TCC Prompts)

    func resolveExpandedPath(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    func revealInFinder(path: String) {
        let full = resolveExpandedPath(path)
        let url = URL(fileURLWithPath: full)
        if FileManager.default.fileExists(atPath: full) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                NSWorkspace.shared.open(parent)
            }
        }
    }

    func openInTerminal(path: String) {
        let full = resolveExpandedPath(path)
        var isDir: ObjCBool = false
        let targetDir: String
        if FileManager.default.fileExists(atPath: full, isDirectory: &isDir) {
            targetDir = isDir.boolValue ? full : (full as NSString).deletingLastPathComponent
        } else {
            let parent = (full as NSString).deletingLastPathComponent
            targetDir = FileManager.default.fileExists(atPath: parent) ? parent : FileManager.default.homeDirectoryForCurrentUser.path
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-a", "Terminal", targetDir]
        try? proc.run()
    }

    func requestRunInTerminal(
        title: String,
        command: String,
        workingDirectory: String? = nil,
        isDestructive: Bool? = nil,
        safetyNote: String? = nil
    ) {
        let lower = command.lowercased()
        let detectedDestructive = isDestructive ?? (
            lower.contains("rm ") || lower.contains("prune") || lower.contains("delete") ||
            lower.contains("clean") || lower.contains("sudo ") || lower.contains("rmdir")
        )
        let note = safetyNote ?? (
            detectedDestructive
                ? "This command can remove files or require administrator confirmation. Review it carefully before running in Terminal.app."
                : "Read-only inspection command. Lumen will open Terminal.app so you can view full output."
        )
        pendingTerminalCommand = TerminalCommandRequest(
            title: title,
            command: command,
            workingDirectory: workingDirectory.map(resolveExpandedPath),
            isDestructive: detectedDestructive,
            safetyNote: note
        )
    }

    func executeInTerminal(_ req: TerminalCommandRequest) {
        pendingTerminalCommand = nil
        if isDemoMode {
            copyToClipboard(req.command)
            return
        }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumen-cmd-\(UUID().uuidString).command")
        let escapedCmd = req.command.replacingOccurrences(of: "'", with: "'\\''")
        var scriptLines: [String] = [
            "#!/usr/bin/env bash",
            "trap 'rm -f \"$0\"' EXIT",
            "echo '=== Lumen Terminal Command ==='",
            "echo '\(escapedCmd)'",
            "echo ''",
        ]
        if let wd = req.workingDirectory, !wd.isEmpty, FileManager.default.fileExists(atPath: wd) {
            let escapedWD = wd.replacingOccurrences(of: "'", with: "'\\''")
            scriptLines.append("cd '\(escapedWD)' || exit 1")
        }
        scriptLines.append(req.command)
        scriptLines.append("DP_RC=$?")
        scriptLines.append("echo ''")
        scriptLines.append("echo \"Finished (exit $DP_RC). Refreshing Lumen…\"")
        scriptLines.append("/usr/bin/open -g 'lumen://scan' >/dev/null 2>&1 || true")
        let script = scriptLines.joined(separator: "\n") + "\n"
        do {
            try script.write(to: tmpURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: Int16(0o700))], ofItemAtPath: tmpURL.path)
            NSWorkspace.shared.open(tmpURL)
        } catch {
            copyToClipboard(req.command)
        }
    }

    func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func openStorageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
            NSWorkspace.shared.open(url)
        }
    }

    func markDashboardVisible(_ visible: Bool) {
        isDashboardOpen = visible
        if visible {
            UserDefaults.standard.set(true, forKey: "reopenDashboardAfterRestart")
            UserDefaults.standard.synchronize()
        } else if !isTerminatingBySystem && !isExplicitQuit {
            UserDefaults.standard.set(false, forKey: "reopenDashboardAfterRestart")
            UserDefaults.standard.synchronize()
        }
    }

    func markTerminatingBySystem() {
        isTerminatingBySystem = true
        guard !isExplicitQuit else { return }
        let recentFDA = fdaSettingsOpenedAt.map { Date().timeIntervalSince($0) < 600 } ?? false
        if isDashboardOpen || recentFDA {
            UserDefaults.standard.set(true, forKey: "reopenDashboardAfterRestart")
            UserDefaults.standard.synchronize()
        }
        if recentFDA {
            // Clear so applicationShouldTerminate + applicationWillTerminate spawn the watcher only once.
            fdaSettingsOpenedAt = nil
            launchRelaunchHelper(reopenDashboard: true, onlyIfNotRunning: true)
        }
    }

    func openFullDiskAccessSettings() {
        fdaSettingsOpenedAt = Date()
        UserDefaults.standard.set(true, forKey: "reopenAfterFDAGrant")
        UserDefaults.standard.set(true, forKey: "reopenDashboardAfterRestart")
        UserDefaults.standard.synchronize()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func launchRelaunchHelper(reopenDashboard: Bool, onlyIfNotRunning: Bool) {
        let pid = "\(ProcessInfo.processInfo.processIdentifier)"
        let bundlePath = Bundle.main.bundleURL.path
        let openArgs: [String] = reopenDashboard ? ["--args", "--open-dashboard"] : ["--args", "--no-onboarding"]
        let script: String
        if onlyIfNotRunning {
            script = """
            pid="$1"; app="$2"; shift 2
            while kill -0 "$pid" 2>/dev/null; do sleep 0.1; done
            sleep 1.2
            if ! /usr/bin/pgrep -x Lumen >/dev/null 2>&1; then
                /usr/bin/open "$app" "$@"
            fi
            """
        } else {
            script = """
            pid="$1"; app="$2"; shift 2
            while kill -0 "$pid" 2>/dev/null; do sleep 0.1; done
            sleep 0.2
            /usr/bin/open "$app" "$@"
            """
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script, "sh", pid, bundlePath] + openArgs
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
    }

    func restartApp(reopenDashboard: Bool = true) {
        isExplicitQuit = true
        fdaSettingsOpenedAt = nil
        UserDefaults.standard.set(reopenDashboard, forKey: "reopenDashboardAfterRestart")
        UserDefaults.standard.synchronize()
        launchRelaunchHelper(reopenDashboard: reopenDashboard, onlyIfNotRunning: false)
        NSApp.terminate(nil)
    }

    func quitExplicitly() {
        isExplicitQuit = true
        UserDefaults.standard.set(false, forKey: "reopenDashboardAfterRestart")
        UserDefaults.standard.synchronize()
        NSApp.terminate(nil)
    }

    func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var openDashboardHandler: (() -> Void)?
    var openOnboardingHandler: (() -> Void)?
    var pendingOpenDashboard: Bool = false
    var pendingOpenOnboarding: Bool = false

    func flushPendingWindows() {
        if pendingOpenDashboard, let openDashboardHandler {
            pendingOpenDashboard = false
            NSApp.setActivationPolicy(.regular)
            openDashboardHandler()
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        if pendingOpenOnboarding, let openOnboardingHandler {
            pendingOpenOnboarding = false
            NSApp.setActivationPolicy(.regular)
            openOnboardingHandler()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let args = CommandLine.arguments
        let isDump = args.contains("--dump-json")
        let noOnboarding = args.contains("--no-onboarding")
        let completedOnboarding = UserDefaults.standard.bool(forKey: "hasCompletedOnboarding")
        let shouldReopenDash = args.contains("--open-dashboard")
            || UserDefaults.standard.bool(forKey: "reopenDashboardAfterRestart")
        if shouldReopenDash {
            UserDefaults.standard.set(false, forKey: "reopenDashboardAfterRestart")
            UserDefaults.standard.synchronize()
            if !completedOnboarding && !noOnboarding && !PermissionChecker.hasFullDiskAccess() {
                pendingOpenOnboarding = true
            } else {
                pendingOpenDashboard = true
            }
        } else if !completedOnboarding && !noOnboarding && !isDump {
            pendingOpenOnboarding = true
        }
        flushPendingWindows()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.flushPendingWindows()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.flushPendingWindows()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        appState?.markTerminatingBySystem()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.markTerminatingBySystem()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let openDashboardHandler {
            NSApp.setActivationPolicy(.regular)
            openDashboardHandler()
            NSApp.activate(ignoringOtherApps: true)
        } else {
            pendingOpenDashboard = true
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme == "lumen" else { continue }
            switch url.host {
            case "open":
                DispatchQueue.main.async {
                    NSApp.setActivationPolicy(.regular)
                    self.openDashboardHandler?()
                    NSApp.activate(ignoringOtherApps: true)
                }
            case "reveal":
                if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let path = comps.queryItems?.first(where: { $0.name == "path" })?.value {
                    DispatchQueue.main.async {
                        self.appState?.revealInFinder(path: path)
                    }
                }
            case "scan":
                DispatchQueue.main.async {
                    self.appState?.triggerDeepScan(force: true)
                }
            case "ai":
                DispatchQueue.main.async {
                    self.appState?.selectedTab = .ai
                    NSApp.setActivationPolicy(.regular)
                    self.openDashboardHandler?()
                    NSApp.activate(ignoringOtherApps: true)
                }
            case "reclaim":
                DispatchQueue.main.async {
                    self.appState?.selectedTab = .reclaim
                    NSApp.setActivationPolicy(.regular)
                    self.openDashboardHandler?()
                    NSApp.activate(ignoringOtherApps: true)
                }
            default:
                break
            }
        }
    }
}

@main
struct LumenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    @ObservedObject private var ai = AIUsageStore.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(state: state) { tab, category in
                if let category {
                    state.selectedCategory = category
                }
                state.selectedTab = tab
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "dashboard")
                NSApp.activate(ignoringOtherApps: true)
            }
            .onAppear {
                bindHandlers()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: menuBarSymbol)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(state.snapshot.pressureColor, .primary)
                if let today = ai.summary?.allToday {
                    Text("\(AICostFmt.usd(today.cost)) · \(ByteFmt.format(state.snapshot.freeBytes))")
                        .monospacedDigit()
                } else {
                    Text(ByteFmt.format(state.snapshot.freeBytes))
                        .monospacedDigit()
                }
            }
            .onAppear {
                bindHandlers()
            }
        }
        .menuBarExtraStyle(.window)

        Window("Lumen", id: "dashboard") {
            DashboardView(state: state) {
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "onboarding")
                NSApp.activate(ignoringOtherApps: true)
            }
            .frame(minWidth: 900, minHeight: 600)
            .onAppear {
                state.markDashboardVisible(true)
                bindHandlers()
                NSApp.setActivationPolicy(.regular)
                NSApp.activate(ignoringOtherApps: true)
            }
            .onDisappear {
                state.markDashboardVisible(false)
                NSApp.setActivationPolicy(.accessory)
            }
        }
        .defaultSize(width: 1120, height: 760)
        .windowToolbarStyle(.unified)

        Window("Welcome to Lumen", id: "onboarding") {
            OnboardingView(state: state) {
                dismissWindow(id: "onboarding")
                NSApp.setActivationPolicy(.regular)
                openWindow(id: "dashboard")
                NSApp.activate(ignoringOtherApps: true)
            }
            .onAppear {
                bindHandlers()
            }
        }
        .windowResizability(.contentSize)
    }

    private func bindHandlers() {
        appDelegate.appState = state
        appDelegate.openDashboardHandler = {
            openWindow(id: "dashboard")
        }
        appDelegate.openOnboardingHandler = {
            openWindow(id: "onboarding")
        }
        appDelegate.flushPendingWindows()
    }

    private var menuBarSymbol: String {
        let f = state.snapshot.usedFraction
        if f >= 0.90 { return "internaldrive.fill" }
        if f >= 0.78 { return "gauge.with.dots.needle.84percent" }
        return "internaldrive"
    }
}
