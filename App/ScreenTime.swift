import AppKit
import SwiftUI
import CoreGraphics
import IOKit.pwr_mgt
import Charts

/// Small app icons, rendered once at 32 px and kept by bundle path.
@MainActor
enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forBundlePath path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        if let hit = cache[path] { return hit }
        let source = NSWorkspace.shared.icon(forFile: path)
        let size = NSSize(width: 32, height: 32)
        let small = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        cache[path] = small
        return small
    }

    static func icon(forBundleID id: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return icon(forBundlePath: url.path)
    }
}

struct AppIconView: View {
    let bundlePath: String?
    var bundleID: String? = nil
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let img = bundleID.flatMap({ AppIconCache.icon(forBundleID: $0) }) ?? AppIconCache.icon(forBundlePath: bundlePath) {
                Image(nsImage: img).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .overlay(Image(systemName: "app").font(.system(size: size * 0.55)).foregroundStyle(.secondary))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Time spent in each app, from the frontmost app sampled every 15 s.
/// Counted when there was input in the last 2 minutes, or when something is keeping the display awake
/// (video, calls, presentations). Not counted while locked, asleep, on the screensaver, or for ignored apps.
/// Stores seconds per app per day plus a 24-slot hourly total, 30 days kept.
@MainActor
final class ScreenTimeTracker: ObservableObject {
    static let shared = ScreenTimeTracker()
    static let tick: TimeInterval = 15
    static let idleCutoff: TimeInterval = 120

    struct Store: Codable {
        var days: [String: [String: Double]] = [:]   // "2026-12-24" -> bundleID -> seconds
        var names: [String: String] = [:]             // bundleID -> display name
        var hours: [String: [Double]] = [:]           // day -> 24 hourly totals
        var ignored: [String] = []

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            days = try c.decodeIfPresent([String: [String: Double]].self, forKey: .days) ?? [:]
            names = try c.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
            hours = try c.decodeIfPresent([String: [Double]].self, forKey: .hours) ?? [:]
            ignored = try c.decodeIfPresent([String].self, forKey: .ignored) ?? []
        }
    }

    /// Never counted: the lock screen, screensaver and Lumen itself.
    private static let systemIgnored: Set<String> = [
        "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.screensaver", Bundle.main.bundleIdentifier ?? "",
    ]

    struct Usage: Identifiable {
        var id: String { bundleID }
        let bundleID: String
        let name: String
        let seconds: Double
    }

    @Published private(set) var store = Store()
    @Published private(set) var current: String?

    private var timer: Timer?
    private var lastTick = Date()
    private var unsaved = 0
    private var observers: [NSObjectProtocol] = []
    private var isPreview = false

    private static var fileURL: URL {
        AIUsageScanner.cacheURL.deletingLastPathComponent().appendingPathComponent("screen-time.json")
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

    private init() {}

    func start() {
        guard timer == nil, !isPreview else { return }
        if let data = try? Data(contentsOf: Self.fileURL), let s = try? JSONDecoder().decode(Store.self, from: data) {
            store = s
        }
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        timer?.tolerance = 3
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sample(); self?.save() }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.lastTick = Date() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample(); self?.save() }
        })
    }

    private func sample() {
        let now = Date()
        let elapsed = min(now.timeIntervalSince(lastTick), Self.tick * 2)
        lastTick = now
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let active = idle < Self.idleCutoff || Self.displayHeldAwake()
        guard active, elapsed > 0, !Self.screenLocked(),
              let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier,
              !Self.systemIgnored.contains(id), !store.ignored.contains(id) else {
            current = nil
            return
        }
        current = id
        let day = Self.dayKey(now)
        store.days[day, default: [:]][id, default: 0] += elapsed
        var slots = store.hours[day] ?? Array(repeating: 0, count: 24)
        if slots.count != 24 { slots = Array(repeating: 0, count: 24) }
        slots[Calendar.current.component(.hour, from: now)] = min(3600, slots[Calendar.current.component(.hour, from: now)] + elapsed)
        store.hours[day] = slots
        if store.names[id] == nil { store.names[id] = app.localizedName ?? id }
        unsaved += 1
        if unsaved >= 20 { save() }
    }

    private func save() {
        guard !isPreview else { return }
        unsaved = 0
        let now = Date()
        let cutoff = Self.dayKey(Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now)
        store.days = store.days.filter { $0.key >= cutoff }
        store.hours = store.hours.filter { $0.key >= cutoff }
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(store) { try? data.write(to: url, options: .atomic) }
    }

    /// True while an app holds a "prevent display sleep" assertion, which is what video players,
    /// browsers playing video, and call apps do. That's how passive watching still counts.
    private static func displayHeldAwake() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let dict = status?.takeRetainedValue() as? [String: Any] else { return false }
        let n = ((dict[kIOPMAssertPreventUserIdleDisplaySleep as String] as? Int) ?? 0)
            + ((dict["NoDisplaySleepAssertion"] as? Int) ?? 0)
        return n > 0
    }

    private static func screenLocked() -> Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (info["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    // MARK: Ignore list

    func ignore(_ id: String) {
        guard !store.ignored.contains(id) else { return }
        store.ignored.append(id)
        save()
    }

    func unignore(_ id: String) {
        store.ignored.removeAll { $0 == id }
        save()
    }

    func name(for id: String) -> String {
        store.names[id] ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }

    func hourly(on date: Date) -> [Double] {
        let h = store.hours[Self.dayKey(date)] ?? []
        return h.count == 24 ? h : Array(repeating: 0, count: 24)
    }

    // MARK: Queries

    func usage(on date: Date) -> [Usage] {
        let day = (store.days[Self.dayKey(date)] ?? [:]).filter { !store.ignored.contains($0.key) }
        return day.map { Usage(bundleID: $0.key, name: store.names[$0.key] ?? $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    func usage(lastDays n: Int) -> [Usage] {
        var sum: [String: Double] = [:]
        let cal = Calendar.current
        let now = Date()
        for i in 0..<n {
            let day = cal.date(byAdding: .day, value: -i, to: now) ?? now
            for (id, s) in store.days[Self.dayKey(day)] ?? [:] where !store.ignored.contains(id) {
                sum[id, default: 0] += s
            }
        }
        return sum.map { Usage(bundleID: $0.key, name: store.names[$0.key] ?? $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    func total(on date: Date) -> Double {
        (store.days[Self.dayKey(date)] ?? [:]).filter { !store.ignored.contains($0.key) }.values.reduce(0, +)
    }

    /// Screenshot renderer only.
    func injectPreview(_ s: Store) {
        isPreview = true
        store = s
    }

    nonisolated static func format(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return "<1m" }
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }
}

// MARK: - Page

struct ScreenTimePage<Header: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var tracker = ScreenTimeTracker.shared
    private let header: Header

    init(@ViewBuilder header: () -> Header) {
        self.header = header()
    }

    var body: some View {
        let now = Date()
        let cal = Calendar.current
        let today = tracker.usage(on: now)
        let todayTotal = today.reduce(0) { $0 + $1.seconds }
        let week = tracker.usage(lastDays: 7)
        let days: [(Date, Double)] = (0..<7).reversed().map { i in
            let d = cal.startOfDay(for: cal.date(byAdding: .day, value: -i, to: now) ?? now)
            return (d, tracker.total(on: d))
        }
        let weekAvg = days.map(\.1).reduce(0, +) / Double(max(1, days.filter { $0.1 > 0 }.count))

        return VStack(alignment: .leading, spacing: 24) {
            header
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Today").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(ScreenTimeTracker.format(todayTotal))
                        .font(.system(size: 28, weight: .semibold))
                        .monospacedDigit()
                    Text(weekAvg > 0 ? "Daily average \(ScreenTimeTracker.format(weekAvg))" : "Tracking started today")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    stackedBar(today, total: todayTotal)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 150)
                .dpCard()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Last 7 days").font(.system(size: 11)).foregroundStyle(.secondary)
                    Chart(days, id: \.0) { d in
                        BarMark(x: .value("Day", d.0, unit: .day), y: .value("Hours", d.1 / 3600), width: .ratio(0.55))
                            .foregroundStyle(Calendar.current.isDateInToday(d.0) ? Color.accentColor : Color.accentColor.opacity(0.45))
                            .cornerRadius(3)
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) { v in
                            AxisGridLine().foregroundStyle(DPColors.divider(scheme))
                            AxisValueLabel { if let h = v.as(Double.self) { Text("\(Int(h))h") } }
                        }
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 150)
                .dpCard()
            }

            hourlyCard

            appList(title: "Today", items: Array(today.prefix(12)), total: max(1, today.first?.seconds ?? 1))
            appList(title: "Last 7 days", items: Array(week.prefix(12)), total: max(1, week.first?.seconds ?? 1))

            Text("Counts the app in front every 15 seconds. Watching video or being on a call counts even without typing; idle time, the lock screen and sleep don't. Right-click an app to ignore it. Kept on this Mac for 30 days.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hourlyCard: some View {
        let slots = tracker.hourly(on: Date())
        let points = slots.enumerated().map { (hour: $0.offset, minutes: $0.element / 60) }
        return VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader("Today by hour")
            Chart(points, id: \.hour) { p in
                BarMark(x: .value("Hour", p.hour), y: .value("Minutes", p.minutes), width: .fixed(16))
                    .foregroundStyle(Color.accentColor.opacity(p.hour == Calendar.current.component(.hour, from: Date()) ? 1 : 0.55))
                    .cornerRadius(2)
            }
            .chartXScale(domain: -0.5...23.5)
            .chartYScale(domain: 0...60)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { v in
                    AxisValueLabel { if let h = v.as(Int.self) { Text(h == 0 ? "12 AM" : h == 12 ? "12 PM" : h < 12 ? "\(h) AM" : "\(h - 12) PM") } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 30, 60]) { v in
                    AxisGridLine().foregroundStyle(DPColors.divider(scheme))
                    AxisValueLabel { if let m = v.as(Int.self) { Text("\(m)m") } }
                }
            }
            .frame(height: 110)
            .dpCard()
        }
    }

    private func stackedBar(_ items: [ScreenTimeTracker.Usage], total: Double) -> some View {
        let palette: [Color] = [.blue, .orange, .purple, .green, .pink, .teal]
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { i, u in
                        Rectangle().fill(palette[i]).frame(width: geo.size.width * u.seconds / max(1, total))
                    }
                    Spacer(minLength: 0)
                }
                .background(DPColors.trackFill(scheme))
                .clipShape(Capsule())
            }
            .frame(height: 6)
            HStack(spacing: 10) {
                ForEach(Array(items.prefix(4).enumerated()), id: \.offset) { i, u in
                    HStack(spacing: 4) {
                        Circle().fill(palette[i]).frame(width: 6, height: 6)
                        Text(u.name).lineLimit(1)
                    }
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
        }
    }

    private func appList(title: String, items: [ScreenTimeTracker.Usage], total: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DPSectionHeader(title)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, u in
                    HStack(spacing: 10) {
                        AppIconView(bundlePath: nil, bundleID: u.bundleID, size: 20)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(u.name).lineLimit(1)
                                Spacer()
                                Text(ScreenTimeTracker.format(u.seconds))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                Capsule().fill(Color.accentColor.opacity(0.7))
                                    .frame(width: max(3, geo.size.width * u.seconds / total))
                            }
                            .frame(height: 3)
                        }
                    }
                    .font(.system(size: 12.5))
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Ignore \(u.name) in Screen Time") { tracker.ignore(u.bundleID) }
                    }
                    if idx < items.count - 1 { Divider().padding(.leading, 30) }
                }
                if items.isEmpty {
                    Text("Nothing yet. Lumen starts counting as you use your Mac.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                }
            }
            .dpCard()
        }
    }
}
