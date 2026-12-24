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

struct LumenConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Lumen Configuration"
    static var description = IntentDescription("Choose what Lumen highlights on your Desktop.")

    @Parameter(title: "Focus Mode", default: .smartAuto)
    var focusMode: WidgetFocusMode
}

struct RefreshStorageIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Lumen"
    static var description = IntentDescription("Triggers a fresh disk usage scan in Lumen.")

    func perform() async throws -> some IntentResult {
        SharedStore.postScanRequest()
        return .result()
    }
}

struct LumenWidget: Widget {
    let kind: String = "app.uselumen.lumen.widget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: LumenConfigIntent.self,
            provider: LumenTimelineProvider()
        ) { entry in
            LumenWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Lumen")
        .description("Live Mac SSD capacity, category breakdown, trend sparkline, top space hogs, and reclaimable space.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct LumenWidgetBundle: WidgetBundle {
    var body: some Widget {
        LumenWidget()
    }
}
