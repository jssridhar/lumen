import SwiftUI
import AppKit

// MARK: - Section mapping

extension LumenSectionID {
    var dashboardTab: DashboardTab {
        switch self {
        case .ai:         return .ai
        case .system:     return .system
        case .screenTime: return .screenTime
        case .overview:   return .overview
        case .hogs:       return .hogs
        case .reclaim:    return .reclaim
        case .settings:   return .settings
        }
    }
}

// MARK: - Menu bar popover brief

struct LocalPopoverInsightStrip: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @ObservedObject private var ai = AIUsageStore.shared
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            let tone = intel.popoverBriefTone
            let hasAlert = tone != .neutral
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: hasAlert ? "exclamationmark.triangle.fill" : "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hasAlert ? tone.accent : Color.accentColor)
                    .padding(.top, 1)

                Group {
                    if let text = intel.popoverBrief {
                        Text(text)
                            .font(.system(size: 11))
                            .foregroundStyle(DPColors.primaryInk(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    } else if intel.isGeneratingPopover {
                        Text("Summarizing this Mac…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("On-device brief ready")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    intel.refreshPopoverBriefIfNeeded(ai: ai.summary, disk: state.snapshot, history: state.history, force: true)
                } label: {
                    if intel.isGeneratingPopover {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.borderless)
                .help("Refresh on-device brief")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hasAlert ? tone.badgeFill(for: scheme) : DPColors.cardSurface(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(hasAlert ? tone.accent.opacity(0.28) : DPColors.cardBorder(scheme), lineWidth: 0.5)
            )
            .task(id: ai.summary?.generatedAt) {
                intel.refreshPopoverBriefIfNeeded(ai: ai.summary, disk: state.snapshot, history: state.history)
            }
        }
    }
}

// MARK: - AI Usage brief & spike explainer

struct AIInsightsCard: View {
    @Environment(\.colorScheme) private var scheme
    let summary: AIUsageSummary
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            let spike = LumenFacts.findSpendSpike(in: summary)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("On-Device Brief")
                        .font(.system(size: 12, weight: .semibold))
                    DPBadge(text: "Local", tone: .neutral, compact: true)
                    Spacer()
                    if let spike {
                        Button {
                            intel.explainSpendSpike(summary: summary)
                        } label: {
                            HStack(spacing: 4) {
                                if intel.isGeneratingSpendSpike {
                                    ProgressView().controlSize(.mini)
                                }
                                Text("Why the \(String(format: "%.1fx", spike.ratio)) spike?")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button {
                        intel.refreshAICoachIfNeeded(summary: summary, force: true)
                    } label: {
                        if intel.isGeneratingAICoach {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh on-device AI brief")
                }

                if let text = intel.aiCoachText {
                    Text(text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Summarizing cache efficiency, speed shifts, and quota pacing on this Mac…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                if let spikeText = intel.spendSpikeText {
                    Divider().overlay(DPColors.divider(scheme))
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "chart.bar.doc.horizontal")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AdaptiveTone.warning.accent)
                            .padding(.top, 2)
                        Text(spikeText)
                            .font(.system(size: 12))
                            .foregroundStyle(DPColors.secondaryInk(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .dpCard(cornerRadius: 10, padding: 14)
            .task(id: summary.generatedAt) {
                intel.refreshAICoachIfNeeded(summary: summary)
            }
        }
    }
}

// MARK: - System live triage

struct SystemDiagnoseButton: View {
    let disk: StorageSnapshot
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            Button {
                intel.diagnoseSystem(disk: disk)
            } label: {
                if intel.isDiagnosingSystem {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.mini)
                        Text("Checking…")
                    }
                } else {
                    Label("Diagnose", systemImage: "sparkles")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(intel.isDiagnosingSystem)
            .help("Correlate CPU, memory pressure, swap, AI processes, and free disk space on-device")
        }
    }
}

struct SystemDiagnosisCard: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled, let text = intel.systemDiagnosis {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("On-Device Check")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button {
                    intel.clearSystemDiagnosis()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Dismiss")
            }
            .dpCard(cornerRadius: 10, padding: 12)
        }
    }
}

// MARK: - Storage delta explainer

struct DiskDeltaExplainCard: View {
    @Environment(\.colorScheme) private var scheme
    let snapshot: StorageSnapshot
    let history: [HistoryPoint]
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(intel.diskDeltaText == nil ? "Want a plain-English summary of what changed on disk?" : "Space Change Summary")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                    Spacer()
                    Button {
                        intel.explainDiskDelta(snapshot: snapshot, history: history)
                    } label: {
                        if intel.isExplainingDiskDelta {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text("Summarizing…")
                            }
                        } else {
                            Text(intel.diskDeltaText == nil ? "Explain space change" : "Refresh")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(intel.isExplainingDiskDelta)
                }
                if let text = intel.diskDeltaText {
                    Text(text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(DPColors.secondaryInk(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .dpCard(cornerRadius: 10, padding: 12)
        }
    }
}

// MARK: - Space Hogs & Quick Wins explainers + goal planner

struct FolderExplainButton: View {
    let item: FolderItem
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            Button {
                intel.explainFolder(item)
            } label: {
                if intel.loadingFolderIDs.contains(item.id) {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "sparkles")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Explain what this folder holds (metadata only)")
        }
    }
}

struct FolderExplanationNote: View {
    @Environment(\.colorScheme) private var scheme
    let item: FolderItem
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled, let text = intel.folderExplanations[item.id] {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
        }
    }
}

struct ReclaimGoalPlannerBar: View {
    @Environment(\.colorScheme) private var scheme
    let reclaimables: [ReclaimableItem]
    let freeBytes: Int64
    @ObservedObject private var intel = LocalIntelligence.shared
    @State private var goalText = ""

    var body: some View {
        if intel.isFeatureEnabled && !reclaimables.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    TextField("Cleanup goal, e.g. Free 15 GB without touching Docker", text: $goalText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .onSubmit { submit() }
                    if !intel.plannedReclaimIDs.isEmpty || intel.plannedReclaimNote != nil {
                        Button("Clear") {
                            goalText = ""
                            intel.clearCleanupPlan()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }
                    Button {
                        submit()
                    } label: {
                        if intel.isPlanningCleanup {
                            ProgressView().controlSize(.mini)
                        } else {
                            Text("Plan")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(goalText.trimmingCharacters(in: .whitespaces).isEmpty || intel.isPlanningCleanup)
                }

                if let note = intel.plannedReclaimNote {
                    let selectedBytes = reclaimables
                        .filter { intel.plannedReclaimIDs.contains($0.id) }
                        .reduce(Int64(0)) { $0 + $1.bytes }
                    HStack(spacing: 8) {
                        if selectedBytes > 0 {
                            DPBadge(text: "Plan: \(ByteFmt.format(selectedBytes))", tone: .positive, compact: true)
                        }
                        Text(note)
                            .font(.system(size: 11.5))
                            .foregroundStyle(DPColors.secondaryInk(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .dpCard(cornerRadius: 10, padding: 12)
        }
    }

    private func submit() {
        intel.planCleanup(goal: goalText, reclaimables: reclaimables, freeBytes: freeBytes)
    }
}

struct ReclaimExplainButton: View {
    let item: ReclaimableItem
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled {
            Button {
                intel.explainReclaimable(item)
            } label: {
                if intel.loadingReclaimIDs.contains(item.id) {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "questionmark.circle")
                }
            }
            .help("Explain safety and side effects on-device")
        }
    }
}

struct ReclaimExplanationNote: View {
    @Environment(\.colorScheme) private var scheme
    let item: ReclaimableItem
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.isFeatureEnabled, let text = intel.reclaimExplanations[item.id] {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 2)
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DPColors.secondaryInk(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
        }
    }
}

// MARK: - Screen Time standup / daily recap

struct ScreenTimeRecapSection: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var ai = AIUsageStore.shared
    @ObservedObject private var intel = LocalIntelligence.shared
    @State private var copied = false

    var body: some View {
        if intel.isFeatureEnabled {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text("Daily Recap")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if let draft = intel.standupDraft {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(draft, forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button {
                        intel.draftStandup(ai: ai.summary)
                    } label: {
                        if intel.isDraftingStandup {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text("Drafting…")
                            }
                        } else {
                            Text(intel.standupDraft == nil ? "Draft Standup" : "Regenerate")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(intel.isDraftingStandup)
                }

                if let draft = intel.standupDraft {
                    Text(draft)
                        .font(.system(size: 12.5))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Generates a 3-bullet recap locally from today's apps and recent project folders.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .dpCard(cornerRadius: 10, padding: 12)
        }
    }
}

// MARK: - ⌘K Natural-language jump & Q&A sheet

struct LumenCommandSheet: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var state: AppState
    @Binding var smartFilter: HogSmartFilter
    @Binding var isPresented: Bool
    @ObservedObject private var ai = AIUsageStore.shared
    @ObservedObject private var intel = LocalIntelligence.shared

    @State private var query = ""
    @FocusState private var fieldFocused: Bool

    private let suggestions = [
        "Why is my Mac slow?",
        "What did I spend on Claude this week?",
        "Show safe caches",
        "Draft today's recap",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                TextField("Ask about your Mac or jump anywhere…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($fieldFocused)
                    .onSubmit { run(query) }
                if intel.isRunningCommand {
                    ProgressView().controlSize(.small)
                }
                Button("Done") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))

            if let answer = intel.commandAnswer {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Answer (from current snapshot)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(answer)
                        .font(.system(size: 13))
                        .foregroundStyle(DPColors.primaryInk(scheme))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DPColors.cardSurface(scheme)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DPColors.cardBorder(scheme), lineWidth: 0.5))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Try")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(suggestions, id: \.self) { item in
                        Button {
                            query = item
                            run(item)
                        } label: {
                            Text(item)
                                .font(.system(size: 12))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DPColors.cardSurfaceElevated(scheme)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 520)
        .background(DPColors.windowCanvas(scheme))
        .onAppear {
            intel.clearCommandAnswer()
            fieldFocused = true
        }
    }

    private func run(_ input: String) {
        Task {
            let cmd = await intel.handleCommandOrQuestion(
                input,
                ai: ai.summary,
                disk: state.snapshot,
                history: state.history
            )
            if let section = cmd.section {
                state.selectedTab = section.dashboardTab
            }
            if let filterRaw = cmd.hogFilterRaw,
               let parsedFilter = HogSmartFilter.allCases.first(where: { $0.rawValue == filterRaw }) {
                state.selectedCategory = nil
                smartFilter = parsedFilter
            }
            switch cmd.action {
            case .diagnoseSystem:
                state.selectedTab = .system
                intel.diagnoseSystem(disk: state.snapshot)
                isPresented = false
            case .explainDiskDelta:
                state.selectedTab = .overview
                intel.explainDiskDelta(snapshot: state.snapshot, history: state.history)
                isPresented = false
            case .draftStandup:
                state.selectedTab = .screenTime
                intel.draftStandup(ai: ai.summary)
                isPresented = false
            case .explainSpendSpike:
                state.selectedTab = .ai
                if let s = ai.summary { intel.explainSpendSpike(summary: s) }
                isPresented = false
            case .refreshAll:
                state.triggerDeepScan(force: true)
                ai.refresh()
                isPresented = false
            case nil:
                if !cmd.isQuestion && cmd.section != nil {
                    isPresented = false
                }
            }
        }
    }
}

// MARK: - Settings section (auto-hidden on macOS 14/15 and ineligible Macs)

struct LocalIntelligenceSettingsSection: View {
    @ObservedObject private var intel = LocalIntelligence.shared

    var body: some View {
        if intel.status.shouldShowSettingsSection {
            Section("On-Device Insights") {
                switch intel.status {
                case .available:
                    Toggle("Enable on-device insights", isOn: $intel.userEnabled)
                    LabeledContent {
                        HStack(spacing: 8) {
                            DPBadge(text: "Apple Intelligence · Ready", tone: .positive, compact: true)
                            Button("Clear Cache") { intel.clearCache() }
                        }
                    } label: {
                        Text("Status")
                        Text(intel.status.detailText)
                    }
                case .appleIntelligenceDisabled:
                    LabeledContent {
                        Button("Open Settings…") { intel.openAppleIntelligenceSettings() }
                    } label: {
                        Text("Apple Intelligence")
                        Text(intel.status.detailText)
                    }
                case .downloading:
                    LabeledContent {
                        Button("Check Again") { intel.refreshAvailability() }
                    } label: {
                        Text("Apple Intelligence")
                        Text(intel.status.detailText)
                    }
                case .unsupportedOS, .deviceNotEligible, .unavailable:
                    EmptyView()
                }
            }
        }
    }
}
