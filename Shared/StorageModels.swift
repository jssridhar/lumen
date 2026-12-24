import Foundation
import SwiftUI
import AppKit

public enum StorageCategoryKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case media
    case work
    case developer
    case caches
    case downloads
    case apps
    case system

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .media: return "Media & Content"
        case .work: return "Work & Docs"
        case .developer: return "Dev & Simulators"
        case .caches: return "AI & App Caches"
        case .downloads: return "Downloads & Zips"
        case .apps: return "Applications"
        case .system: return "macOS & VM"
        }
    }

    public var shortTitle: String {
        switch self {
        case .media: return "Media"
        case .work: return "Work & Docs"
        case .developer: return "Dev & Sims"
        case .caches: return "Caches"
        case .downloads: return "Downloads"
        case .apps: return "Apps"
        case .system: return "macOS & VM"
        }
    }

    public var symbolName: String {
        switch self {
        case .media: return "film.stack"
        case .work: return "doc.text.fill"
        case .developer: return "hammer.fill"
        case .caches: return "sparkles.rectangle.stack"
        case .downloads: return "arrow.down.circle.fill"
        case .apps: return "square.grid.2x2.fill"
        case .system: return "internaldrive.fill"
        }
    }

    public var hexColor: String {
        switch self {
        case .media: return "#8B5CF6"     // violet
        case .work: return "#3B82F6"      // cobalt
        case .developer: return "#F97316" // orange
        case .caches: return "#EAB308"    // amber
        case .downloads: return "#14B8A6" // teal
        case .apps: return "#6366F1"      // indigo
        case .system: return "#64748B"    // slate
        }
    }

    /// Apple system colors so the breakdown matches the rest of macOS in light and dark mode.
    public var color: Color {
        switch self {
        case .media:     return Color(nsColor: .systemPurple)
        case .work:      return Color(nsColor: .systemBlue)
        case .developer: return Color(nsColor: .systemOrange)
        case .caches:    return Color(nsColor: .systemYellow)
        case .downloads: return Color(nsColor: .systemTeal)
        case .apps:      return Color(nsColor: .systemIndigo)
        case .system:    return Color(nsColor: .systemGray)
        }
    }
}

public enum SmartHogTag: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case safeCache
    case devBloat
    case offloadMedia
    case cold
    case vmRuntime
    case archives
    case appData

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .safeCache: return "Safe Cache"
        case .devBloat: return "Dev Bloat"
        case .offloadMedia: return "Offloadable"
        case .cold: return "Cold 30d+"
        case .vmRuntime: return "VM / Runtime"
        case .archives: return "Archives"
        case .appData: return "App Data"
        }
    }

    public var compactTitle: String {
        switch self {
        case .safeCache: return "Cache"
        case .devBloat: return "Dev"
        case .offloadMedia: return "Offload"
        case .cold: return "Cold"
        case .vmRuntime: return "VM"
        case .archives: return "Zips"
        case .appData: return "Data"
        }
    }

    public var hexColor: String {
        switch self {
        case .safeCache: return "#10B981"
        case .devBloat: return "#F97316"
        case .offloadMedia: return "#8B5CF6"
        case .cold: return "#64748B"
        case .vmRuntime: return "#EC4899"
        case .archives: return "#14B8A6"
        case .appData: return "#3B82F6"
        }
    }

    public var color: Color { DPColors.tone(for: self).accent }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0.5; g = 0.5; b = 0.5
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

public struct FolderChild: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var path: String
    public var bytes: Int64
    public var isDirectory: Bool
    public var detail: String?

    public init(
        id: String? = nil,
        name: String,
        path: String,
        bytes: Int64,
        isDirectory: Bool,
        detail: String? = nil
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.bytes = bytes
        self.isDirectory = isDirectory
        self.detail = detail
    }
}

