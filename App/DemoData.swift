import Foundation

/// 100% synthetic developer Mac dataset for Demo Mode, Onboarding dry-runs, and public showcase screenshots.
enum DemoData {
    static var snapshot: StorageSnapshot {
        let now = Date()
        let total: Int64 = 994_662_584_320 // ~994.7 GB (1 TB SSD)
        let free: Int64 = 68_400_000_000   // 68.4 GB
        let used: Int64 = total - free     // 926.26 GB (93% used)

        let videoExports = FolderItem(
            id: "demo-video",
            name: "exports",
            path: "~/Projects/4K-Launch-Video/exports",
            bytes: 142_000_000_000,
            category: .media,
            isReclaimable: true,
            contextLabel: "4K-Launch-Video",
            detailSummary: "18 folders · 91% .mp4",
            smartTag: .offloadMedia,
            deltaBytes: -18_400_000_000,
            topChildren: [
                FolderChild(name: "keynote-master-4k.mp4", path: "~/Projects/4K-Launch-Video/exports/keynote-master-4k.mp4", bytes: 48_600_000_000, isDirectory: false, detail: "ProRes 422"),
                FolderChild(name: "social-cuts", path: "~/Projects/4K-Launch-Video/exports/social-cuts", bytes: 36_200_000_000, isDirectory: true, detail: "94% .mp4"),
                FolderChild(name: "raw-broll-proxy", path: "~/Projects/4K-Launch-Video/exports/raw-broll-proxy", bytes: 31_400_000_000, isDirectory: true, detail: "88% .mov"),
                FolderChild(name: "audio-stems", path: "~/Projects/4K-Launch-Video/exports/audio-stems", bytes: 14_800_000_000, isDirectory: true, detail: "97% .wav"),
            ]
        )

        let coreSim = FolderItem(
            id: "demo-simulators",
            name: "Runtimes",
            path: "/Library/Developer/CoreSimulator",
            bytes: 51_200_000_000,
            category: .developer,
            isReclaimable: true,
            contextLabel: "CoreSimulator",
            detailSummary: "6 simulator runtimes · 2 outdated",
            smartTag: .vmRuntime,
            topChildren: [
                FolderChild(name: "iOS 18.5 Simulator", path: "/Library/Developer/CoreSimulator", bytes: 8_840_000_000, isDirectory: false, detail: "Unused 48d"),
                FolderChild(name: "iOS 18.4 Simulator", path: "/Library/Developer/CoreSimulator", bytes: 8_830_000_000, isDirectory: false, detail: "Unused 92d"),
                FolderChild(name: "iOS 26.2 Simulator", path: "/Library/Developer/CoreSimulator", bytes: 8_380_000_000, isDirectory: false, detail: "Ready"),
                FolderChild(name: "iOS 26.5 Simulator", path: "/Library/Developer/CoreSimulator", bytes: 8_490_000_000, isDirectory: false, detail: "Ready"),
            ]
        )

        let ollama = FolderItem(
            id: "demo-ollama",
            name: "models",
            path: "~/.ollama/models",
            bytes: 38_600_000_000,
            category: .caches,
            isReclaimable: true,
            contextLabel: "ollama",
            detailSummary: "5 local LLM weights · Untouched 34d",
            smartTag: .safeCache,
            ageDays: 34,
            topChildren: [
                FolderChild(name: "llama-3.3-70b-q4.gguf", path: "~/.ollama/models/blobs", bytes: 19_800_000_000, isDirectory: false, detail: "Q4_K_M"),
                FolderChild(name: "qwen2.5-coder-32b.gguf", path: "~/.ollama/models/blobs", bytes: 12_200_000_000, isDirectory: false, detail: "Q4_0"),
                FolderChild(name: "nomic-embed-text", path: "~/.ollama/models/blobs", bytes: 6_600_000_000, isDirectory: false, detail: "FP16"),
            ]
        )

        let dlZips = FolderItem(
            id: "demo-zips",
            name: "studio-recordings-*.zip (9)",
            path: "~/Downloads",
            bytes: 24_800_000_000,
            category: .downloads,
            isReclaimable: true,
            contextLabel: "Downloads",
            detailSummary: "9 .zip archives · Untouched 44d",
            smartTag: .archives,
            ageDays: 44,
            topChildren: [
                FolderChild(name: "studio-recordings-part-001.zip", path: "~/Downloads/studio-recordings-part-001.zip", bytes: 3_100_000_000, isDirectory: false),
                FolderChild(name: "studio-recordings-part-002.zip", path: "~/Downloads/studio-recordings-part-002.zip", bytes: 2_900_000_000, isDirectory: false),
                FolderChild(name: "studio-recordings-part-003.zip", path: "~/Downloads/studio-recordings-part-003.zip", bytes: 2_800_000_000, isDirectory: false),
            ]
        )

        let parallels = FolderItem(
            id: "demo-parallels",
            name: "Ubuntu-ARM64.pvm",
            path: "~/Library/Group Containers/Parallels/Ubuntu-ARM64.pvm",
            bytes: 34_200_000_000,
            category: .system,
            isReclaimable: true,
            contextLabel: "Parallels",
            detailSummary: "Virtual disk image · Untouched 19d",
            smartTag: .vmRuntime,
            topChildren: [
                FolderChild(name: "harddisk.hdd", path: "~/Library/Group Containers/Parallels/Ubuntu-ARM64.pvm/harddisk.hdd", bytes: 31_600_000_000, isDirectory: false, detail: "APFS sparse"),
                FolderChild(name: "Snapshots", path: "~/Library/Group Containers/Parallels/Ubuntu-ARM64.pvm/Snapshots", bytes: 2_600_000_000, isDirectory: true),
            ]
        )

        let docker = FolderItem(
            id: "demo-docker",
            name: "Docker.raw",
            path: "~/Library/Containers/com.docker.docker/Data/vms/0/data",
            bytes: 28_400_000_000,
            category: .developer,
            isReclaimable: true,
            contextLabel: "Docker",
            detailSummary: "14 images · 6 unused volumes",
            smartTag: .devBloat
        )

        let pnpm = FolderItem(
            id: "demo-pnpm",
            name: "pnpm-store",
            path: "~/.pnpm-store",
            bytes: 18_400_000_000,
            category: .caches,
            isReclaimable: true,
            contextLabel: "Packages",
            detailSummary: "412k files · Rebuildable cache",
            smartTag: .safeCache
        )

        let nodeMods = FolderItem(
            id: "demo-node",
            name: "node_modules (19 repos)",
            path: "~/Projects/acme-saas/node_modules",
            bytes: 16_800_000_000,
            category: .developer,
            isReclaimable: true,
            contextLabel: "acme-saas",
            detailSummary: "19 projects · Rebuildable deps",
            smartTag: .devBloat,
            deltaBytes: 2_400_000_000,
            topChildren: [
                FolderChild(name: "acme-saas/node_modules", path: "~/Projects/acme-saas/node_modules", bytes: 4_200_000_000, isDirectory: true),
                FolderChild(name: "docs-portal/node_modules", path: "~/Projects/docs-portal/node_modules", bytes: 2_900_000_000, isDirectory: true),
                FolderChild(name: "mobile-app/node_modules", path: "~/Projects/mobile-app/node_modules", bytes: 2_400_000_000, isDirectory: true),
            ]
        )

        let derived = FolderItem(
            id: "demo-derived",
            name: "DerivedData",
            path: "~/Library/Developer/Xcode/DerivedData",
            bytes: 14_200_000_000,
            category: .developer,
            isReclaimable: true,
            contextLabel: "Xcode",
            detailSummary: "Build artifacts · Safe to rebuild",
            smartTag: .safeCache
        )

        let chromeData = FolderItem(
            id: "demo-chrome",
            name: "Chrome/Default",
            path: "~/Library/Application Support/Google/Chrome/Default",
            bytes: 11_400_000_000,
            category: .system,
            isReclaimable: false,
            contextLabel: "Google",
            detailSummary: "Profile caches & IndexedDB",
            smartTag: .appData
        )

        let xcodeApp = FolderItem(
            id: "demo-xcode-app",
            name: "Xcode",
            path: "/Applications/Xcode.app",
            bytes: 12_600_000_000,
            category: .apps,
            isReclaimable: false,
            contextLabel: "Apps",
            detailSummary: "IDE & SDKs",
            smartTag: .appData
        )

        let figmaWork = FolderItem(
            id: "demo-design",
            name: "brand-system-v4",
            path: "~/Documents/Design/brand-system-v4",
            bytes: 13_800_000_000,
            category: .work,
            isReclaimable: false,
            contextLabel: "Design",
            detailSummary: "84 files · 68% .fig",
            smartTag: .cold,
            ageDays: 38
        )

        let steamData = FolderItem(
            id: "demo-steam",
            name: "steamapps",
            path: "~/Library/Application Support/Steam/steamapps",
            bytes: 12_600_000_000,
            category: .system,
            isReclaimable: true,
            contextLabel: "Steam",
            detailSummary: "2 installed titles · Untouched 62d",
            smartTag: .cold,
            ageDays: 62
        )

        let topHogs: [FolderItem] = [
            videoExports, coreSim, ollama, parallels, docker, dlZips, pnpm, nodeMods, derived, figmaWork,
        ]

        let categories: [CategorySlice] = [
            CategorySlice(kind: .media, bytes: 184_200_000_000, fileCount: 12_480, subItems: [videoExports]),
            CategorySlice(kind: .developer, bytes: 176_800_000_000, fileCount: 286_400, subItems: [coreSim, docker, nodeMods, derived]),
            CategorySlice(kind: .work, bytes: 148_600_000_000, fileCount: 44_210, subItems: [figmaWork]),
            CategorySlice(kind: .caches, bytes: 128_400_000_000, fileCount: 162_800, subItems: [ollama, pnpm]),
            CategorySlice(kind: .system, bytes: 123_000_000_000, fileCount: 84_500, subItems: [parallels, steamData, chromeData]),
            CategorySlice(kind: .apps, bytes: 96_400_000_000, fileCount: 168, subItems: [xcodeApp]),
            CategorySlice(kind: .downloads, bytes: 68_862_584_320, fileCount: 412, subItems: [dlZips]),
        ]

        let systemBreakdown: [SystemBreakdownItem] = [
            SystemBreakdownItem(
                id: "os",
                title: "macOS Sealed OS Volume",
                subtitle: "Read-only signed macOS system snapshot (/)",
                bytes: 13_700_000_000,
                kind: "os",
                path: "/",
                colorHex: "#64748B"
            ),
            SystemBreakdownItem(
                id: "preboot",
                title: "Preboot & Recovery",
                subtitle: "Firmware, FileVault preboot & macOS Recovery volumes",
                bytes: 14_100_000_000,
                kind: "os",
                colorHex: "#94A3B8"
            ),
            SystemBreakdownItem(
                id: "vm",
                title: "VM Swap & Sleepimage",
                subtitle: "Active virtual memory swap · clears on restart",
                bytes: 12_400_000_000,
                kind: "vm",
                inspectCommand: "sysctl vm.swapusage && ls -lh /private/var/vm/",
                colorHex: "#EC4899"
            ),
            SystemBreakdownItem(
                id: "containers",
                title: "Virtual Machines & App Containers",
                subtitle: "Parallels VMs, Steam library, browser profiles & App Support",
                bytes: 58_200_000_000,
                kind: "containers",
                path: "~/Library/Application Support",
                colorHex: "#6366F1"
            ),
            SystemBreakdownItem(
                id: "assets",
                title: "Apple Intelligence & System Assets",
                subtitle: "/System/Library/AssetsV2 (Siri, Speech & on-device ML models)",
                bytes: 6_400_000_000,
                kind: "assets",
                path: "/System/Library/AssetsV2",
                colorHex: "#8B5CF6"
            ),
            SystemBreakdownItem(
                id: "unattributed",
                title: "Protected OS & Spotlight Data",
                subtitle: "Root-owned /private/var, Spotlight index, APFS metadata & Time Machine",
                bytes: 18_200_000_000,
                kind: "unattributed",
                inspectCommand: "sudo du -h -d 1 /System/Volumes/Data 2>/dev/null | sort -hr | head -n 20",
                colorHex: "#F59E0B"
            ),
        ]

        let reclaimables: [ReclaimableItem] = [
            ReclaimableItem(
                id: "simulators",
                title: "iOS & macOS Simulators",
                detail: "Unused simulator runtimes and unavailable device images under CoreSimulator.",
                path: "/Library/Developer/CoreSimulator",
                bytes: 51_200_000_000,
                safety: "Review first",
                cleanupCommand: "xcrun simctl runtime list && xcrun simctl delete unavailable"
            ),
            ReclaimableItem(
                id: "pkg-caches",
                title: "Package & Tool Caches",
                detail: "Re-downloadable caches (~/.cache, ~/.npm, ~/.pnpm-store, Homebrew).",
                path: "~/.cache",
                bytes: 32_600_000_000,
                safety: "Safe cache",
                cleanupCommand: "npm cache clean --force && pnpm store prune && brew cleanup -s"
            ),
            ReclaimableItem(
                id: "docker",
                title: "Docker Images & Volumes",
                detail: "Unused container images, dangling build cache, and local volumes.",
                path: "~/Library/Containers/com.docker.docker",
                bytes: 28_400_000_000,
                safety: "Review first",
                cleanupCommand: "docker system df && docker system prune"
            ),
            ReclaimableItem(
                id: "dl-zips",
                title: "Large Zip Archives in Downloads",
                detail: "Archive files larger than 100 MB sitting untouched in ~/Downloads.",
                path: "~/Downloads",
                bytes: 24_800_000_000,
                safety: "Review first",
                cleanupCommand: "find ~/Downloads -maxdepth 2 -name '*.zip' -size +100M -exec ls -lh {} +"
            ),
            ReclaimableItem(
                id: "scattered-dev",
                title: "node_modules & .venv (19 folders)",
                detail: "Scattered rebuildable dependency folders across ~/Projects.",
                path: "~/Projects",
                bytes: 16_800_000_000,
                safety: "Safe cache",
                cleanupCommand: "find ~/Projects -name node_modules -type d -prune -exec du -sh {} + | sort -hr | head -n 20"
            ),
            ReclaimableItem(
                id: "derived-data",
                title: "Xcode DerivedData",
                detail: "Compiled intermediate build products (safe to rebuild on next compile).",
                path: "~/Library/Developer/Xcode/DerivedData",
                bytes: 14_200_000_000,
                safety: "Safe cache",
                cleanupCommand: "rm -rf ~/Library/Developer/Xcode/DerivedData/*"
            ),
        ]

        let totalReclaimable = reclaimables.reduce(Int64(0)) { $0 + $1.bytes }

        return StorageSnapshot(
            scannedAt: now.addingTimeInterval(-8),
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
            categories: categories,
            topHogs: topHogs,
            reclaimables: reclaimables,
            totalReclaimableBytes: totalReclaimable,
            permissionWarnings: [],
            scanDurationSeconds: 14.2,
            systemBreakdown: systemBreakdown,
            localSnapshotCount: 1,
            appleAssetsBytes: 6_400_000_000,
            unattributedBytes: 18_200_000_000,
            isPartialScan: false
        )
    }

    static var history: [HistoryPoint] {
        let now = Date()
        let total: Int64 = 994_662_584_320
        // 24 points spanning ~2 hours showing +18.4 GB gained in the past hour (50.0 -> 68.4 GB)
        let valuesGB: [Double] = [
            44.2, 43.8, 42.6, 44.5, 46.1, 45.8,
            47.4, 48.2, 47.9, 49.3, 49.8, 50.0, // ~1h ago = 50.0 GB
            51.8, 53.2, 52.6, 55.4, 57.1, 58.9,
            61.2, 62.0, 64.5, 65.8, 67.2, 68.4,
        ]
        return valuesGB.enumerated().map { idx, gb in
            let secsAgo = Double((valuesGB.count - 1 - idx) * 300) // 5 min apart
            let free = Int64(gb * 1_000_000_000)
            return HistoryPoint(
                timestamp: now.addingTimeInterval(-secsAgo),
                freeBytes: free,
                usedBytes: total - free,
                purgeableBytes: 4_200_000_000
            )
        }
    }
}
