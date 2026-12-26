import Foundation
import Darwin

struct APFSStats: Sendable {
    var ceilingBytes: Int64 = 0
    var freeBytes: Int64 = 0
    var systemBytes: Int64 = 0
    var prebootBytes: Int64 = 0
    var recoveryBytes: Int64 = 0
    var dataBytes: Int64 = 0
    var vmSwapBytes: Int64 = 0
}

struct SimulatorRuntimeInfo: Sendable {
    var name: String
    var version: String
    var build: String
    var sizeBytes: Int64
    var deletable: Bool
    var lastUsedDays: Int?
    var path: String
}

enum PermissionChecker {
    private static let fdaLock = NSLock()
    nonisolated(unsafe) private static var fdaCache: (value: Bool, at: Date)?

    /// Cached for 5 s: the scanner asks for every protected folder it might enter.
    static func hasFullDiskAccess() -> Bool {
        fdaLock.lock(); defer { fdaLock.unlock() }
        if let c = fdaCache, Date().timeIntervalSince(c.at) < 5 { return c.value }
        let v = probeFullDiskAccess()
        fdaCache = (v, Date())
        return v
    }

    private static func probeFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let probes = [
            "/Library/Application Support/com.apple.TCC",
            "\(home)/Library/Safari",
            "\(home)/Library/Messages",
        ]
        for path in probes {
            if let dir = opendir(path) {
                closedir(dir)
                return true
            }
        }
        return false
    }

    /// Folders protected by macOS privacy (TCC).
    /// Lumen only opens them once Full Disk Access is on, which covers all of them, so no per-folder prompts appear.
    static func isPrivacyProtected(_ path: String) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let protected = [
            "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", ".Trash",
            "Library/Mobile Documents", "Library/CloudStorage",
            "Library/Mail", "Library/Messages", "Library/Safari", "Library/HomeKit",
            "Library/Calendars", "Library/Reminders", "Library/Contacts", "Library/Cookies",
            "Library/Application Support/MobileSync", "Library/Application Support/AddressBook",
            "Library/Application Support/CallHistoryDB", "Library/Application Support/com.apple.TCC",
        ]
        for name in protected {
            let root = "\(home)/\(name)"
            if path == root || path.hasPrefix(root + "/") { return true }
        }
        return false
    }

    static func canReadDirectory(_ path: String) -> Bool {
        if isPrivacyProtected(path) && !hasFullDiskAccess() { return false }
        if let dir = opendir(path) {
            closedir(dir)
            return true
        }
        let err = errno
        return !(err == EACCES || err == EPERM)
    }

    static func blockedUserFolders(home: String) -> [String] {
        if hasFullDiskAccess() { return [] }
        // Don't probe: opening these without Full Disk Access is what triggers the per-folder prompts.
        return ["\(home)/Documents", "\(home)/Downloads", "\(home)/Desktop"]
    }
}

private final class StripedInodeSet {
    private let locks = (0..<64).map { _ in NSLock() }
    private var sets = (0..<64).map { _ in Set<UInt64>() }

    @inline(__always)
    func insertIfNew(_ ino: UInt64) -> Bool {
        let idx = Int(ino & 63)
        locks[idx].lock()
        let inserted = sets[idx].insert(ino).inserted
        locks[idx].unlock()
        return inserted
    }
}

private final class ScanContext {
    let rootDev: Int32
    let home: String
    private let seenHardlinks = StripedInodeSet()

    init(rootDev: Int32, home: String) {
        self.rootDev = rootDev
        self.home = home
    }

    @inline(__always)
    func shouldCount(ino: UInt64, nlink: UInt16) -> Bool {
        if nlink <= 1 { return true }
        return seenHardlinks.insertIfNew(ino)
    }
}

private struct PrefixCluster {
    var prefix: String
    var ext: String
    var count: Int
    var bytes: Int64
    var samplePath: String
}

private struct DirectFileEntry {
    var name: String
    var path: String
    var bytes: Int64
}

private final class DirNode {
    let path: String
    let name: String
    let category: StorageCategoryKind
    var selfBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var fileCount: Int = 0
    var directFileCount: Int = 0
    var subdirCount: Int = 0
    var newestMtime: Int64 = 0
    var extBytes: [String: Int64] = [:]
    var topDirectFiles: [DirectFileEntry] = []
    var directCluster: PrefixCluster? = nil
    var children: [DirNode] = []

    init(path: String, name: String, category: StorageCategoryKind) {
        self.path = path
        self.name = name
        self.category = category
    }

    func mergeExt(_ other: [String: Int64]) {
        for (k, v) in other {
            extBytes[k, default: 0] += v
        }
        if extBytes.count > 24 {
            let kept = extBytes.sorted { $0.value > $1.value }.prefix(12)
            extBytes = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
    }
}

private struct BucketResult {
    var categoryBytes: [StorageCategoryKind: Int64] = [:]
    var categoryFiles: [StorageCategoryKind: Int] = [:]
    var rootNodes: [DirNode] = []
    var downloadsInstallerBytes: Int64 = 0
    var downloadsLargeZipBytes: Int64 = 0
    var coreSimBytes: Int64 = 0
    var derivedDataBytes: Int64 = 0
    var pkgCachesBytes: Int64 = 0
    var libCachesBytes: Int64 = 0
    var trashBytes: Int64 = 0
    var dockerBytes: Int64 = 0
    var appleAssetsBytes: Int64 = 0
    var scatteredDevBytes: Int64 = 0
    var scatteredDevCount: Int = 0

    mutating func add(bytes: Int64, category: StorageCategoryKind) {
        categoryBytes[category, default: 0] += bytes
        categoryFiles[category, default: 0] += 1
    }

    mutating func merge(_ other: BucketResult) {
        for (k, v) in other.categoryBytes { categoryBytes[k, default: 0] += v }
        for (k, v) in other.categoryFiles { categoryFiles[k, default: 0] += v }
        rootNodes.append(contentsOf: other.rootNodes)
        downloadsInstallerBytes += other.downloadsInstallerBytes
        downloadsLargeZipBytes += other.downloadsLargeZipBytes
        coreSimBytes += other.coreSimBytes
        derivedDataBytes += other.derivedDataBytes
        pkgCachesBytes += other.pkgCachesBytes
        libCachesBytes += other.libCachesBytes
        trashBytes += other.trashBytes
        dockerBytes += other.dockerBytes
        appleAssetsBytes += other.appleAssetsBytes
        scatteredDevBytes += other.scatteredDevBytes
        scatteredDevCount += other.scatteredDevCount
    }
}

enum DiskScanner {
    private static let retainThreshold: Int64 = 100_000_000        // retain DirNodes >= 100 MB
    private static let pinpointThreshold: Int64 = 500_000_000      // general culprits >= 500 MB
    private static let systemPinpointThreshold: Int64 = 250_000_000 // granular macOS & VM items >= 250 MB
    private static let scanTimeoutSeconds: TimeInterval = 180.0

    private static let heavyMediaExts: Set<String> = [
        "mp4", "mov", "mkv", "wav", "mp3", "m4a", "webm", "mpg", "mpeg", "avi", "prores"
    ]
    private static let mediaSummaryExts: Set<String> = [
        "mp4", "mov", "mkv", "wav", "mp3", "m4a", "webm", "png", "jpg", "jpeg", "webp", "heic", "mpg", "mpeg"
    ]
    private static let archiveExts: Set<String> = [
        "zip", "dmg", "pkg", "tar", "gz", "tgz", "7z", "rar", "bz2", "xz"
    ]
    private static let devDirNames: Set<String> = [
        "node_modules", ".venv", "venv", "target", ".gradle", ".next", ".astro",
        "DerivedData", ".pnpm", ".pub-cache", ".build", ".turbo"
    ]
    private static let scatteredDevNames: Set<String> = ["node_modules", ".venv", "venv"]
    private static let mediaDirTokens: Set<String> = [
        "Movies", "Pictures", "Music", "Renders", "Exports", "Footage", "Videos", "Podcasts", "Audio", "Media"
    ]

    private static let genericContainers: Set<String> = [
        "Documents", "Downloads", "Desktop", "Library", "Application Support",
        "Caches", "Containers", "Group Containers", "Developer", "work", "content",
        "Projects", "Code", "repos", "workspace", ".cache", ".claude", ".gemini",
        ".codex", ".cursor", "worktrees", "Users", "Google", "Data", "Applications",
        "opt", "homebrew", "local", "AssetsV2", "Shared"
    ]

    private static let stopDrillNames: Set<String> = [
        "node_modules", ".venv", "venv", "DerivedData", "CoreSimulator",
        "steamapps", "vm_bundles", "Pods", "pnpm", ".git", "models", "ollama",
        "codebase-memory-mcp", "uv", "puppeteer", "ms-playwright", "Yarn", "CocoaPods",
        "CommandLineTools", "DeveloperDiskImages", "CoreDevice", "Parallels"
    ]

    private static let safeCacheTokens: [String] = [
        "/Library/Caches/", "/.cache/", "/.npm", "/.pnpm-store", "/Library/pnpm",
        "/.yarn", "/DerivedData", "/Cache.noindex", "/CachedData", ".ShipIt",
        "/CocoaPods", "/ms-playwright", "/puppeteer", "/uv", "/Homebrew", "/ReactNative",
        "/.ollama", "/.huggingface", "/.lmstudio", "/var/folders/"
    ]