public struct FolderItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var path: String
    public var bytes: Int64
    public var category: StorageCategoryKind
    public var isReclaimable: Bool
    public var hint: String?
    public var contextLabel: String?
    public var detailSummary: String?
    public var smartTag: SmartHogTag?
    public var ageDays: Int?
    public var deltaBytes: Int64?
    public var topChildren: [FolderChild]?

    public init(
        id: String? = nil,
        name: String,
        path: String,
        bytes: Int64,
        category: StorageCategoryKind,
        isReclaimable: Bool = false,
        hint: String? = nil,
        contextLabel: String? = nil,
        detailSummary: String? = nil,
        smartTag: SmartHogTag? = nil,
        ageDays: Int? = nil,
        deltaBytes: Int64? = nil,
        topChildren: [FolderChild]? = nil
    ) {
        self.id = id ?? path
        self.name = name
        self.path = path
        self.bytes = bytes
        self.category = category
        self.isReclaimable = isReclaimable
        self.hint = hint
        self.contextLabel = contextLabel
        self.detailSummary = detailSummary
        self.smartTag = smartTag
        self.ageDays = ageDays
        self.deltaBytes = deltaBytes
        self.topChildren = topChildren
    }

    public var pinpointedTitle: String {
        if let ctx = contextLabel, !ctx.isEmpty, ctx != name {
            return "\(ctx) › \(name)"
        }
        return name
    }

    public var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

public struct SystemBreakdownItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var bytes: Int64
    public var kind: String // "os", "vm", "assets", "containers", "snapshots", "unattributed"
    public var path: String?
    public var inspectCommand: String?
    public var colorHex: String

    public init(
        id: String,
        title: String,
        subtitle: String,
        bytes: Int64,
        kind: String,
        path: String? = nil,
        inspectCommand: String? = nil,
        colorHex: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.bytes = bytes
        self.kind = kind
        self.path = path
        self.inspectCommand = inspectCommand
        self.colorHex = colorHex
    }

    public var color: Color {
        Color(hex: colorHex)
    }

    public var symbolName: String {
        switch kind {
        case "os": return "macwindow.on.rectangle"
        case "vm": return "memorychip.fill"
        case "assets": return "sparkles"
        case "containers": return "shippingbox.fill"
        case "snapshots": return "clock.arrow.circlepath"
        default: return "lock.shield.fill"
        }
    }
}

public struct CategorySlice: Codable, Identifiable, Hashable, Sendable {
    public var id: StorageCategoryKind { kind }
    public var kind: StorageCategoryKind
    public var bytes: Int64
    public var fileCount: Int
    public var subItems: [FolderItem]

    public init(kind: StorageCategoryKind, bytes: Int64, fileCount: Int, subItems: [FolderItem]) {
        self.kind = kind
        self.bytes = bytes
        self.fileCount = fileCount
        self.subItems = subItems
    }
}

public struct ReclaimableItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var path: String
    public var bytes: Int64
    public var safety: String // "Safe cache", "Review first"
    public var cleanupCommand: String?

    public init(
        id: String,
        title: String,
        detail: String,
        path: String,
        bytes: Int64,
        safety: String,
        cleanupCommand: String? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.path = path
        self.bytes = bytes
        self.safety = safety
        self.cleanupCommand = cleanupCommand
    }
}

public struct HistoryPoint: Codable, Identifiable, Hashable, Sendable {
    public var id: Double { timestamp.timeIntervalSince1970 }
    public var timestamp: Date
    public var freeBytes: Int64
    public var usedBytes: Int64
    public var purgeableBytes: Int64

    public init(timestamp: Date, freeBytes: Int64, usedBytes: Int64, purgeableBytes: Int64) {
        self.timestamp = timestamp
        self.freeBytes = freeBytes
        self.usedBytes = usedBytes
        self.purgeableBytes = purgeableBytes
    }
}

