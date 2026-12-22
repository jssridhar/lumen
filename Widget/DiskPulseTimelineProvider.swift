import WidgetKit
import Foundation

struct DiskPulseEntry: TimelineEntry {
    let date: Date
    let snapshot: StorageSnapshot
    let history: [HistoryPoint]
    let delta: DeltaInfo?
    let focusMode: WidgetFocusMode
    let isPlaceholder: Bool
}

struct DiskPulseTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DiskPulseEntry {
        let snap = StorageSnapshot.placeholder
        return DiskPulseEntry(
            date: Date(),
            snapshot: snap,
            history: makePlaceholderHistory(currentFree: snap.freeBytes),
            delta: DeltaInfo(bytes: 6_200_000_000, windowLabel: "1h"),
            focusMode: .smartAuto,
            isPlaceholder: true
        )
    }

    func snapshot(for configuration: DiskPulseConfigIntent, in context: Context) async -> DiskPulseEntry {
        if context.isPreview {
            let snap = loadLiveMergedSnapshot() ?? StorageSnapshot.placeholder
            let hist = SharedStore.loadHistory()
            return DiskPulseEntry(
                date: Date(),
                snapshot: snap,
                history: hist.count >= 2 ? hist : makePlaceholderHistory(currentFree: snap.freeBytes),
                delta: SharedStore.computeDelta(history: hist, currentFree: snap.freeBytes) ?? DeltaInfo(bytes: 6_200_000_000, windowLabel: "1h"),
                focusMode: configuration.focusMode,
                isPlaceholder: false
            )
        }
        return makeLiveEntry(focusMode: configuration.focusMode)
    }

    func timeline(for configuration: DiskPulseConfigIntent, in context: Context) async -> Timeline<DiskPulseEntry> {
        let entry = makeLiveEntry(focusMode: configuration.focusMode)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func makeLiveEntry(focusMode: WidgetFocusMode) -> DiskPulseEntry {
        let now = Date()
        let snap = loadLiveMergedSnapshot() ?? StorageSnapshot.placeholder
        let history = SharedStore.loadHistory()
        let delta = SharedStore.computeDelta(history: history, currentFree: snap.freeBytes, now: now)
        return DiskPulseEntry(
            date: now,
            snapshot: snap,
            history: history,
            delta: delta,
            focusMode: focusMode,
            isPlaceholder: false
        )
    }

    private func loadLiveMergedSnapshot() -> StorageSnapshot? {
        var snap = SharedStore.loadSnapshot()
        if let live = SharedStore.readLiveVolumeStats() {
            if var s = snap {
                s.freeBytes = live.freeBytes
                s.totalBytes = live.totalBytes
                s.usedBytes = live.usedBytes
                s.purgeableBytes = live.purgeableBytes
                s.volumeName = live.volumeName
                snap = s
            } else {
                snap = StorageSnapshot(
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
            }
        }
        return snap
    }

    private func makePlaceholderHistory(currentFree: Int64) -> [HistoryPoint] {
        let now = Date()
        let offsets: [(Double, Int64)] = [
            (-7200, -7_500_000_000),
            (-5400, -5_800_000_000),
            (-3600, -4_200_000_000),
            (-1800, -2_000_000_000),
            (0, 0),
        ]
        return offsets.map { (dt, delta) in
            HistoryPoint(timestamp: now.addingTimeInterval(dt), freeBytes: max(0, currentFree + delta), usedBytes: 0, purgeableBytes: 0)
        }
    }
}