    private static let vmRuntimeTokens: [String] = [
        "vm_bundles", "CoreSimulator", "com.docker.docker", "/.docker", "codex-runtimes",
        ".pvm", "Parallels", "MobileAsset_iOSSimulatorRuntime", "UTM", "OrbStack"
    ]

    private static let skipBreadcrumbSegments: Set<String> = [
        "Users", "Documents", "work", "Library", "Application Support",
        ".claude", "worktrees", "Containers", "Data", "Group Containers"
    ]

    private static let explicitCacheDots: Set<String> = [
        ".npm", ".pnpm-store", ".yarn", ".gemini", ".claude", ".codex", ".cursor",
        ".playwright-mcp", ".cache"
    ]
    private static let explicitDevDots: Set<String> = [
        ".gradle", ".cargo", ".rustup", ".android", ".docker", ".cocoapods",
        ".pub-cache", ".nvm", ".pyenv", ".rbenv", ".rvm", ".m2", ".nuget", ".dotnet", ".swiftpm"
    ]
    private static let knownCacheOrAIDotHints: [String] = [
        "cache", "ollama", "hugging", "lmstudio", "codeium", "windsurf", "vscode",
        "kiro", "sonarlint", "opencode", "grok", "claude", "gemini", "codex", "cursor",
        "antigravity", "expo", "dart", "mcp", "ai", "llm", "playwright"
    ]