public struct StorageSnapshot: Codable, Sendable {
    public var scannedAt: Date
    public var volumeName: String
    public var totalBytes: Int64
    public var usedBytes: Int64
    public var freeBytes: Int64
    public var purgeableBytes: Int64
    public var vmSwapBytes: Int64
    public var apfsSystemBytes: Int64
    public var apfsPrebootBytes: Int64
    public var apfsRecoveryBytes: Int64
    public var apfsDataBytes: Int64
    public var categories: [CategorySlice]
    public var topHogs: [FolderItem]
    public var reclaimables: [ReclaimableItem]
    public var totalReclaimableBytes: Int64
    public var permissionWarnings: [String]
    public var scanDurationSeconds: Double
    public var hogSizeMap: [String: Int64]?
    public var systemBreakdown: [SystemBreakdownItem]?
    public var localSnapshotCount: Int?
    public var appleAssetsBytes: Int64?
    public var unattributedBytes: Int64?
    public var isPartialScan: Bool?

    public init(
        scannedAt: Date,
        volumeName: String,
        totalBytes: Int64,
        usedBytes: Int64,
        freeBytes: Int64,
        purgeableBytes: Int64,
        vmSwapBytes: Int64,
        apfsSystemBytes: Int64 = 0,
        apfsPrebootBytes: Int64 = 0,
        apfsRecoveryBytes: Int64 = 0,
        apfsDataBytes: Int64 = 0,
        categories: [CategorySlice],
        topHogs: [FolderItem],
        reclaimables: [ReclaimableItem],
        totalReclaimableBytes: Int64,
        permissionWarnings: [String],
        scanDurationSeconds: Double,
        hogSizeMap: [String: Int64]? = nil,
        systemBreakdown: [SystemBreakdownItem]? = nil,
        localSnapshotCount: Int? = nil,
        appleAssetsBytes: Int64? = nil,
        unattributedBytes: Int64? = nil,
        isPartialScan: Bool? = nil
    ) {
        self.scannedAt = scannedAt
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.purgeableBytes = purgeableBytes
        self.vmSwapBytes = vmSwapBytes
        self.apfsSystemBytes = apfsSystemBytes
        self.apfsPrebootBytes = apfsPrebootBytes
        self.apfsRecoveryBytes = apfsRecoveryBytes
        self.apfsDataBytes = apfsDataBytes
        self.categories = categories
        self.topHogs = topHogs
        self.reclaimables = reclaimables
        self.totalReclaimableBytes = totalReclaimableBytes
        self.permissionWarnings = permissionWarnings
        self.scanDurationSeconds = scanDurationSeconds
        self.hogSizeMap = hogSizeMap
        self.systemBreakdown = systemBreakdown
        self.localSnapshotCount = localSnapshotCount
        self.appleAssetsBytes = appleAssetsBytes
        self.unattributedBytes = unattributedBytes
        self.isPartialScan = isPartialScan
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    public var usedPercent: Int {
        Int((usedFraction * 100.0).rounded())
    }

    public var pressureColor: Color {
        let frac = usedFraction
        return DPColors.pressureTone(for: frac).accent
    }

    public var pressureLabel: String {
        let frac = usedFraction
        if frac < 0.75 { return "Healthy" }
        if frac < 0.88 { return "Getting Tight" }
        return "Critical"
    }

    public static var placeholder: StorageSnapshot {
        let total: Int64 = 994_662_584_320
        let free: Int64 = 68_400_000_000
        let used: Int64 = total - free
        let cats: [CategorySlice] = [
            CategorySlice(kind: .media, bytes: 184_200_000_000, fileCount: 12_480, subItems: []),
            CategorySlice(kind: .developer, bytes: 176_800_000_000, fileCount: 286_400, subItems: []),
            CategorySlice(kind: .work, bytes: 148_600_000_000, fileCount: 44_210, subItems: []),
            CategorySlice(kind: .caches, bytes: 128_400_000_000, fileCount: 162_800, subItems: []),
            CategorySlice(kind: .system, bytes: 123_000_000_000, fileCount: 84_500, subItems: []),
            CategorySlice(kind: .apps, bytes: 96_400_000_000, fileCount: 168, subItems: []),
            CategorySlice(kind: .downloads, bytes: 68_862_584_320, fileCount: 412, subItems: []),
        ]
        let hogs: [FolderItem] = [
            FolderItem(
                name: "exports",
                path: "~/Projects/4K-Launch-Video/exports",
                bytes: 142_000_000_000,
                category: .media,
                isReclaimable: true,
                contextLabel: "4K-Launch-Video",
                detailSummary: "18 folders · 91% .mp4",
                smartTag: .offloadMedia,
                deltaBytes: -18_400_000_000
            ),
            FolderItem(
                name: "Runtimes",
                path: "/Library/Developer/CoreSimulator",
                bytes: 51_200_000_000,
                category: .developer,
                isReclaimable: true,
                contextLabel: "CoreSimulator",
                detailSummary: "6 simulator runtimes",
                smartTag: .vmRuntime
            ),
            FolderItem(
                name: "models",
                path: "~/.ollama/models",
                bytes: 38_600_000_000,
                category: .caches,
                isReclaimable: true,
                contextLabel: "ollama",
                detailSummary: "5 local LLM weights",
                smartTag: .safeCache
            ),
            FolderItem(
                name: "studio-recordings-*.zip (9)",
                path: "~/Downloads",
                bytes: 24_800_000_000,
                category: .downloads,
                isReclaimable: true,
                contextLabel: "Downloads",
                detailSummary: "9 .zip archives · Untouched 44d",
                smartTag: .archives,
                ageDays: 44
            ),
            FolderItem(
                name: "pnpm-store",
                path: "~/.pnpm-store",
                bytes: 18_400_000_000,
                category: .caches,
                isReclaimable: true,
                contextLabel: "Packages",
                detailSummary: "Content-addressable store",
                smartTag: .safeCache
            ),
        ]
        let recl: [ReclaimableItem] = [
            ReclaimableItem(
                id: "sims",
                title: "iOS & macOS Simulators",
                detail: "Unused simulator runtimes and device images",
                path: "/Library/Developer/CoreSimulator",
                bytes: 51_200_000_000,
                safety: "Review first",
                cleanupCommand: "xcrun simctl runtime list && xcrun simctl delete unavailable"
            ),
            ReclaimableItem(
                id: "pkg",
                title: "Package & Tool Caches",
                detail: "~/.cache, ~/.npm, ~/.pnpm-store, Homebrew",
                path: "~/.cache",
                bytes: 32_600_000_000,
                safety: "Safe cache",
                cleanupCommand: "npm cache clean --force && pnpm store prune && brew cleanup -s"
            ),
        ]
        let sysBreakdown: [SystemBreakdownItem] = [
            SystemBreakdownItem(id: "os", title: "macOS Sealed OS Volume", subtitle: "Read-only signed macOS system snapshot (/)", bytes: 13_700_000_000, kind: "os", path: "/", colorHex: "#64748B"),
            SystemBreakdownItem(id: "preboot", title: "Preboot & Recovery", subtitle: "Firmware, FileVault preboot & macOS Recovery", bytes: 14_100_000_000, kind: "os", colorHex: "#94A3B8"),
            SystemBreakdownItem(id: "vm", title: "VM Swap & Sleepimage", subtitle: "Active virtual memory swap · clears on restart", bytes: 12_400_000_000, kind: "vm", colorHex: "#EC4899"),
            SystemBreakdownItem(id: "containers", title: "Virtual Machines & App Containers", subtitle: "Parallels, Docker, browser & IDE app data", bytes: 58_200_000_000, kind: "containers", path: "~/Library/Application Support", colorHex: "#6366F1"),
            SystemBreakdownItem(id: "assets", title: "Apple Intelligence & System Assets", subtitle: "Siri, Speech & on-device ML models", bytes: 6_400_000_000, kind: "assets", path: "/System/Library/AssetsV2", colorHex: "#8B5CF6"),
            SystemBreakdownItem(id: "unattributed", title: "Protected OS & Spotlight Data", subtitle: "Root-owned /private/var, Spotlight index & APFS metadata", bytes: 18_200_000_000, kind: "unattributed", inspectCommand: "sudo du -h -d 1 /System/Volumes/Data 2>/dev/null | sort -hr | head -n 20", colorHex: "#F59E0B"),
        ]
        return StorageSnapshot(
            scannedAt: Date(),
            volumeName: "Macintosh HD",
            totalBytes: total,
            usedBytes: used,
            freeBytes: free,
            purgeableBytes: 4_200_000_000,
            vmSwapBytes: 12_400_000_000,
            apfsSystemBytes: 13_700_000_000,
            apfsPrebootBytes: 11_000_000_000,
            apfsRecoveryBytes: 3_100_000_000,
            apfsDataBytes: 901_000_000_000,
            categories: cats,
            topHogs: hogs,
            reclaimables: recl,
            totalReclaimableBytes: 83_800_000_000,
            permissionWarnings: [],
            scanDurationSeconds: 14.2,
            systemBreakdown: sysBreakdown,
            localSnapshotCount: 0,
            appleAssetsBytes: 6_400_000_000,
            unattributedBytes: 18_200_000_000,
            isPartialScan: false
        )
    }
}

public enum ByteFmt {
    /// Decimal GB/TB matching macOS Finder & System Settings -> Storage.
    public static func format(_ bytes: Int64, decimals: Int? = nil) -> String {
        let absB = Double(abs(bytes))
        let sign = bytes < 0 ? "-" : ""
        if absB >= 1_000_000_000_000 {
            let v = absB / 1_000_000_000_000
            let d = decimals ?? (v >= 10 ? 1 : 2)
            return "\(sign)\(String(format: "%.\(d)f", v)) TB"
        } else if absB >= 1_000_000_000 {
            let v = absB / 1_000_000_000
            let d = decimals ?? (v >= 100 ? 0 : 1)
            return "\(sign)\(String(format: "%.\(d)f", v)) GB"
        } else if absB >= 1_000_000 {
            let v = absB / 1_000_000
            let d = decimals ?? (v >= 100 ? 0 : 1)
            return "\(sign)\(String(format: "%.\(d)f", v)) MB"
        } else if absB >= 1_000 {
            let v = absB / 1_000
            return "\(sign)\(Int(v.rounded())) KB"
        } else {
            return "\(sign)\(Int(absB)) B"
        }
    }

