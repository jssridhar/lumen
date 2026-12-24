import AppKit
import SwiftUI
import CoreGraphics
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

/// Time spent in each app, from the frontmost app sampled every 15 s. Idle time (no input for 2 minutes)
/// and sleep aren't counted. Stores one dictionary of seconds per day, 30 days kept.
@MainActor
final class ScreenTimeTracker: ObservableObject {
    static let shared = ScreenTimeTracker()
    static let tick: TimeInterval = 15
    static let idleCutoff: TimeInterval = 120

    struct Store: Codable {
        var days: [String: [String: Double]] = [:]   // "2026-12-24" -> bundleID -> seconds
        var names: [String: String] = [:]             // bundleID -> display name
    }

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
        guard idle < Self.idleCutoff, elapsed > 0,
              let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier else {
            current = nil
            return
        }
        current = id
        let day = Self.dayKey(now)
        store.days[day, default: [:]][id, default: 0] += elapsed
        if store.names[id] == nil { store.names[id] = app.localizedName ?? id }
        unsaved += 1
        if unsaved >= 20 { save() }
    }

    private func save() {
        guard !isPreview else { return }
        unsaved = 0
        let cutoff = Self.dayKey(Date().addingTimeInterval(-30 * 86_400))
        store.days = store.days.filter { $0.key >= cutoff }
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(store) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: Queries

    func usage(on date: Date) -> [Usage] {
        let day = store.days[Self.dayKey(date)] ?? [:]
        return day.map { Usage(bundleID: $0.key, name: store.names[$0.key] ?? $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    func usage(lastDays n: Int) -> [Usage] {
        var sum: [String: Double] = [:]
        for i in 0..<n {
            for (id, s) in store.days[Self.dayKey(Date().addingTimeInterval(-Double(i) * 86_400))] ?? [:] { sum[id, default: 0] += s }
        }
        return sum.map { Usage(bundleID: $0.key, name: store.names[$0.key] ?? $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    func total(on date: Date) -> Double { (store.days[Self.dayKey(date)] ?? [:]).values.reduce(0, +) }

    /// Screenshot renderer only.
    func injectPreview(_ s: Store) {
        isPreview = true
        store = s
    }

    static func format(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return "<1m" }
        if m < 60 { return "\(m)m" }
        return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m"
    }
}

// MARK: - Page

struct ScreenTimePage: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var tracker = ScreenTimeTracker.shared

    var body: some View {
        let today = tracker.usage(on: Date())
        let todayTotal = today.reduce(0) { $0 + $1.seconds }
        let week = tracker.usage(lastDays: 7)
        let days: [(Date, Double)] = (0..<7).reversed().map { i in
            let d = Calendar.current.startOfDay(for: Date().addingTimeInterval(-Double(i) * 86_400))
            return (d, tracker.total(on: d))
        }
        let weekAvg = days.map(\.1).reduce(0, +) / Double(max(1, days.filter { $0.1 > 0 }.count))

        return VStack(alignment: .leading, spacing: 24) {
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

            appList(title: "Today", items: Array(today.prefix(12)), total: max(1, today.first?.seconds ?? 1))
            appList(title: "Last 7 days", items: Array(week.prefix(12)), total: max(1, week.first?.seconds ?? 1))

            Text("Counts the app in front, sampled every 15 seconds. Time with no keyboard or mouse input for 2 minutes isn't counted. Stored on this Mac for 30 days.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