    static func scan(
        previous: StorageSnapshot?,
        onUpdate: @escaping @Sendable (StorageSnapshot, String, Bool) -> Void
    ) {
        let start = Date()
        let live = SharedStore.readLiveVolumeStats()
        let apfs = readAPFSStats()
        let simRuntimes = readSimulatorRuntimes()
        let localSnapshots = readLocalSnapshotCount()

        let totalBytes = apfs.ceilingBytes > 0 ? apfs.ceilingBytes : (live?.totalBytes ?? 0)
        let freeBytes = live?.freeBytes ?? apfs.freeBytes
        let purgeableBytes = live?.purgeableBytes ?? 0
        let usedBytes = max(0, totalBytes - freeBytes)
        let volumeName = live?.volumeName ?? "Macintosh HD"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let hasFDA = PermissionChecker.hasFullDiskAccess()
        let initialBlocked = PermissionChecker.blockedUserFolders(home: home)
        let hasPrevious = (previous != nil && !(previous!.topHogs.isEmpty))

        // Stage 1 (<200ms): zero-flicker update — preserve previous breakdown if available
        if var prev = previous, hasPrevious {
            prev.volumeName = volumeName
            prev.totalBytes = totalBytes
            prev.freeBytes = freeBytes
            prev.usedBytes = usedBytes
            prev.purgeableBytes = purgeableBytes
            prev.permissionWarnings = initialBlocked
            if apfs.vmSwapBytes > 0 { prev.vmSwapBytes = apfs.vmSwapBytes }
            if apfs.systemBytes > 0 { prev.apfsSystemBytes = apfs.systemBytes }
            if apfs.prebootBytes > 0 { prev.apfsPrebootBytes = apfs.prebootBytes }
            if apfs.recoveryBytes > 0 { prev.apfsRecoveryBytes = apfs.recoveryBytes }
            if apfs.dataBytes > 0 { prev.apfsDataBytes = apfs.dataBytes }
            prev.localSnapshotCount = localSnapshots
            onUpdate(prev, "Refreshing breakdown…", false)
        } else {
            let initialSnap = buildSnapshot(
                merged: BucketResult(),
                volumeName: volumeName,
                totalBytes: totalBytes,
                usedBytes: usedBytes,
                freeBytes: freeBytes,
                purgeableBytes: purgeableBytes,
                apfs: apfs,
                simRuntimes: simRuntimes,
                localSnapshotCount: localSnapshots,
                home: home,
                warnings: initialBlocked,
                isPartialScan: true,
                scanDuration: Date().timeIntervalSince(start),
                previousMap: previous?.hogSizeMap
            )
            onUpdate(initialSnap, "Pinpointing space culprits…", false)
        }

        var rootStat = stat()
        guard lstat(home, &rootStat) == 0 else {
            let errSnap = StorageSnapshot(
                scannedAt: Date(),
                volumeName: volumeName,
                totalBytes: totalBytes,
                usedBytes: usedBytes,
                freeBytes: freeBytes,
                purgeableBytes: purgeableBytes,
                vmSwapBytes: apfs.vmSwapBytes,
                categories: previous?.categories ?? [],
                topHogs: previous?.topHogs ?? [],
                reclaimables: previous?.reclaimables ?? [],
                totalReclaimableBytes: previous?.totalReclaimableBytes ?? 0,
                permissionWarnings: initialBlocked,
                scanDurationSeconds: Date().timeIntervalSince(start),
                hogSizeMap: previous?.hogSizeMap,
                systemBreakdown: previous?.systemBreakdown,
                localSnapshotCount: localSnapshots,
                isPartialScan: true
            )
            onUpdate(errSnap, "Unable to inspect home directory", true)
            return
        }

        let ctx = ScanContext(rootDev: rootStat.st_dev, home: home)

        struct ScanJob {
            let label: String
            let run: () -> BucketResult
        }

        var jobs: [ScanJob] = []

        // 1. Applications
        jobs.append(ScanJob(label: "Applications") {
            var res = BucketResult()
            for appRoot in ["/Applications", "\(home)/Applications"] {
                if let node = walkTree(appRoot, baseCategory: .apps, smartClassify: false, ctx: ctx, res: &res) {
                    res.rootNodes.append(node)
                }
            }
            return res
        })

        // 2. Developer, Xcode & Simulator Runtimes (including AssetsV2 simulator disk images)
        jobs.append(ScanJob(label: "Simulators & Xcode") {
            var res = BucketResult()
            let libDev = "/Library/Developer"
            if let children = listChildren(libDev) {
                for ch in children {
                    let p = "\(libDev)/\(ch)"
                    if let n = walkTree(p, baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                        if ch == "CoreSimulator" { res.coreSimBytes += n.totalBytes }
                        res.rootNodes.append(n)
                    }
                }
            }
            let simAssetDir = "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime"
            if let n = walkTree(simAssetDir, baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                res.coreSimBytes += n.totalBytes
                // Will be enriched with simctl runtime names in buildSnapshot
                res.rootNodes.append(n)
            }
            let userDev = "\(home)/Library/Developer"
            if let children = listChildren(userDev) {
                let devNode = DirNode(path: userDev, name: "Developer", category: .developer)
                for ch in children {
                    let p = "\(userDev)/\(ch)"
                    if let n = walkTree(p, baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                        if ch == "CoreSimulator" { res.coreSimBytes += n.totalBytes }
                        if ch == "Xcode" {
                            if let dd = n.children.first(where: { $0.name == "DerivedData" }) {
                                res.derivedDataBytes += dd.totalBytes
                            }
                        }
                        devNode.totalBytes += n.totalBytes
                        devNode.fileCount += n.fileCount
                        devNode.newestMtime = max(devNode.newestMtime, n.newestMtime)
                        devNode.children.append(n)
                    }
                }
                devNode.children.sort { $0.totalBytes > $1.totalBytes }
                if devNode.totalBytes >= retainThreshold {
                    res.rootNodes.append(devNode)
                }
            }
            return res
        })

        // 3. /opt & /usr/local toolchains (Homebrew, etc.)
        jobs.append(ScanJob(label: "Homebrew & /opt") {
            var res = BucketResult()
            if let optKids = listChildren("/opt") {
                for ch in optKids {
                    let p = "/opt/\(ch)"
                    if ch == "homebrew", let hbKids = listChildren(p) {
                        let hbNode = DirNode(path: p, name: "homebrew", category: .developer)
                        for sub in hbKids {
                            let sp = "\(p)/\(sub)"
                            if sub == "Caches" {
                                if let cn = walkTree(sp, baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                                    res.pkgCachesBytes += cn.totalBytes
                                    res.rootNodes.append(cn)
                                }
                            } else {
                                let cat: StorageCategoryKind = (sub == "Caskroom") ? .apps : .developer
                                if let sn = walkTree(sp, baseCategory: cat, smartClassify: false, ctx: ctx, res: &res) {
                                    hbNode.totalBytes += sn.totalBytes
                                    hbNode.fileCount += sn.fileCount
                                    hbNode.newestMtime = max(hbNode.newestMtime, sn.newestMtime)
                                    hbNode.children.append(sn)
                                }
                            }
                        }
                        hbNode.children.sort { $0.totalBytes > $1.totalBytes }
                        if hbNode.totalBytes >= retainThreshold {
                            res.rootNodes.append(hbNode)
                        }
                    } else if let n = walkTree(p, baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                        res.rootNodes.append(n)
                    }
                }
            }
            if let n = walkTree("/usr/local", baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                res.rootNodes.append(n)
            }
            return res
        })

        // 4. ~/Library/Caches
        jobs.append(ScanJob(label: "Library/Caches") {
            var res = BucketResult()
            if let n = walkTree("\(home)/Library/Caches", baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                res.libCachesBytes += n.totalBytes
                res.rootNodes.append(n)
            }
            return res
        })

        // 5. ~/Library/pnpm
        jobs.append(ScanJob(label: "Library/pnpm") {
            var res = BucketResult()
            if let n = walkTree("\(home)/Library/pnpm", baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                res.pkgCachesBytes += n.totalBytes
                res.rootNodes.append(n)
            }
            return res
        })

        // 6. ~/Library/Application Support
        jobs.append(ScanJob(label: "Application Support") {
            var res = BucketResult()
            let asRoot = "\(home)/Library/Application Support"
            if let children = listChildren(asRoot) {
                let container = DirNode(path: asRoot, name: "Application Support", category: .system)
                for ch in children {
                    let sp = "\(asRoot)/\(ch)"
                    if ch == "Google" {
                        if let gKids = listChildren(sp) {
                            let gNode = DirNode(path: sp, name: "Google", category: .system)
                            for g in gKids {
                                let gp = "\(sp)/\(g)"
                                let gCat: StorageCategoryKind = (g == "DriveFS") ? .caches : .system
                                if let gn = walkTree(gp, baseCategory: gCat, smartClassify: false, ctx: ctx, res: &res) {
                                    gNode.totalBytes += gn.totalBytes
                                    gNode.fileCount += gn.fileCount
                                    gNode.newestMtime = max(gNode.newestMtime, gn.newestMtime)
                                    gNode.children.append(gn)
                                }
                            }
                            gNode.children.sort { $0.totalBytes > $1.totalBytes }
                            if gNode.totalBytes >= retainThreshold {
                                container.totalBytes += gNode.totalBytes
                                container.fileCount += gNode.fileCount
                                container.newestMtime = max(container.newestMtime, gNode.newestMtime)
                                container.children.append(gNode)
                            }
                        }
                    } else if let sn = walkTree(sp, baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                        container.totalBytes += sn.totalBytes
                        container.fileCount += sn.fileCount
                        container.newestMtime = max(container.newestMtime, sn.newestMtime)
                        container.children.append(sn)
                    }
                }
                container.children.sort { $0.totalBytes > $1.totalBytes }
                if container.totalBytes >= retainThreshold {
                    res.rootNodes.append(container)
                }
            }
            return res
        })

        // 7. ~/Library (Other) — avoid 883 cross-app TCC container stalls when in Standard Mode
        jobs.append(ScanJob(label: "Library (Other)") {
            var res = BucketResult()
            let lib = "\(home)/Library"
            var skip: Set<String> = ["CloudStorage", "Mobile Documents", "Developer", "Caches", "pnpm", "Application Support", "Containers", "Group Containers"]
            if !hasFDA {
                skip.formUnion(["Mail", "Messages", "Safari", "HomeKit", "Suggestions"])
            }
            if let children = listChildren(lib) {
                for ch in children where !skip.contains(ch) {
                    let p = "\(lib)/\(ch)"
                    if let n = walkTree(p, baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                        res.rootNodes.append(n)
                    }
                }
            }
            return res
        })

        // 7b & 7c. Split Containers & Group Containers into dedicated concurrent jobs when Full Disk Access is granted
        if hasFDA {
            jobs.append(ScanJob(label: "Library/Containers") {
                var res = BucketResult()
                let p = "\(home)/Library/Containers"
                if let cKids = listChildren(p) {
                    let cNode = DirNode(path: p, name: "Containers", category: .system)
                    for sub in cKids {
                        let sp = "\(p)/\(sub)"
                        let isDocker = (sub == "com.docker.docker")
                        if let sn = walkTree(sp, baseCategory: isDocker ? .developer : .system, smartClassify: false, ctx: ctx, res: &res) {
                            if isDocker { res.dockerBytes += sn.totalBytes }
                            cNode.totalBytes += sn.totalBytes
                            cNode.fileCount += sn.fileCount
                            cNode.newestMtime = max(cNode.newestMtime, sn.newestMtime)
                            cNode.children.append(sn)
                        }
                    }
                    cNode.children.sort { $0.totalBytes > $1.totalBytes }
                    if cNode.totalBytes >= retainThreshold {
                        res.rootNodes.append(cNode)
                    }
                }
                return res
            })
            jobs.append(ScanJob(label: "Library/Group Containers") {
                var res = BucketResult()
                let p = "\(home)/Library/Group Containers"
                if let gKids = listChildren(p) {
                    let gNode = DirNode(path: p, name: "Group Containers", category: .system)
                    for sub in gKids {
                        let sp = "\(p)/\(sub)"
                        if let sn = walkTree(sp, baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                            gNode.totalBytes += sn.totalBytes
                            gNode.fileCount += sn.fileCount
                            gNode.newestMtime = max(gNode.newestMtime, sn.newestMtime)
                            gNode.children.append(sn)
                        }
                    }
                    gNode.children.sort { $0.totalBytes > $1.totalBytes }
                    if gNode.totalBytes >= retainThreshold {
                        res.rootNodes.append(gNode)
                    }
                }
                return res
            })
        }

        // 8. System Libraries, Apple Intelligence Assets & Per-User Darwin Temp/Cache
        jobs.append(ScanJob(label: "System & Apple Assets") {
            var res = BucketResult()
            let assetsRoot = "/System/Library/AssetsV2"
            if let assetKids = listChildren(assetsRoot) {
                let assetsNode = DirNode(path: assetsRoot, name: "AssetsV2", category: .system)
                for ch in assetKids where ch != "com_apple_MobileAsset_iOSSimulatorRuntime" {
                    let ap = "\(assetsRoot)/\(ch)"
                    if let n = walkTree(ap, baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                        res.appleAssetsBytes += n.totalBytes
                        assetsNode.totalBytes += n.totalBytes
                        assetsNode.fileCount += n.fileCount
                        assetsNode.newestMtime = max(assetsNode.newestMtime, n.newestMtime)
                        if n.totalBytes >= retainThreshold {
                            assetsNode.children.append(n)
                        }
                    }
                }
                assetsNode.children.sort { $0.totalBytes > $1.totalBytes }
                if assetsNode.totalBytes >= retainThreshold {
                    res.rootNodes.append(assetsNode)
                }
            }
            for sysPath in ["/Library/Application Support", "/Library/Updates", "/Library/Frameworks", "/Users/Shared", "/private/var/log", "/private/var/tmp"] {
                if let n = walkTree(sysPath, baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                    res.rootNodes.append(n)
                }
            }
            if let n = walkTree("/Library/Caches", baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                res.libCachesBytes += n.totalBytes
                res.rootNodes.append(n)
            }
            for csKey in [_CS_DARWIN_USER_CACHE_DIR, _CS_DARWIN_USER_TEMP_DIR] {
                if let dPath = readConfstr(csKey) {
                    if let n = walkTree(dPath, baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                        res.libCachesBytes += n.totalBytes
                        if n.totalBytes >= retainThreshold {
                            res.rootNodes.append(n)
                        }
                    }
                }
            }
            return res
        })

        // 9. ~/.cache (own parallel job)
        jobs.append(ScanJob(label: ".cache") {
            var res = BucketResult()
            if let n = walkTree("\(home)/.cache", baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                res.pkgCachesBytes += n.totalBytes
                res.rootNodes.append(n)
            }
            return res
        })

        // 10. Explicit AI agent dirs & package caches
        jobs.append(ScanJob(label: "AI & Pkg Caches") {
            var res = BucketResult()
            let entries: [(String, Bool)] = [
                (".npm", true), (".pnpm-store", true), (".yarn", true),
                (".gemini", false), (".claude", false), (".codex", false),
                (".cursor", false), (".playwright-mcp", true),
            ]
            for (name, isPkg) in entries {
                if let n = walkTree("\(home)/\(name)", baseCategory: .caches, smartClassify: false, ctx: ctx, res: &res) {
                    if isPkg { res.pkgCachesBytes += n.totalBytes }
                    res.rootNodes.append(n)
                }
            }
            return res
        })

        // 11. Dev toolchains
        jobs.append(ScanJob(label: "Dev Toolchains") {
            var res = BucketResult()
            for name in explicitDevDots {
                if let n = walkTree("\(home)/\(name)", baseCategory: .developer, smartClassify: false, ctx: ctx, res: &res) {
                    if name == ".docker" { res.dockerBytes += n.totalBytes }
                    res.rootNodes.append(n)
                }
            }
            return res
        })

        // 12. Remaining hidden dot-dirs in ~ (e.g. .ollama, .vscode, .codeium, .local, .config, etc.)
        jobs.append(ScanJob(label: "Hidden Tool Dirs") {
            var res = BucketResult()
            let alreadyHandled = explicitCacheDots.union(explicitDevDots).union([".Trash"])
            if let entries = listChildren(home) {
                for name in entries where name.hasPrefix(".") && !alreadyHandled.contains(name) {
                    let lower = name.lowercased()
                    let full = "\(home)/\(name)"
                    let cat: StorageCategoryKind
                    if knownCacheOrAIDotHints.contains(where: { lower.contains($0) }) {
                        cat = .caches
                    } else if lower.contains("local") || lower.contains("config") || lower.contains("sdk") || lower.contains("venv") || lower.contains("java") {
                        cat = .developer
                    } else {
                        cat = .system
                    }
                    if let n = walkTree(full, baseCategory: cat, smartClassify: false, ctx: ctx, res: &res) {
                        res.rootNodes.append(n)
                    }
                }
            }
            return res
        })

        // 13. Trash (only readable with Full Disk Access)
        jobs.append(ScanJob(label: "Trash") {
            var res = BucketResult()
            guard hasFDA else { return res }
            if PermissionChecker.canReadDirectory("\(home)/.Trash"),
               let n = walkTree("\(home)/.Trash", baseCategory: .system, smartClassify: false, ctx: ctx, res: &res) {
                res.trashBytes += n.totalBytes
                res.rootNodes.append(n)
            }
            return res
        })

        // 14. Standard media libraries
        jobs.append(ScanJob(label: "Media libraries") {
            var res = BucketResult()
            guard hasFDA else { return res }
            for name in ["Movies", "Music", "Pictures"] {
                if let n = walkTree("\(home)/\(name)", baseCategory: .media, smartClassify: false, ctx: ctx, res: &res) {
                    res.rootNodes.append(n)
                }
            }
            return res
        })

        // 15. Other non-hidden home dirs (Projects, Code, etc.)
        let handledNonHidden: Set<String> = [
            "Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures",
            "Library", "Applications", "Public", "Google Drive"
        ]
        jobs.append(ScanJob(label: "Home projects") {
            var res = BucketResult()
            if let entries = listChildren(home) {
                for name in entries where !name.hasPrefix(".") && !handledNonHidden.contains(name) {
                    if let n = walkTree("\(home)/\(name)", baseCategory: .work, smartClassify: true, ctx: ctx, res: &res) {
                        res.rootNodes.append(n)
                    }
                }
            }
            return res
        })

        // 16. Downloads & Desktop
        jobs.append(ScanJob(label: "Downloads") {
            var res = BucketResult()
            if PermissionChecker.canReadDirectory("\(home)/Downloads"),
               let n = walkTree("\(home)/Downloads", baseCategory: .downloads, smartClassify: false, isDownloads: true, ctx: ctx, res: &res) {
                res.rootNodes.append(n)
            }
            return res
        })
        jobs.append(ScanJob(label: "Desktop") {
            var res = BucketResult()
            if PermissionChecker.canReadDirectory("\(home)/Desktop"),
               let n = walkTree("\(home)/Desktop", baseCategory: .work, smartClassify: true, ctx: ctx, res: &res) {
                res.rootNodes.append(n)
            }
            return res
        })

        // 17+. Parallelized ~/Documents (splits immediate subdirs + large work/Projects/Code containers concurrently)
        let docsRoot = "\(home)/Documents"
        if PermissionChecker.canReadDirectory(docsRoot), let docEntries = listChildren(docsRoot) {
            jobs.append(ScanJob(label: "Documents (root files)") {
                var res = BucketResult()
                if let node = walkDirectFilesOnly(docsRoot, name: "Documents", category: .work, ctx: ctx, res: &res) {
                    res.rootNodes.append(node)
                }
                return res
            })
            let splitParents: Set<String> = ["work", "Projects", "Code", "repos", "workspace"]
            for name in docEntries {
                let childPath = "\(docsRoot)/\(name)"
                var st = stat()
                guard lstat(childPath, &st) == 0, st.st_dev == ctx.rootDev, (st.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }
                if splitParents.contains(name), let grandKids = listChildren(childPath), grandKids.count >= 4 {
                    jobs.append(ScanJob(label: "Documents/\(name) (root)") {
                        var res = BucketResult()
                        if let node = walkDirectFilesOnly(childPath, name: name, category: .work, ctx: ctx, res: &res) {
                            res.rootNodes.append(node)
                        }
                        return res
                    })
                    for gk in grandKids {
                        let gp = "\(childPath)/\(gk)"
                        var gst = stat()
                        guard lstat(gp, &gst) == 0, gst.st_dev == ctx.rootDev, (gst.st_mode & S_IFMT) == S_IFDIR else {
                            continue
                        }
                        jobs.append(ScanJob(label: "\(name)/\(gk)") {
                            var res = BucketResult()
                            if let node = walkTree(gp, baseCategory: .work, smartClassify: true, ctx: ctx, res: &res) {
                                res.rootNodes.append(node)
                            }
                            return res
                        })
                    }
                } else {
                    jobs.append(ScanJob(label: "Documents/\(name)") {
                        var res = BucketResult()
                        if let node = walkTree(childPath, baseCategory: .work, smartClassify: true, ctx: ctx, res: &res) {
                            res.rootNodes.append(node)
                        }
                        return res
                    })
                }
            }
        }

        let opQueue = OperationQueue()
        opQueue.name = "app.uselumen.lumen.scan"
        opQueue.maxConcurrentOperationCount = max(8, ProcessInfo.processInfo.activeProcessorCount)
        opQueue.qualityOfService = .userInitiated
        let group = DispatchGroup()
        let stateLock = NSLock()
        var merged = BucketResult()
        var pendingLabels = Set(jobs.map(\.label))
        var doneCount = 0
        var lastEmit = Date()
        var timedOut = false
        let finalBlocked = PermissionChecker.blockedUserFolders(home: home)

        let emitLocked: (_ label: String, _ isFinal: Bool, _ isPartial: Bool) -> Void = { label, isFinal, isPartial in
            let snap = buildSnapshot(
                merged: merged,
                volumeName: volumeName,
                totalBytes: totalBytes,
                usedBytes: usedBytes,
                freeBytes: freeBytes,
                purgeableBytes: purgeableBytes,
                apfs: apfs,
                simRuntimes: simRuntimes,
                localSnapshotCount: localSnapshots,
                home: home,
                warnings: finalBlocked,
                isPartialScan: isPartial,
                scanDuration: Date().timeIntervalSince(start),
                previousMap: previous?.hogSizeMap
            )
            lastEmit = Date()
            let status: String
            if isFinal {
                status = isPartial ? "Partial scan (\(pendingLabels.count) large folders skipped)" : "Updated just now"
            } else {
                status = "Scanned \(label) (\(doneCount)/\(jobs.count))…"
            }
            stateLock.unlock()
            onUpdate(snap, status, isFinal)
        }

        for job in jobs {
            group.enter()
            opQueue.addOperation {
                let part = autoreleasepool { job.run() }
                stateLock.lock()
                merged.merge(part)
                pendingLabels.remove(job.label)
                doneCount += 1
                let allDone = pendingLabels.isEmpty
                let shouldEmit: Bool
                if allDone || timedOut {
                    shouldEmit = true
                } else if hasPrevious {
                    shouldEmit = false
                } else {
                    shouldEmit = Date().timeIntervalSince(lastEmit) >= 2.0
                }
                if shouldEmit {
                    emitLocked(job.label, allDone || timedOut, !allDone)
                } else {
                    stateLock.unlock()
                }
                group.leave()
            }
        }

        let waitResult = group.wait(timeout: .now() + scanTimeoutSeconds)
        if waitResult == .timedOut {
            stateLock.lock()
            timedOut = true
            if !pendingLabels.isEmpty {
                emitLocked("timeout", true, true)
            } else {
                stateLock.unlock()
            }
        }
    }