    public static func formatCompact(_ bytes: Int64) -> String {
        let absB = Double(abs(bytes))
        let sign = bytes < 0 ? "-" : ""
        if absB >= 1_000_000_000_000 {
            return "\(sign)\(String(format: "%.1f", absB / 1_000_000_000_000))T"
        } else if absB >= 1_000_000_000 {
            let v = absB / 1_000_000_000
            return v >= 100 ? "\(sign)\(Int(v.rounded()))G" : "\(sign)\(String(format: "%.1f", v))G"
        } else if absB >= 1_000_000 {
            return "\(sign)\(Int((absB / 1_000_000).rounded()))M"
        } else {
            return "\(sign)\(Int((absB / 1_000).rounded()))K"
        }
    }

    public static func formatDelta(_ bytes: Int64) -> String {
        let prefix = bytes > 0 ? "+" : ""
        return prefix + format(bytes, decimals: abs(bytes) >= 100_000_000_000 ? 0 : 1)
    }

    public static func relativeAge(from date: Date, now: Date = Date()) -> String {
        let secs = max(0, Int(now.timeIntervalSince(date)))
        if secs < 15 { return "just now" }
        if secs < 60 { return "\(secs)s ago" }
        let mins = secs / 60
        if mins < 60 { return "\(mins)m ago" }
        let hrs = mins / 60
        if hrs < 24 { return "\(hrs)h ago" }
        let days = hrs / 24
        return "\(days)d ago"
    }
}
