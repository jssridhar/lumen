import Foundation

public struct LiveVolumeStats: Sendable {
    public var volumeName: String
    public var totalBytes: Int64
    public var freeBytes: Int64
    public var importantFreeBytes: Int64
    public var purgeableBytes: Int64
    public var usedBytes: Int64

    public init(
        volumeName: String,
        totalBytes: Int64,
        freeBytes: Int64,
        importantFreeBytes: Int64,
        purgeableBytes: Int64,
        usedBytes: Int64
    ) {
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.importantFreeBytes = importantFreeBytes
        self.purgeableBytes = purgeableBytes
        self.usedBytes = usedBytes
    }
}

public struct DeltaInfo: Sendable {
    public var bytes: Int64
    public var windowLabel: String // "1h", "24h", etc.

    public var formatted: String {
        "\(ByteFmt.formatDelta(bytes)) (\(windowLabel))"
    }
}

public enum SharedStore {
    public static var appGroupID: String {
        if let val = Bundle.main.object(forInfoDictionaryKey: "DiskPulseAppGroupID") as? String, !val.isEmpty {
            return val
        }
        return "group.dev.diskpulse.app"
    }

    public static var baseBundleID: String {
        let raw = Bundle.main.bundleIdentifier ?? "dev.diskpulse.app"
        if raw.hasSuffix(".widget") {
            return String(raw.dropLast(".widget".count))
        }
        return raw
    }

    public static var darwinScanRequestNotification: String {
        "\(baseBundleID).requestScan"
    }

    private static let maxHistoryPoints = 300
    private static let maxHistoryAgeSeconds: TimeInterval = 7 * 24 * 3600