    // MARK: - Snapshot Assembly & Differentiation

    private static func buildSnapshot(
        merged: BucketResult,
        volumeName: String,
        totalBytes: Int64,
        usedBytes: Int64,
        freeBytes: Int64,
        purgeableBytes: Int64,
        apfs: APFSStats,
        simRuntimes: [SimulatorRuntimeInfo],
        localSnapshotCount: Int,
        home: String,
        warnings: [String],
        isPartialScan: Bool,
        scanDuration: TimeInterval,
        previousMap: [String: Int64]?
    ) -> StorageSnapshot {
        let nonSystemSum = StorageCategoryKind.allCases
            .filter { $0 != .system }
            .reduce(Int64(0)) { $0 + (merged.categoryBytes[$1] ?? 0) }
        let scannedSystem = merged.categoryBytes[.system] ?? 0
        let appleAssets = min(scannedSystem, merged.appleAssetsBytes)
        let vmAndContainers = max(0, scannedSystem - appleAssets)

        let apfsOS = apfs.systemBytes
        let apfsPrebootRec = apfs.prebootBytes + apfs.recoveryBytes
        let apfsVM = apfs.vmSwapBytes
        let apfsNonData = apfsOS + apfsPrebootRec + apfsVM

        var finalCatBytes: [StorageCategoryKind: Int64] = merged.categoryBytes
        let totalSystem: Int64
        let unattributedBytes: Int64

        if nonSystemSum >= usedBytes {
            totalSystem = 0
            unattributedBytes = 0
        } else {
            totalSystem = usedBytes - nonSystemSum
            unattributedBytes = max(0, totalSystem - apfsNonData - vmAndContainers - appleAssets)
        }
        finalCatBytes[.system] = totalSystem

        // Build differentiated macOS & VM breakdown summing cleanly to totalSystem
        var systemBreakdown: [SystemBreakdownItem] = []
        let hasFDA = PermissionChecker.hasFullDiskAccess()
        if apfsOS > 0 {
            systemBreakdown.append(SystemBreakdownItem(
                id: "os",
                title: "macOS Sealed OS Volume",
                subtitle: "Read-only signed macOS system snapshot (/)",
                bytes: apfsOS,
                kind: "os",
                path: "/",
                colorHex: "#64748B"
            ))
        }
        if apfsPrebootRec > 0 {
            systemBreakdown.append(SystemBreakdownItem(
                id: "preboot",
                title: "Preboot & Recovery",
                subtitle: "Firmware, FileVault preboot & macOS Recovery volumes",
                bytes: apfsPrebootRec,
                kind: "os",
                colorHex: "#94A3B8"
            ))
        }
        if apfsVM > 0 {
            systemBreakdown.append(SystemBreakdownItem(
                id: "vm",
                title: "VM Swap & Sleepimage",
                subtitle: "Active virtual memory swap · clears on restart",
                bytes: apfsVM,
                kind: "vm",
                inspectCommand: "sysctl vm.swapusage && ls -lh /private/var/vm/",
                colorHex: "#EC4899"
            ))
        }
        if vmAndContainers > 0 {
            let clamped = min(vmAndContainers, max(0, totalSystem - apfsNonData))
            if clamped > 0 {
                systemBreakdown.append(SystemBreakdownItem(
                    id: "containers",
                    title: "Virtual Machines & App Containers",
                    subtitle: "Parallels VMs, Steam, browser profiles, /Library & App Support",
                    bytes: clamped,
                    kind: "containers",
                    path: "\(home)/Library/Application Support",
                    colorHex: "#6366F1"
                ))
            }
        }
        if appleAssets > 0 {
            let clamped = min(appleAssets, max(0, totalSystem - apfsNonData - min(vmAndContainers, max(0, totalSystem - apfsNonData))))
            if clamped > 0 {
                systemBreakdown.append(SystemBreakdownItem(
                    id: "assets",
                    title: "Apple Intelligence & System Assets",
                    subtitle: "/System/Library/AssetsV2 (Siri, Speech & on-device ML models)",
                    bytes: clamped,
                    kind: "assets",
                    path: "/System/Library/AssetsV2",
                    colorHex: "#8B5CF6"
                ))
            }
        }
        if unattributedBytes >= 100_000_000 {
            let itemTitle = hasFDA ? "Protected OS & Spotlight Data" : "Protected App Containers, Trash & OS"
            let reason: String
            if isPartialScan {
                reason = "Some very large folders were still scanning — click Rescan to refine."
            } else if !hasFDA {
                reason = "Standard Mode hides sandboxed Containers (Parallels, Docker), ~/.Trash, Mail & root /private/var. Grant Full Disk Access to break these down."
            } else {
                reason = "Root-owned /private/var, Spotlight index, APFS metadata, and Time Machine / OS data."
            }
            systemBreakdown.append(SystemBreakdownItem(
                id: "unattributed",
                title: itemTitle,
                subtitle: reason,
                bytes: unattributedBytes,
                kind: "unattributed",
                inspectCommand: "sudo du -h -d 1 /System/Volumes/Data 2>/dev/null | sort -hr | head -n 20",
                colorHex: "#F59E0B"
            ))
        }

        // Pinpoint smart culprits across all root trees
        let nowSec = Int64(Date().timeIntervalSince1970)
        var rawCulprits: [FolderItem] = []
        for root in merged.rootNodes {
            pinpointCulprits(
                node: root,
                nowSec: nowSec,
                home: home,
                previousMap: previousMap,
                out: &rawCulprits
            )
        }

        // Replace raw AssetsV2 simulator asset dir culprit with rich simctl-labeled Simulator Runtimes item
        if !simRuntimes.isEmpty {
            let simAssetPath = "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime"
            let rawSimBytes = rawCulprits.filter { $0.path.hasPrefix(simAssetPath) }.reduce(Int64(0)) { $0 + $1.bytes }
            rawCulprits.removeAll { $0.path.hasPrefix(simAssetPath) }
            let reportedSum = simRuntimes.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let displayTotal = max(rawSimBytes, reportedSum)
            if displayTotal >= pinpointThreshold {
                let outdatedCount = simRuntimes.filter { ($0.lastUsedDays ?? 0) >= 30 }.count
                let summary = outdatedCount > 0
                    ? "\(simRuntimes.count) simulator runtimes · \(outdatedCount) unused 30d+"
                    : "\(simRuntimes.count) installed simulator runtimes"
                let children: [FolderChild] = simRuntimes
                    .sorted { $0.sizeBytes > $1.sizeBytes }
                    .prefix(8)
                    .map { rt in
                        let det = rt.lastUsedDays.map { $0 >= 1 ? "Unused \($0)d" : "Used today" } ?? "Ready"
                        return FolderChild(
                            id: "sim-\(rt.name)-\(rt.build)",
                            name: "\(rt.name) (\(rt.build))",
                            path: rt.path,
                            bytes: rt.sizeBytes,
                            isDirectory: false,
                            detail: det
                        )
                    }
                rawCulprits.append(FolderItem(
                    id: "simctl-runtimes",
                    name: "Runtimes",
                    path: "/Library/Developer/CoreSimulator",
                    bytes: displayTotal,
                    category: .developer,
                    isReclaimable: true,
                    hint: summary,
                    contextLabel: "CoreSimulator",
                    detailSummary: summary,
                    smartTag: .vmRuntime,
                    topChildren: children
                ))
            }
        }

        // Deduplicate by (path, name) and keep sorted list
        var bestByKey: [String: FolderItem] = [:]
        for item in rawCulprits {
            let key = "\(item.path)|\(item.name)"
            if let existing = bestByKey[key] {
                if item.bytes > existing.bytes { bestByKey[key] = item }
            } else {
                bestByKey[key] = item
            }
        }
        let allCulprits = Array(bestByKey.values).sorted { $0.bytes > $1.bytes }
        let topHogs = Array(allCulprits.prefix(15))

        var sizeMap: [String: Int64] = [:]
        for item in allCulprits.prefix(80) {
            sizeMap[item.path] = max(sizeMap[item.path] ?? 0, item.bytes)
            sizeMap["\(item.path)|\(item.name)"] = item.bytes
        }

        let categories: [CategorySlice] = StorageCategoryKind.allCases.map { kind in
            let subs = allCulprits
                .filter { $0.category == kind }
                .prefix(20)
            return CategorySlice(
                kind: kind,
                bytes: max(0, finalCatBytes[kind] ?? 0),
                fileCount: merged.categoryFiles[kind] ?? 0,
                subItems: Array(subs)
            )
        }.sorted { $0.bytes > $1.bytes }

        // Actionable Reclaimable Quick Wins
        var reclaimables: [ReclaimableItem] = []
        if merged.coreSimBytes >= 500_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "simulators",
                title: "iOS & macOS Simulators",
                detail: simRuntimes.isEmpty
                    ? "Unused simulator runtimes & device images under CoreSimulator."
                    : "\(simRuntimes.count) Simulator runtimes & device images. Prune unavailable or old versions.",
                path: "/Library/Developer/CoreSimulator",
                bytes: merged.coreSimBytes,
                safety: "Review first",
                cleanupCommand: "xcrun simctl runtime list && xcrun simctl delete unavailable"
            ))
        }
        if merged.pkgCachesBytes >= 200_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "pkg-caches",
                title: "Package & Tool Caches",
                detail: "Re-downloadable caches (~/.cache, ~/.npm, ~/.pnpm-store, ~/Library/pnpm, ~/.yarn, Homebrew).",
                path: "\(home)/.cache",
                bytes: merged.pkgCachesBytes,
                safety: "Safe cache",
                cleanupCommand: "npm cache clean --force && pnpm store prune && brew cleanup -s"
            ))
        }
        if merged.libCachesBytes >= 200_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "lib-caches",
                title: "macOS App Caches",
                detail: "Temporary browser, IDE, and app caches in ~/Library/Caches.",
                path: "\(home)/Library/Caches",
                bytes: merged.libCachesBytes,
                safety: "Safe cache",
                cleanupCommand: "du -sh ~/Library/Caches/* | sort -hr | head -n 20"
            ))
        }
        if merged.scatteredDevBytes >= 500_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "scattered-dev",
                title: "node_modules & .venv (\(merged.scatteredDevCount) folders)",
                detail: "Scattered rebuildable dependency folders across your project directories.",
                path: "\(home)/Documents",
                bytes: merged.scatteredDevBytes,
                safety: "Safe cache",
                cleanupCommand: "find ~/Documents -name node_modules -type d -prune -exec du -sh {} + | sort -hr | head -n 20"
            ))
        }
        if merged.derivedDataBytes >= 200_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "derived-data",
                title: "Xcode DerivedData",
                detail: "Compiled intermediate build products (safe to rebuild on next compile).",
                path: "\(home)/Library/Developer/Xcode/DerivedData",
                bytes: merged.derivedDataBytes,
                safety: "Safe cache",
                cleanupCommand: "rm -rf ~/Library/Developer/Xcode/DerivedData/*"
            ))
        }
        if merged.downloadsLargeZipBytes >= 200_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "dl-zips",
                title: "Large Zip Archives in Downloads",
                detail: "Zip files larger than 100 MB sitting in ~/Downloads.",
                path: "\(home)/Downloads",
                bytes: merged.downloadsLargeZipBytes,
                safety: "Review first",
                cleanupCommand: "find ~/Downloads -maxdepth 2 -name '*.zip' -size +100M -exec ls -lh {} +"
            ))
        }
        if merged.downloadsInstallerBytes >= 100_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "dl-installers",
                title: "App Installers (.dmg / .pkg)",
                detail: "Disk images and installer packages likely already installed.",
                path: "\(home)/Downloads",
                bytes: merged.downloadsInstallerBytes,
                safety: "Review first",
                cleanupCommand: "find ~/Downloads -maxdepth 2 \\( -name '*.dmg' -o -name '*.pkg' \\) -exec ls -lh {} +"
            ))
        }
        if merged.dockerBytes >= 500_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "docker",
                title: "Docker Images & Volumes",
                detail: "Container images, build cache, and local volumes.",
                path: "\(home)/Library/Containers/com.docker.docker",
                bytes: merged.dockerBytes,
                safety: "Review first",
                cleanupCommand: "docker system df && docker system prune"
            ))
        }
        if merged.trashBytes >= 50_000_000 {
            reclaimables.append(ReclaimableItem(
                id: "trash",
                title: "Trash",
                detail: "Deleted items still occupying SSD space.",
                path: "\(home)/.Trash",
                bytes: merged.trashBytes,
                safety: "Safe cache",
                cleanupCommand: nil
            ))
        }
        reclaimables.sort { $0.bytes > $1.bytes }
        let totalReclaimable = reclaimables.reduce(Int64(0)) { $0 + $1.bytes }

        return StorageSnapshot(
            scannedAt: Date(),
            volumeName: volumeName,
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            freeBytes: freeBytes,
            purgeableBytes: purgeableBytes,
            vmSwapBytes: apfs.vmSwapBytes,
            apfsSystemBytes: apfs.systemBytes,
            apfsPrebootBytes: apfs.prebootBytes,
            apfsRecoveryBytes: apfs.recoveryBytes,
            apfsDataBytes: apfs.dataBytes,
            categories: categories,
            topHogs: topHogs,
            reclaimables: reclaimables,
            totalReclaimableBytes: totalReclaimable,
            permissionWarnings: warnings,
            scanDurationSeconds: scanDuration,
            hogSizeMap: sizeMap,
            systemBreakdown: systemBreakdown,
            localSnapshotCount: localSnapshotCount,
            appleAssetsBytes: appleAssets,
            unattributedBytes: unattributedBytes,
            isPartialScan: isPartialScan
        )
    }

    private static func isStopDrill(_ node: DirNode) -> Bool {
        if node.name.hasSuffix(".app") || node.name.hasSuffix(".pvm") { return true }
        if stopDrillNames.contains(node.name) { return true }
        return false
    }

    private static func pinpointCulprits(
        node: DirNode,
        nowSec: Int64,
        home: String,
        previousMap: [String: Int64]?,
        out: inout [FolderItem]
    ) {
        let minThreshold = (node.category == .system) ? systemPinpointThreshold : pinpointThreshold
        guard node.totalBytes >= minThreshold else { return }

        if isStopDrill(node) {
            out.append(makeFolderItem(from: node, nowSec: nowSec, home: home, previousMap: previousMap))
            return
        }

        if genericContainers.contains(node.name) {
            if node.selfBytes >= minThreshold {
                out.append(makeDirectFilesItem(from: node, nowSec: nowSec, home: home, previousMap: previousMap))
            }
            for ch in node.children where ch.totalBytes >= minThreshold {
                pinpointCulprits(node: ch, nowSec: nowSec, home: home, previousMap: previousMap, out: &out)
            }
            return
        }

        // Single dominant child >= 65% of parent -> drill down (plus any large sibling >= 1.5 GB & >= 20%)
        if let top = node.children.first, Double(top.totalBytes) >= Double(node.totalBytes) * 0.65 {
            pinpointCulprits(node: top, nowSec: nowSec, home: home, previousMap: previousMap, out: &out)
            for sib in node.children.dropFirst() where sib.totalBytes >= 1_500_000_000 && Double(sib.totalBytes) >= Double(node.totalBytes) * 0.20 {
                pinpointCulprits(node: sib, nowSec: nowSec, home: home, previousMap: previousMap, out: &out)
            }
            return
        }

        // Multi-pillar parent: 2–4 children each >= 15% and >= 1.0 GB together holding >= 65%
        let pillars = node.children.prefix(4).filter {
            $0.totalBytes >= 1_000_000_000 && Double($0.totalBytes) >= Double(node.totalBytes) * 0.15
        }
        let pillarSum = pillars.reduce(Int64(0)) { $0 + $1.totalBytes }
        if pillars.count >= 2 && Double(pillarSum) >= Double(node.totalBytes) * 0.65 {
            for p in pillars {
                pinpointCulprits(node: p, nowSec: nowSec, home: home, previousMap: previousMap, out: &out)
            }
            return
        }

        out.append(makeFolderItem(from: node, nowSec: nowSec, home: home, previousMap: previousMap))
    }

    private static func makeDirectFilesItem(
        from node: DirNode,
        nowSec: Int64,
        home: String,
        previousMap: [String: Int64]?
    ) -> FolderItem {
        let context = node.name
        let ageDays = node.newestMtime > 0 ? max(0, Int((nowSec - node.newestMtime) / 86_400)) : nil

        let name: String
        let revealPath: String
        let bytes: Int64
        let summary: String
        let tag: SmartHogTag

        if let cluster = node.directCluster, Double(cluster.bytes) >= Double(node.selfBytes) * 0.45 {
            let extLabel = cluster.ext.isEmpty ? "files" : ".\(cluster.ext)"
            name = "\(cluster.prefix)*\(extLabel) (\(cluster.count))"
            revealPath = cluster.samplePath
            bytes = cluster.bytes
            var parts = ["\(cluster.count) \(extLabel) files"]
            if let a = ageDays, a >= 30 { parts.append("Untouched \(a)d") }
            summary = parts.joined(separator: " · ")
            tag = archiveExts.contains(cluster.ext) ? .archives : (heavyMediaExts.contains(cluster.ext) ? .offloadMedia : .appData)
        } else {
            let topExt = node.extBytes.max(by: { $0.value < $1.value })
            let extStr = topExt.map { ".\($0.key)" } ?? ""
            name = extStr.isEmpty ? "Loose files" : "Loose \(extStr) files"
            revealPath = node.topDirectFiles.first?.path ?? node.path
            bytes = node.selfBytes
            var parts = ["\(node.directFileCount) files"]
            if let te = topExt, node.selfBytes > 0 {
                let pct = min(100, Int((Double(te.value) / Double(node.selfBytes) * 100.0).rounded()))
                if pct >= 25 { parts.append("\(pct)% .\(te.key)") }
            }
            if let a = ageDays, a >= 30 { parts.append("Untouched \(a)d") }
            summary = parts.joined(separator: " · ")
            tag = classifySmartTag(path: node.path, extBytes: node.extBytes, totalBytes: node.selfBytes, ageDays: ageDays)
        }

        let key = "\(revealPath)|\(name)"
        let prevBytes = previousMap?[key]
        let delta: Int64? = prevBytes.flatMap {
            let d = bytes - $0
            return abs(d) >= 100_000_000 ? d : nil
        }

        let topChildren: [FolderChild] = node.topDirectFiles.prefix(5).map {
            FolderChild(name: $0.name, path: $0.path, bytes: $0.bytes, isDirectory: false, detail: nil)
        }

        return FolderItem(
            id: key,
            name: name,
            path: revealPath,
            bytes: bytes,
            category: node.category,
            isReclaimable: tag == .safeCache || tag == .archives || tag == .offloadMedia,
            hint: summary,
            contextLabel: context,
            detailSummary: summary,
            smartTag: tag,
            ageDays: ageDays,
            deltaBytes: delta,
            topChildren: topChildren.isEmpty ? nil : topChildren
        )
    }

    private static func makeFolderItem(
        from node: DirNode,
        nowSec: Int64,
        home: String,
        previousMap: [String: Int64]?
    ) -> FolderItem {
        let (context, displayName) = computeBreadcrumb(path: node.path, fallbackName: node.name, home: home)
        let ageDays = node.newestMtime > 0 ? max(0, Int((nowSec - node.newestMtime) / 86_400)) : nil
        let tag = classifySmartTag(path: node.path, extBytes: node.extBytes, totalBytes: node.totalBytes, ageDays: ageDays)

        var parts: [String] = []
        if node.subdirCount >= 2 && node.children.count >= 2 {
            parts.append("\(node.subdirCount) folders")
        } else {
            parts.append("\(node.fileCount.formatted()) files")
        }
        if let topExt = node.extBytes.max(by: { $0.value < $1.value }), node.totalBytes > 0 {
            let pct = min(100, Int((Double(topExt.value) / Double(node.totalBytes) * 100.0).rounded()))
            if pct >= 25 && !topExt.key.isEmpty {
                parts.append("\(pct)% .\(topExt.key)")
            }
        }
        if let a = ageDays, a >= 30 {
            parts.append("Untouched \(a)d")
        }
        let summary = parts.joined(separator: " · ")

        let prevBytes = previousMap?["\(node.path)|\(displayName)"] ?? previousMap?[node.path]
        let delta: Int64? = prevBytes.flatMap {
            let d = node.totalBytes - $0
            return abs(d) >= 100_000_000 ? d : nil
        }

        var combined: [FolderChild] = node.children.prefix(5).map { ch in
            let subDetail: String? = ch.extBytes.max(by: { $0.value < $1.value }).flatMap { te in
                let pct = ch.totalBytes > 0 ? Int((Double(te.value) / Double(ch.totalBytes) * 100.0).rounded()) : 0
                return pct >= 35 && !te.key.isEmpty ? "\(pct)% .\(te.key)" : nil
            }
            return FolderChild(name: ch.name, path: ch.path, bytes: ch.totalBytes, isDirectory: true, detail: subDetail)
        }
        for df in node.topDirectFiles.prefix(5) {
            combined.append(FolderChild(name: df.name, path: df.path, bytes: df.bytes, isDirectory: false, detail: nil))
        }
        combined.sort { $0.bytes > $1.bytes }
        let topChildren = Array(combined.prefix(5))

        let isReclaimable = (tag == .safeCache || tag == .devBloat || tag == .vmRuntime || tag == .archives || tag == .offloadMedia)

        var resolvedCategory = node.category
        if node.totalBytes > 0 && node.category != .apps && node.category != .caches {
            let medBytes = node.extBytes.filter { mediaSummaryExts.contains($0.key) }.values.reduce(0, +)
            if Double(medBytes) / Double(node.totalBytes) >= 0.55 {
                resolvedCategory = .media
            }
        }

        return FolderItem(
            id: node.path,
            name: displayName,
            path: node.path,
            bytes: node.totalBytes,
            category: resolvedCategory,
            isReclaimable: isReclaimable,
            hint: summary,
            contextLabel: context,
            detailSummary: summary,
            smartTag: tag,
            ageDays: ageDays,
            deltaBytes: delta,
            topChildren: topChildren.isEmpty ? nil : topChildren
        )
    }

    private static func computeBreadcrumb(path: String, fallbackName: String, home: String) -> (String?, String) {
        if path.hasSuffix(".app") {
            return ("Apps", fallbackName.replacingOccurrences(of: ".app", with: ""))
        }
        if path == "/Library/Developer/CoreSimulator" {
            return ("System Developer", "CoreSimulator")
        }
        if path == "\(home)/Library/Developer/CoreSimulator" {
            return ("User Developer", "CoreSimulator")
        }
        let rel = path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
        let rawSegs = rel.split(separator: "/").map(String.init)
        let meaningful = rawSegs.filter { !skipBreadcrumbSegments.contains($0) && !$0.isEmpty }

        if meaningful.count >= 3 {
            let tail = meaningful.suffix(2).joined(separator: "/")
            let ctx = meaningful[meaningful.count - 3]
            return (ctx, tail)
        } else if meaningful.count == 2 {
            return (meaningful[0], meaningful[1])
        } else if meaningful.count == 1 {
            return (nil, meaningful[0])
        }
        return (nil, fallbackName)
    }

    private static func classifySmartTag(
        path: String,
        extBytes: [String: Int64],
        totalBytes: Int64,
        ageDays: Int?
    ) -> SmartHogTag {
        for tok in vmRuntimeTokens {
            if path.contains(tok) { return .vmRuntime }
        }
        for tok in safeCacheTokens {
            if path.contains(tok) { return .safeCache }
        }
        if path.contains("/node_modules") || path.contains("/.venv") || path.contains("/worktrees/")
            || path.contains("/.gradle") || path.contains("/.cargo") || path.contains("/target") {
            return .devBloat
        }
        if totalBytes > 0 {
            let archBytes = extBytes.filter { archiveExts.contains($0.key) }.values.reduce(0, +)
            if Double(archBytes) / Double(totalBytes) >= 0.55 { return .archives }
            let medBytes = extBytes.filter { mediaSummaryExts.contains($0.key) }.values.reduce(0, +)
            if Double(medBytes) / Double(totalBytes) >= 0.55 { return .offloadMedia }
        }
        if let a = ageDays, a >= 30 {
            return .cold
        }
        return .appData
    }

    // MARK: - Single-Pass Recursive Tree Walker

    @inline(__always)
    private static func fastLowerExtension(_ name: String) -> String {
        let utf8 = name.utf8
        guard let dot = utf8.lastIndex(of: UInt8(ascii: ".")) else { return "" }
        let next = utf8.index(after: dot)
        guard next < utf8.endIndex, dot != utf8.startIndex else { return "" }
        return String(decoding: utf8[next...], as: UTF8.self).lowercased()
    }

    private static func listChildren(_ path: String) -> [String]? {
        if PermissionChecker.isPrivacyProtected(path) && !PermissionChecker.hasFullDiskAccess() { return nil }
        guard let dir = opendir(path) else { return nil }
        defer { closedir(dir) }
        var out: [String] = []
        while let entry = readdir(dir) {
            if entry.pointee.d_type == UInt8(DT_LNK) { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." { continue }
            out.append(name)
        }
        return out
    }

    private static func walkDirectFilesOnly(
        _ path: String,
        name: String,
        category: StorageCategoryKind,
        ctx: ScanContext,
        res: inout BucketResult
    ) -> DirNode? {
        guard let dir = opendir(path) else { return nil }
        defer { closedir(dir) }
        let node = DirNode(path: path, name: name, category: category)
        var prefixGroups: [String: PrefixCluster] = [:]

        while let entry = readdir(dir) {
            let dt = entry.pointee.d_type
            if dt == UInt8(DT_LNK) || dt == UInt8(DT_DIR) { continue }
            let ename = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }
            if ename == "." || ename == ".." { continue }
            let full = "\(path)/\(ename)"
            var st = stat()
            if lstat(full, &st) != 0 { continue }
            if st.st_dev != ctx.rootDev || (st.st_mode & S_IFMT) != S_IFREG { continue }
            if (st.st_flags & UInt32(SF_DATALESS)) != 0 { continue }
            if !ctx.shouldCount(ino: st.st_ino, nlink: st.st_nlink) { continue }

            let alloc = Int64(st.st_blocks) * 512
            let ext = fastLowerExtension(ename)
            let fileCat: StorageCategoryKind = heavyMediaExts.contains(ext) ? .media : category
            res.add(bytes: alloc, category: fileCat)
            node.selfBytes += alloc
            node.totalBytes += alloc
            node.fileCount += 1
            node.directFileCount += 1
            node.newestMtime = max(node.newestMtime, Int64(st.st_mtimespec.tv_sec))
            if !ext.isEmpty { node.extBytes[ext, default: 0] += alloc }
            if alloc >= 50_000_000 {
                node.topDirectFiles.append(DirectFileEntry(name: ename, path: full, bytes: alloc))
            }
            if alloc >= 10_000_000, let pfx = sharedPrefixKey(filename: ename, ext: ext) {
                let gk = "\(pfx)|\(ext)"
                if var c = prefixGroups[gk] {
                    c.count += 1
                    c.bytes += alloc
                    prefixGroups[gk] = c
                } else {
                    prefixGroups[gk] = PrefixCluster(prefix: pfx, ext: ext, count: 1, bytes: alloc, samplePath: full)
                }
            }
        }
        node.topDirectFiles.sort { $0.bytes > $1.bytes }
        if node.topDirectFiles.count > 10 { node.topDirectFiles = Array(node.topDirectFiles.prefix(10)) }
        node.directCluster = prefixGroups.values
            .filter { $0.count >= 3 && $0.bytes >= 400_000_000 }
            .max(by: { $0.bytes < $1.bytes })
        return node.totalBytes >= retainThreshold ? node : nil
    }

    private static func walkTree(
        _ root: String,
        baseCategory: StorageCategoryKind,
        smartClassify: Bool,
        isDownloads: Bool = false,
        ctx: ScanContext,
        res: inout BucketResult
    ) -> DirNode? {
        if PermissionChecker.isPrivacyProtected(root) && !PermissionChecker.hasFullDiskAccess() { return nil }
        var rootSt = stat()
        if lstat(root, &rootSt) != 0 { return nil }
        if rootSt.st_dev != ctx.rootDev || (rootSt.st_mode & S_IFMT) != S_IFDIR {
            return nil
        }
        let fd = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let name = (root as NSString).lastPathComponent
        return walkDirFD(
            fd: fd,
            path: root,
            name: name,
            curCat: baseCategory,
            smartClassify: smartClassify,
            inMediaTree: false,
            isDownloads: isDownloads,
            depth: 0,
            ctx: ctx,
            res: &res
        )
    }

    private static func walkDirFD(
        fd: Int32,
        path: String,
        name: String,
        curCat: StorageCategoryKind,
        smartClassify: Bool,
        inMediaTree: Bool,
        isDownloads: Bool,
        depth: Int,
        ctx: ScanContext,
        res: inout BucketResult
    ) -> DirNode? {
        // fdopendir takes ownership of fd on success
        guard let dir = fdopendir(fd) else {
            close(fd)
            return nil
        }
        let dirFD = dirfd(dir)

        let node = DirNode(path: path, name: name, category: curCat)
        let detectClusters = genericContainers.contains(name) || isDownloads
        let isToolOrRepo = path.contains("/node_modules") || path.contains("/.venv") || path.contains("/venv") || path.contains("/.git")
        var prefixGroups: [String: PrefixCluster] = [:]
        var childDirs: [(String, StorageCategoryKind, Bool)] = []

        while let entry = readdir(dir) {
            let dt = entry.pointee.d_type
            if dt == UInt8(DT_LNK) { continue }
            let isDot = withUnsafePointer(to: &entry.pointee.d_name) { ptr -> Bool in
                ptr.withMemoryRebound(to: CChar.self, capacity: 4) { c in
                    if c[0] == 46 { // '.'
                        if c[1] == 0 { return true }
                        if c[1] == 46 && c[2] == 0 { return true }
                    }
                    return false
                }
            }
            if isDot { continue }

            var st = stat()
            let statOK = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { c in
                    fstatat(dirFD, c, &st, AT_SYMLINK_NOFOLLOW) == 0
                }
            }
            if !statOK || st.st_dev != ctx.rootDev { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFLNK { continue }

            let ename = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }

            if mode == S_IFDIR {
                node.subdirCount += 1
                var nextCat = curCat
                var nextMedia = inMediaTree
                if smartClassify {
                    if mediaDirTokens.contains(ename) {
                        nextCat = .media
                        nextMedia = true
                    } else if devDirNames.contains(ename) && !inMediaTree {
                        nextCat = .developer
                    } else if ename == "worktrees" && path.hasSuffix("/.claude") {
                        nextCat = .developer
                    }
                }
                childDirs.append((ename, nextCat, nextMedia))
            } else if mode == S_IFREG {
                if (st.st_flags & UInt32(SF_DATALESS)) != 0 { continue }
                if !ctx.shouldCount(ino: st.st_ino, nlink: st.st_nlink) { continue }
                let alloc = Int64(st.st_blocks) * 512
                let ext = fastLowerExtension(ename)
                let fileCat: StorageCategoryKind
                if inMediaTree {
                    fileCat = .media
                } else if smartClassify && !isToolOrRepo && heavyMediaExts.contains(ext) {
                    fileCat = .media
                } else {
                    fileCat = curCat
                }
                res.add(bytes: alloc, category: fileCat)

                node.selfBytes += alloc
                node.totalBytes += alloc
                node.fileCount += 1
                node.directFileCount += 1
                node.newestMtime = max(node.newestMtime, Int64(st.st_mtimespec.tv_sec))
                if !ext.isEmpty {
                    node.extBytes[ext, default: 0] += alloc
                }
                if isDownloads {
                    if ext == "dmg" || ext == "pkg" {
                        res.downloadsInstallerBytes += alloc
                    } else if ext == "zip" && alloc >= 100_000_000 {
                        res.downloadsLargeZipBytes += alloc
                    }
                }
                if alloc >= 50_000_000 {
                    let full = path == "/" ? "/\(ename)" : "\(path)/\(ename)"
                    node.topDirectFiles.append(DirectFileEntry(name: ename, path: full, bytes: alloc))
                }
                if detectClusters && alloc >= 10_000_000 {
                    if let pfx = sharedPrefixKey(filename: ename, ext: ext) {
                        let gk = "\(pfx)|\(ext)"
                        if var c = prefixGroups[gk] {
                            c.count += 1
                            c.bytes += alloc
                            prefixGroups[gk] = c
                        } else {
                            let full = path == "/" ? "/\(ename)" : "\(path)/\(ename)"
                            prefixGroups[gk] = PrefixCluster(prefix: pfx, ext: ext, count: 1, bytes: alloc, samplePath: full)
                        }
                    }
                }
            }
        }

        // Close current directory FD before recursing so at most 1 FD per worker stays open
        closedir(dir)

        for (ename, nextCat, nextMedia) in childDirs {
            let full = path == "/" ? "/\(ename)" : "\(path)/\(ename)"
            let childFD = open(full, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard childFD >= 0 else { continue }
            if let child = walkDirFD(
                fd: childFD,
                path: full,
                name: ename,
                curCat: nextCat,
                smartClassify: smartClassify,
                inMediaTree: nextMedia,
                isDownloads: false,
                depth: depth + 1,
                ctx: ctx,
                res: &res
            ) {
                node.totalBytes += child.totalBytes
                node.fileCount += child.fileCount
                node.newestMtime = max(node.newestMtime, child.newestMtime)
                node.mergeExt(child.extBytes)
                if smartClassify && scatteredDevNames.contains(ename) && !path.contains("/node_modules") && !path.contains("/.venv") && !path.contains("/venv") {
                    res.scatteredDevBytes += child.totalBytes
                    res.scatteredDevCount += 1
                }
                if child.totalBytes >= retainThreshold {
                    node.children.append(child)
                }
            }
        }

        if node.totalBytes < retainThreshold && depth > 0 {
            return node
        }

        node.children.sort { $0.totalBytes > $1.totalBytes }
        if node.topDirectFiles.count > 10 {
            node.topDirectFiles.sort { $0.bytes > $1.bytes }
            node.topDirectFiles = Array(node.topDirectFiles.prefix(10))
        } else {
            node.topDirectFiles.sort { $0.bytes > $1.bytes }
        }
        if detectClusters {
            node.directCluster = prefixGroups.values
                .filter { $0.count >= 3 && $0.bytes >= 400_000_000 }
                .max(by: { $0.bytes < $1.bytes })
        }
        return node
    }

    private static func sharedPrefixKey(filename: String, ext: String) -> String? {
        let base = ext.isEmpty ? filename : String(filename.dropLast(ext.count + 1))
        var prefix = ""
        for ch in base {
            if ch.isNumber && prefix.count >= 6 { break }
            prefix.append(ch)
            if prefix.count >= 24 { break }
        }
        let cleaned = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
        return cleaned.count >= 5 ? cleaned : nil
    }

    // MARK: - System Metadata Helpers

    private static func readConfstr(_ key: Int32) -> String? {
        let len = confstr(key, nil, 0)
        guard len > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: len)
        guard confstr(key, &buf, len) > 0 else { return nil }
        let s = buf.withUnsafeBufferPointer { ptr in
            String(cString: ptr.baseAddress!)
        }
        return s.hasSuffix("/") && s.count > 1 ? String(s.dropLast()) : s
    }

    private static func readLocalSnapshotCount() -> Int {
        guard let data = runDataCommand("/usr/bin/tmutil", ["listlocalsnapshots", "/"]),
              let text = String(data: data, encoding: .utf8) else {
            return 0
        }
        return text.split(separator: "\n").filter { $0.contains("com.apple.") }.count
    }

    private static func readSimulatorRuntimes() -> [SimulatorRuntimeInfo] {
        guard let data = runDataCommand("/usr/bin/xcrun", ["simctl", "runtime", "list", "-j"]),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            return []
        }
        let iso = ISO8601DateFormatter()
        let now = Date()
        var out: [SimulatorRuntimeInfo] = []
        for (_, v) in dict {
            let rid = (v["runtimeIdentifier"] as? String) ?? ""
            let version = (v["version"] as? String) ?? ""
            let build = (v["build"] as? String) ?? ""
            let sz = (v["sizeBytes"] as? NSNumber)?.int64Value ?? 0
            let deletable = (v["deletable"] as? Bool) ?? true
            let path = (v["parentImagePath"] as? String) ?? (v["path"] as? String) ?? "/Library/Developer/CoreSimulator"
            let platform: String
            if rid.contains("iOS") { platform = "iOS" }
            else if rid.contains("watchOS") { platform = "watchOS" }
            else if rid.contains("tvOS") { platform = "tvOS" }
            else if rid.contains("xrOS") || rid.contains("visionOS") { platform = "visionOS" }
            else { platform = "Simulator" }
            var lastDays: Int? = nil
            if let lu = v["lastUsedAt"] as? String, let d = iso.date(from: lu) {
                lastDays = max(0, Int(now.timeIntervalSince(d) / 86_400))
            }
            out.append(SimulatorRuntimeInfo(
                name: "\(platform) \(version)",
                version: version,
                build: build,
                sizeBytes: sz,
                deletable: deletable,
                lastUsedDays: lastDays,
                path: path
            ))
        }
        return out
    }

    private static func readAPFSStats() -> APFSStats {
        var stats = APFSStats()
        guard let rootInfo = runPlistCommand("/usr/sbin/diskutil", ["info", "-plist", "/"]) as? [String: Any],
              let parentRef = (rootInfo["APFSContainerReference"] as? String) ?? (rootInfo["ParentWholeDisk"] as? String) else {
            return stats
        }
        guard let apfsDict = runPlistCommand("/usr/sbin/diskutil", ["apfs", "list", "-plist", parentRef]) as? [String: Any],
              let containers = apfsDict["Containers"] as? [[String: Any]],
              let container = containers.first else {
            return stats
        }
        stats.ceilingBytes = (container["CapacityCeiling"] as? NSNumber)?.int64Value ?? 0
        stats.freeBytes = (container["CapacityFree"] as? NSNumber)?.int64Value ?? 0
        if let volumes = container["Volumes"] as? [[String: Any]] {
            for vol in volumes {
                let consumed = (vol["CapacityInUse"] as? NSNumber)?.int64Value ?? 0
                let roles = vol["Roles"] as? [String] ?? []
                if roles.contains("System") { stats.systemBytes += consumed }
                else if roles.contains("Preboot") { stats.prebootBytes += consumed }
                else if roles.contains("Recovery") { stats.recoveryBytes += consumed }
                else if roles.contains("Data") { stats.dataBytes += consumed }
                else if roles.contains("VM") { stats.vmSwapBytes += consumed }
            }
        }
        return stats
    }

    private static func runDataCommand(_ launchPath: String, _ args: [String], timeout: TimeInterval = 10.0) -> Data? {
        guard FileManager.default.isExecutableFile(atPath: launchPath) else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return nil
        }
        let sem = DispatchSemaphore(value: 0)
        var outData = Data()
        DispatchQueue.global(qos: .utility).async {
            outData = pipe.fileHandleForReading.readDataToEndOfFile()
            sem.signal()
        }
        if sem.wait(timeout: .now() + timeout) == .timedOut {
            proc.terminate()
            return nil
        }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0, !outData.isEmpty else { return nil }
        return outData
    }

    private static func runPlistCommand(_ launchPath: String, _ args: [String]) -> Any? {
        guard let data = runDataCommand(launchPath, args) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }
}
