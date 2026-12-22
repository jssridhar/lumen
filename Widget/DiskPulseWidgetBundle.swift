import WidgetKit
import SwiftUI
import AppIntents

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
    static var description = IntentDescription("Choose what DiskPulse highlights on your Desktop.")

    @Parameter(title: "Focus Mode", default: .smartAuto)
    var focusMode: WidgetFocusMode
}

struct RefreshStorageIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh DiskPulse"
    static var description = IntentDescription("Triggers a fresh disk usage scan in DiskPulse.")

    func perform() async throws -> some IntentResult {
        SharedStore.postScanRequest()
        return .result()
    }
}

struct DiskPulseWidget: Widget {
    let kind: String = "dev.diskpulse.app.widget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: DiskPulseConfigIntent.self,
            provider: DiskPulseTimelineProvider()
        ) { entry in
            DiskPulseWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("DiskPulse")
        .description("Live Mac SSD capacity, category breakdown, trend sparkline, top space hogs, and reclaimable space.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct DiskPulseWidgetBundle: WidgetBundle {
    var body: some Widget {
        DiskPulseWidget()
    }
}
