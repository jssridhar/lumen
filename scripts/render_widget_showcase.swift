import SwiftUI
import AppKit
import WidgetKit
import AppIntents
import Foundation

// Mirror WidgetFocusMode, RefreshStorageIntent & DiskPulseEntry so the real DiskPulseWidgetViews.swift renders cleanly outside WidgetKit.
struct DiskPulseEntry: TimelineEntry {
    let date: Date
    let snapshot: StorageSnapshot
    let history: [HistoryPoint]
    let delta: DeltaInfo?
    let focusMode: WidgetFocusMode
    let isPlaceholder: Bool
}

enum WidgetFocusMode: String, AppEnum {
    case smartAuto
    case categories
    case topHogs
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Focus Mode")
    static var caseDisplayRepresentations: [WidgetFocusMode: DisplayRepresentation] = [
        .smartAuto: "Smart Auto",
        .categories: "Categories",
        .topHogs: "Top Space Hogs",
    ]
}

struct DiskPulseConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "DiskPulse Configuration"
    @Parameter(title: "Focus Mode", default: .smartAuto)
    var focusMode: WidgetFocusMode
}

struct RefreshStorageIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh DiskPulse"
    func perform() async throws -> some IntentResult { .result() }
}

private struct WidgetShell<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let width: CGFloat
    let height: CGFloat
    let caption: String
    let content: Content

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [DPColors.widgetBackgroundStart(scheme), DPColors.widgetBackgroundEnd(scheme)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                content
                    .padding(14)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(scheme == .dark ? 0.16 : 0.65), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 12)

            Text(caption)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.76))
        }
    }
}

@main
struct WidgetShowcaseRenderer {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            fputs("Usage: render_widget_showcase <assets-dir>\n", stderr)
            exit(2)
        }
        let shotsDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            .appendingPathComponent("screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)

        let snap = DemoData.snapshot
        let hist = DemoData.history
        let delta = SharedStore.computeDelta(history: hist, currentFree: snap.freeBytes)

        let smallEntry = DiskPulseEntry(date: Date(), snapshot: snap, history: hist, delta: delta, focusMode: .smartAuto, isPlaceholder: false)
        let medEntry = DiskPulseEntry(date: Date(), snapshot: snap, history: hist, delta: delta, focusMode: .topHogs, isPlaceholder: false)
        let largeEntry = DiskPulseEntry(date: Date(), snapshot: snap, history: hist, delta: delta, focusMode: .smartAuto, isPlaceholder: false)

        let canvas = ZStack {
            LinearGradient(
                colors: [Color(hex: "#0A1020"), Color(hex: "#151E36"), Color(hex: "#1A1333"), Color(hex: "#0B1E28")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(RadialGradient(colors: [AdaptiveTone.violet.accent.opacity(0.24), .clear], center: .center, startRadius: 10, endRadius: 340))
                .frame(width: 680, height: 680)
                .offset(x: -260, y: -140)
            Circle()
                .fill(RadialGradient(colors: [AdaptiveTone.teal.accent.opacity(0.20), .clear], center: .center, startRadius: 10, endRadius: 300))
                .frame(width: 600, height: 600)
                .offset(x: 280, y: 150)

            HStack(alignment: .center, spacing: 26) {
                VStack(alignment: .trailing, spacing: 20) {
                    WidgetShell(width: 170, height: 170, caption: "Small · Capacity Gauge", content:
                        SmallDiskPulseView(entry: smallEntry)
                    )
                    WidgetShell(width: 364, height: 170, caption: "Medium · Top Space Hogs", content:
                        MediumDiskPulseView(entry: medEntry)
                    )
                }
                WidgetShell(width: 364, height: 382, caption: "Large · Full Breakdown + Trend + Quick Wins", content:
                    LargeDiskPulseView(entry: largeEntry)
                )
            }
            .environment(\.colorScheme, .dark)
        }
        .frame(width: 860, height: 490)

        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let width: CGFloat = 860
        let height: CGFloat = 490
        let appearance = NSAppearance(named: .darkAqua)
        let hosting = NSHostingView(rootView: canvas.environment(\.colorScheme, .dark).preferredColorScheme(.dark))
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
        win.orderBack(nil)
        for _ in 0..<8 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let scale: CGFloat = 2.0
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(width * scale),
            pixelsHigh: Int(height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "RenderError", code: 1)
        }
        rep.size = NSSize(width: width, height: height)
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        win.orderOut(nil)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "RenderError", code: 2)
        }
        let outURL = shotsDir.appendingPathComponent("widgets-showcase.png")
        try png.write(to: outURL)
        print("Rendered widgets-showcase.png (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    }
}
