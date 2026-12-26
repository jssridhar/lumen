import Foundation
import Darwin
import SwiftUI

struct AppResourceSample: Identifiable, Sendable {
    var id: String { name }
    let name: String
    var cpuPercent: Double
    var memoryBytes: Int64
    var processCount: Int
    var aiProvider: AIProvider?
    var bundlePath: String? = nil
}

enum MemoryPressure: Int, Sendable {
    case normal = 1, warning = 2, critical = 4

    var label: String {
        switch self {
        case .normal:   return "Normal"
        case .warning:  return "Warning"
        case .critical: return "Critical"
        }
    }

    var tone: AdaptiveTone {
        switch self {
        case .normal:   return .positive
        case .warning:  return .warning
        case .critical: return .critical
        }
    }
}

/// Samples CPU, memory, swap and per-app usage. CPU and memory come from Mach host statistics every 3 s;
/// per-app numbers come from `ps` every 10 s, and only while a view that shows them is on screen.
@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    static let historyLength = 60

    @Published private(set) var cpuPercent: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryUsedBytes: Int64 = 0
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var appMemoryBytes: Int64 = 0
    @Published private(set) var wiredBytes: Int64 = 0
    @Published private(set) var compressedBytes: Int64 = 0
    @Published private(set) var cachedFilesBytes: Int64 = 0
    @Published private(set) var swapUsedBytes: Int64 = 0
    @Published private(set) var swapTotalBytes: Int64 = 0
    @Published private(set) var pressure: MemoryPressure = .normal
    @Published private(set) var loadAverage: (Double, Double, Double) = (0, 0, 0)
    @Published private(set) var uptime: TimeInterval = 0
    @Published private(set) var netDownBytesPerSec: Double = 0
    @Published private(set) var netUpBytesPerSec: Double = 0
    @Published private(set) var netDownHistory: [Double] = []
    @Published private(set) var netUpHistory: [Double] = []
    @Published private(set) var netReceivedSinceBoot: UInt64 = 0
    @Published private(set) var netSentSinceBoot: UInt64 = 0
    @Published private(set) var netInterface: String?
    @Published private(set) var netAddress: String?
    @Published private(set) var topApps: [AppResourceSample] = []
    @Published private(set) var aiApps: [AppResourceSample] = []

    let memoryTotalBytes = Int64(ProcessInfo.processInfo.physicalMemory)
    let coreCount = ProcessInfo.processInfo.activeProcessorCount

    var memoryUsedFraction: Double { memoryTotalBytes > 0 ? Double(memoryUsedBytes) / Double(memoryTotalBytes) : 0 }

    private var timer: Timer?
    private var procTimer: Timer?
    private var prevTicks: (busy: UInt64, total: UInt64)?
    private var prevNet: (time: TimeInterval, counters: [String: (rx: UInt64, tx: UInt64)])?
    private var metricsViewers = 0
    private var processViewers = 0
    private var isSamplingProcesses = false
    private var isPreview = false
    private var lastIPCheck: TimeInterval = -.infinity

    private init() {}

    /// Screenshot renderer only: fixed readings instead of live sampling.
    func injectPreview(cpu: [Double], memory: [Double], used: Int64, app: Int64, wired: Int64, compressed: Int64, cached: Int64,
                       swap: Int64, swapTotal: Int64, down: [Double], up: [Double], apps: [AppResourceSample]) {
        isPreview = true
        cpuHistory = cpu; cpuPercent = cpu.last ?? 0
        memoryHistory = memory; memoryUsedBytes = used
        appMemoryBytes = app; wiredBytes = wired; compressedBytes = compressed; cachedFilesBytes = cached
        swapUsedBytes = swap; swapTotalBytes = swapTotal
        netDownHistory = down; netUpHistory = up
        netDownBytesPerSec = down.last ?? 0; netUpBytesPerSec = up.last ?? 0
        netReceivedSinceBoot = 48_200_000_000; netSentSinceBoot = 6_900_000_000
        netInterface = "en0"; netAddress = "192.168.1.20"
        loadAverage = (3.42, 3.10, 2.87); uptime = 4 * 86_400 + 6 * 3600
        pressure = .normal
        topApps = apps; aiApps = apps.filter { $0.aiProvider != nil }
    }

    func start() {
        guard timer == nil, !isPreview else { return }
        sample()
        scheduleMetricsTimer()
    }

    /// Call from onAppear/onDisappear of dashboard/popover views so background polling drops 4x.
    func setMetricsViewerVisible(_ visible: Bool) {
        guard !isPreview else { return }
        let wasActive = metricsViewers > 0
        metricsViewers = max(0, metricsViewers + (visible ? 1 : -1))
        let isActive = metricsViewers > 0
        if wasActive != isActive, timer != nil {
            if isActive { sample() }
            scheduleMetricsTimer()
        }
    }

    private func scheduleMetricsTimer() {
        timer?.invalidate()
        let interval: TimeInterval = metricsViewers > 0 ? 3 : 12
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        t.tolerance = metricsViewers > 0 ? 0.5 : 2.0
        timer = t
    }

    /// Call from onAppear/onDisappear of views that show per-app numbers.
    func setProcessViewerVisible(_ visible: Bool) {
        guard !isPreview else { return }
        processViewers = max(0, processViewers + (visible ? 1 : -1))
        if processViewers > 0 && procTimer == nil {
            sampleProcesses()
            procTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.sampleProcesses() }
            }
            procTimer?.tolerance = 1.0
        } else if processViewers == 0 {
            procTimer?.invalidate()
            procTimer = nil
        }
    }

    private func appendHistory(_ target: inout [Double], _ value: Double) {
        target.append(value)
        if target.count > Self.historyLength {
            target.removeFirst(target.count - Self.historyLength)
        }
    }

    // MARK: CPU / memory

    private func sample() {
        if let ticks = Self.readCPUTicks() {
            if let prev = prevTicks, ticks.total > prev.total {
                let busy = Double(ticks.busy &- prev.busy)
                let total = Double(ticks.total &- prev.total)
                cpuPercent = min(100, max(0, busy / total * 100))
                appendHistory(&cpuHistory, cpuPercent)
            }
            prevTicks = ticks
        }
        if let vm = Self.readVM() {
            appMemoryBytes = vm.app
            wiredBytes = vm.wired
            compressedBytes = vm.compressed
            cachedFilesBytes = vm.cached
            memoryUsedBytes = vm.app + vm.wired + vm.compressed
            appendHistory(&memoryHistory, memoryUsedFraction * 100)
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            swapUsedBytes = Int64(swap.xsu_used)
            swapTotalBytes = Int64(swap.xsu_total)
        }
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            pressure = MemoryPressure(rawValue: Int(level)) ?? .normal
        }
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { loadAverage = (loads[0], loads[1], loads[2]) }
        uptime = ProcessInfo.processInfo.systemUptime
        sampleNetwork()
    }

    // MARK: Network

    private func sampleNetwork() {
        let now = ProcessInfo.processInfo.systemUptime
        let counters = Self.readInterfaceCounters()
        guard !counters.isEmpty else { return }
        netReceivedSinceBoot = counters.values.reduce(0) { $0 + $1.rx }
        netSentSinceBoot = counters.values.reduce(0) { $0 + $1.tx }
        if let prev = prevNet, now > prev.time {
            let dt = now - prev.time
            var down: UInt64 = 0, up: UInt64 = 0
            var busiest: (String, UInt64)?
            for (name, c) in counters {
                guard let p = prev.counters[name], c.rx >= p.rx, c.tx >= p.tx else { continue }
                down += c.rx - p.rx
                up += c.tx - p.tx
                let moved = (c.rx - p.rx) + (c.tx - p.tx)
                if busiest == nil || moved > busiest!.1 { busiest = (name, moved) }
            }
            netDownBytesPerSec = Double(down) / dt
            netUpBytesPerSec = Double(up) / dt
            appendHistory(&netDownHistory, netDownBytesPerSec)
            appendHistory(&netUpHistory, netUpBytesPerSec)
            if let name = busiest?.0, (busiest?.1 ?? 0) > 0 || netInterface == nil {
                let interfaceChanged = netInterface != name
                netInterface = name
                if interfaceChanged || now - lastIPCheck >= 60 {
                    netAddress = Self.ipv4Address(for: name)
                    lastIPCheck = now
                }
            }
        }
        prevNet = (now, counters)
    }

    /// 64-bit byte counters for physical interfaces (en*). Tunnels (utun, VPN) are skipped so traffic isn't counted twice.
    private nonisolated static func readInterfaceCounters() -> [String: (rx: UInt64, tx: UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        var out: [String: (rx: UInt64, tx: UInt64)] = [:]
        buf.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.load(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0 else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= len {
                    let h2 = raw.load(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuf = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                    if if_indextoname(UInt32(h2.ifm_index), &nameBuf) != nil {
                        let name = String(cString: nameBuf)
                        if name.hasPrefix("en") {
                            out[name] = (h2.ifm_data.ifi_ibytes, h2.ifm_data.ifi_obytes)
                        }
                    }
                }
                offset += msgLen
            }
        }
        return out
    }

    private nonisolated static func ipv4Address(for interface: String) -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if String(cString: ifa.ifa_name) == interface, let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            ptr = ifa.ifa_next
        }
        return nil
    }

    private nonisolated static func readCPUTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    private nonisolated static let vmPageSize: Int64 = {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        return Int64(pageSize)
    }()

    /// Matches Activity Monitor: Memory Used = App Memory + Wired + Compressed.
    private nonisolated static func readVM() -> (app: Int64, wired: Int64, compressed: Int64, cached: Int64)? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let page = vmPageSize
        let app = (Int64(stats.internal_page_count) - Int64(stats.purgeable_count)) * page
        let cached = (Int64(stats.external_page_count) + Int64(stats.purgeable_count)) * page
        return (max(0, app), Int64(stats.wire_count) * page, Int64(stats.compressor_page_count) * page, cached)
    }

    // MARK: Per-app usage

    private func sampleProcesses() {
        guard !isSamplingProcesses else { return }
        isSamplingProcesses = true
        Task.detached(priority: .utility) {
            let apps = Self.readApps()
            await MainActor.run {
                let monitor = SystemMonitor.shared
                monitor.topApps = apps
                monitor.aiApps = apps.filter { $0.aiProvider != nil }
                monitor.isSamplingProcesses = false
            }
        }
    }

    /// Runs `ps` and groups helper processes under their parent .app bundle.
    private nonisolated static func readApps() -> [AppResourceSample] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-Axo", "pcpu=,rss=,comm="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }

        var groups: [String: AppResourceSample] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let cpu = Double(parts[0]), let rssKB = Int64(parts[1]) else { continue }
            let path = String(parts[2])
            let name = appName(for: path)
            var g = groups[name] ?? AppResourceSample(name: name, cpuPercent: 0, memoryBytes: 0, processCount: 0,
                                                      aiProvider: aiProvider(for: path), bundlePath: bundlePath(for: path))
            g.cpuPercent += cpu
            g.memoryBytes += rssKB * 1024
            g.processCount += 1
            if g.aiProvider == nil { g.aiProvider = aiProvider(for: path) }
            if g.bundlePath == nil { g.bundlePath = bundlePath(for: path) }
            groups[name] = g
        }
        return groups.values.sorted { $0.memoryBytes > $1.memoryBytes }
    }

    /// Outermost .app bundle in the path, so helpers share their parent app's icon.
    private nonisolated static func bundlePath(for path: String) -> String? {
        guard let r = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app", options: .backwards) : nil) else { return nil }
        return String(path[..<r.upperBound]).replacingOccurrences(of: ".app/", with: ".app")
    }

    private nonisolated static func appName(for path: String) -> String {
        if let range = path.range(of: ".app/") ?? path.range(of: ".app", options: .backwards).flatMap({ $0.upperBound == path.endIndex ? $0 : nil }) {
            let bundlePath = path[..<range.lowerBound]
            return String(bundlePath.split(separator: "/").last ?? "App")
        }
        let last = (path as NSString).lastPathComponent
        // Claude Code installs versioned binaries like ~/.local/share/claude/versions/2.1.34
        if path.contains("/claude/versions/") || last == "claude" { return "Claude Code (CLI)" }
        if last == "codex" { return "Codex (CLI)" }
        return last.isEmpty ? path : last
    }

    private nonisolated static func aiProvider(for path: String) -> AIProvider? {
        let p = path.lowercased()
        let last = (p as NSString).lastPathComponent
        if p.contains("/claude.app/") || p.contains("/claude-3p") || p.contains("/claude/versions/") || last == "claude" {
            return .claude
        }
        if p.contains("/codex.app/") || p.contains("/chatgpt.app/") || last == "codex" || p.contains("/codex/") {
            return .codex
        }
        if p.contains("/antigravity") {
            return .antigravity
        }
        if p.contains("/kiro.app/") || p.contains("/kiro/") || last == "kiro" || last == "kiro-cli" {
            return .kiro
        }
        if p.contains("/opencode") || last == "opencode" {
            return .opencode
        }
        if p.contains("/devin.app/") || p.contains("/windsurf.app/") || p.contains("/devin/") || last == "devin" {
            return .devin
        }
        if p.contains("/grok/") || last == "grok" {
            return .grok
        }
        if p.contains("/copilot/") || last == "copilot" {
            return .copilot
        }
        if p.contains("/gemini-cli") || last == "gemini" {
            return .gemini
        }
        if p.contains("/qwen-code") || last == "qwen" {
            return .qwen
        }
        if p.contains("/commandcode") || p.contains("/command-code") || last == "commandcode" {
            return .commandCode
        }
        return nil
    }
}