    public static var containerURL: URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return url
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/Group Containers/\(appGroupID)", isDirectory: true)
    }

    public static var snapshotURL: URL {
        containerURL.appendingPathComponent("snapshot.json")
    }

    public static var historyURL: URL {
        containerURL.appendingPathComponent("history.json")
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func ensureContainerDirectory() {
        try? FileManager.default.createDirectory(at: containerURL, withIntermediateDirectories: true)
    }

    public static func loadSnapshot() -> StorageSnapshot? {
        guard let data = try? Data(contentsOf: snapshotURL) else { return nil }
        return try? decoder.decode(StorageSnapshot.self, from: data)
    }

    public static func saveSnapshot(_ snapshot: StorageSnapshot) {
        ensureContainerDirectory()
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: snapshotURL, options: [.atomic])
    }

    /// Explicit opt-in export used only when the user passes `--dump-json <path>`.
    public static func dumpSnapshot(_ snapshot: StorageSnapshot, to url: URL) throws {
        let pretty = JSONEncoder()
        pretty.dateEncodingStrategy = .iso8601
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try pretty.encode(snapshot)
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic])
    }

    public static func loadHistory() -> [HistoryPoint] {
        guard let data = try? Data(contentsOf: historyURL),
              let pts = try? decoder.decode([HistoryPoint].self, from: data) else {
            return []
        }
        return pts
    }

    public static func appendHistory(freeBytes: Int64, usedBytes: Int64, purgeableBytes: Int64, at now: Date = Date()) -> [HistoryPoint] {
        ensureContainerDirectory()
        var pts = loadHistory()
        let cutoff = now.addingTimeInterval(-maxHistoryAgeSeconds)
        pts.removeAll { $0.timestamp < cutoff }

        let shouldAppend: Bool
        if let last = pts.last {
            let delta = abs(freeBytes - last.freeBytes)
            let elapsed = now.timeIntervalSince(last.timestamp)
            shouldAppend = delta >= 50_000_000 || elapsed >= 600
        } else {
            shouldAppend = true
        }

        if shouldAppend {
            pts.append(HistoryPoint(timestamp: now, freeBytes: freeBytes, usedBytes: usedBytes, purgeableBytes: purgeableBytes))
            if pts.count > maxHistoryPoints {
                pts.removeFirst(pts.count - maxHistoryPoints)
            }
            if let data = try? encoder.encode(pts) {
                try? data.write(to: historyURL, options: [.atomic])
            }
        }
        return pts
    }

    public static func readLiveVolumeStats() -> LiveVolumeStats? {
        let rootURL = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? rootURL.resourceValues(forKeys: keys) else {
            return nil
        }
        let name = values.volumeName ?? "Macintosh HD"
        let total = Int64(values.volumeTotalCapacity ?? 0)
        let free = Int64(values.volumeAvailableCapacity ?? 0)
        let important = values.volumeAvailableCapacityForImportantUsage ?? free
        let purgeable = max(0, important - free)
        let used = max(0, total - free)
        return LiveVolumeStats(
            volumeName: name,
            totalBytes: total,
            freeBytes: free,
            importantFreeBytes: important,
            purgeableBytes: purgeable,
            usedBytes: used
        )
    }

    public static func computeDelta(history: [HistoryPoint], currentFree: Int64, now: Date = Date()) -> DeltaInfo? {
        guard !history.isEmpty else { return nil }
        let oneHourAgo = now.addingTimeInterval(-3600)
        let hourCandidates = history.filter {
            $0.timestamp <= now.addingTimeInterval(-900) && $0.timestamp >= now.addingTimeInterval(-5400)
        }
        if let closest = hourCandidates.min(by: { abs($0.timestamp.timeIntervalSince(oneHourAgo)) < abs($1.timestamp.timeIntervalSince(oneHourAgo)) }) {
            let diff = currentFree - closest.freeBytes
            return DeltaInfo(bytes: diff, windowLabel: "1h")
        }
        let dayAgo = now.addingTimeInterval(-86_400)
        let dayCandidates = history.filter {
            $0.timestamp <= now.addingTimeInterval(-3600) && $0.timestamp >= now.addingTimeInterval(-100_000)
        }
        if let closest = dayCandidates.min(by: { abs($0.timestamp.timeIntervalSince(dayAgo)) < abs($1.timestamp.timeIntervalSince(dayAgo)) }) {
            let diff = currentFree - closest.freeBytes
            return DeltaInfo(bytes: diff, windowLabel: "24h")
        }
        if let first = history.first {
            let diff = currentFree - first.freeBytes
            let mins = Int(max(1, now.timeIntervalSince(first.timestamp) / 60))
            if abs(diff) >= 50_000_000 {
                let lbl = mins < 60 ? "\(mins)m" : "\(mins / 60)h"
                return DeltaInfo(bytes: diff, windowLabel: lbl)
            }
        }
        return nil
    }

    public static func postScanRequest() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(darwinScanRequestNotification as CFString),
            nil,
            nil,
            true
        )
    }

    public static func observeScanRequests(_ handler: @escaping () -> Void) -> DarwinObserverToken {
        let box = CallbackBox(handler)
        let retained = Unmanaged.passRetained(box).toOpaque()
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let name = darwinScanRequestNotification
        CFNotificationCenterAddObserver(
            center,
            retained,
            { _, observer, _, _, _ in
                guard let observer else { return }
                let box = Unmanaged<CallbackBox>.fromOpaque(observer).takeUnretainedValue()
                box.handler()
            },
            name as CFString,
            nil,
            .deliverImmediately
        )
        return DarwinObserverToken(pointer: retained, notificationName: name)
    }

    private final class CallbackBox {
        let handler: () -> Void
        init(_ handler: @escaping () -> Void) {
            self.handler = handler
        }
    }

    public final class DarwinObserverToken {
        private var pointer: UnsafeMutableRawPointer?
        private let notificationName: String
        init(pointer: UnsafeMutableRawPointer, notificationName: String) {
            self.pointer = pointer
            self.notificationName = notificationName
        }
        deinit {
            guard let ptr = pointer else { return }
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterRemoveObserver(center, ptr, CFNotificationName(notificationName as CFString), nil)
            Unmanaged<CallbackBox>.fromOpaque(ptr).release()
            pointer = nil
        }
    }
}
