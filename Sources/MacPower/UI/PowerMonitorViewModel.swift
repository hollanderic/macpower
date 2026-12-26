import Foundation
import SwiftUI
import AppKit

public enum WindowPinMode: String, CaseIterable, Identifiable {
    case desktopWidget = "Desktop Pin"
    case normalWindow = "Standard"
    case floatingHUD = "Always on Top"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .desktopWidget: return "pin.fill"
        case .normalWindow: return "macwindow"
        case .floatingHUD: return "square.on.square"
        }
    }
}

public enum ChartDisplayMode: String, CaseIterable, Identifiable {
    case subsystems = "Subsystems"
    case delivery = "Load vs Wall"
    case selectedRail = "Selected Rail"

    public var id: String { rawValue }
}

public enum RailSortOrder: String, CaseIterable, Identifiable {
    case wattsDesc = "Power (High → Low)"
    case keyAsc = "SMC Key (A → Z)"

    public var id: String { rawValue }
}

@MainActor
public final class PowerMonitorViewModel: ObservableObject {
    @Published public private(set) var latest: PowerSnapshot
    @Published public private(set) var historyPoints: [HistoricalPoint] = []
    @Published public private(set) var summaryStats: ChannelStatistics = ChannelStatistics()

    @Published public private(set) var selectedRailHistory: [RailHistoryPoint] = []
    @Published public private(set) var selectedRailStats: ChannelStatistics = ChannelStatistics()

    @Published public var selectedWindow: HistoryWindow = .fifteenMinutes {
        didSet { refreshHistory() }
    }
    @Published public var chartMode: ChartDisplayMode = .subsystems {
        didSet {
            if chartMode == .selectedRail && selectedRailKey == nil {
                selectedRailKey = "PHPC"
            }
            refreshHistory()
        }
    }
    @Published public var selectedRailKey: String? = "PHPC" {
        didSet {
            if selectedRailKey != nil {
                refreshSelectedRailHistory()
            }
        }
    }

    @Published public var isExpanded: Bool {
        didSet {
            UserDefaults.standard.set(isExpanded, forKey: "MacPower.isExpanded")
            onLayoutModeChanged?(isExpanded)
        }
    }
    @Published public var pinMode: WindowPinMode {
        didSet {
            UserDefaults.standard.set(pinMode.rawValue, forKey: "MacPower.pinMode")
            onPinModeChanged?(pinMode)
        }
    }
    @Published public var pollInterval: TimeInterval {
        didSet {
            UserDefaults.standard.set(pollInterval, forKey: "MacPower.pollInterval")
            restartTimer()
        }
    }

    // All-Rails Inspector UI state
    @Published public var railSearchText: String = ""
    @Published public var railSortOrder: RailSortOrder = .wattsDesc
    @Published public var activeRailsOnly: Bool = false
    @Published public var expandedCategories: Set<RailCategory> = [
        .systemDelivery, .socCompute, .displayStorageIO, .pmicGPUBuck
    ]

    public var onPinModeChanged: ((WindowPinMode) -> Void)?
    public var onLayoutModeChanged: ((Bool) -> Void)?
    public var onStatusTextChanged: ((String) -> Void)?

    private let sampler: HardwareSampler
    public let store: PowerHistoryStore
    private var timer: Timer?
    private var tickCount: Int = 0

    public init(sampler: HardwareSampler = HardwareSampler(), store: PowerHistoryStore = PowerHistoryStore()) {
        self.sampler = sampler
        self.store = store

        let savedExpanded = UserDefaults.standard.object(forKey: "MacPower.isExpanded") as? Bool ?? true
        self.isExpanded = savedExpanded

        let savedPin = UserDefaults.standard.string(forKey: "MacPower.pinMode")
            .flatMap(WindowPinMode.init(rawValue:)) ?? .desktopWidget
        self.pinMode = savedPin

        let savedInterval = UserDefaults.standard.double(forKey: "MacPower.pollInterval")
        self.pollInterval = (savedInterval >= 0.5 && savedInterval <= 10.0) ? savedInterval : 1.0

        // Take initial two samples 80ms apart so IOReport delta is immediately populated
        _ = sampler.sample()
        usleep(80_000)
        let first = sampler.sample()
        self.latest = first
        store.record(first)

        refreshHistory()
        restartTimer()
    }

    public func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func tick() {
        let snap = sampler.sample()
        self.latest = snap
        store.record(snap)
        tickCount += 1

        onStatusTextChanged?(String(format: "⚡ %.1fW", snap.systemTotalWatts))

        // Refresh chart queries every tick for 1m/15m, or every 3 ticks for longer windows
        let refreshStride = (selectedWindow == .oneMinute || selectedWindow == .fifteenMinutes) ? 1 : 3
        if tickCount % refreshStride == 0 {
            refreshHistory()
        }
    }

    public func refreshHistory() {
        let (pts, st) = store.fetchSummaryHistory(window: selectedWindow)
        self.historyPoints = pts
        self.summaryStats = st
        if chartMode == .selectedRail || selectedRailKey != nil {
            refreshSelectedRailHistory()
        }
    }

    public func refreshSelectedRailHistory() {
        guard let key = selectedRailKey else { return }
        let (pts, st) = store.fetchRailHistory(railKey: key, window: selectedWindow)
        self.selectedRailHistory = pts
        self.selectedRailStats = st
    }

    public func selectAndChartRail(_ rail: HardwareRailReading) {
        guard !rail.isBudgetCap else { return }
        selectedRailKey = rail.key
        chartMode = .selectedRail
    }

    public var selectedRailReading: HardwareRailReading? {
        guard let key = selectedRailKey else { return nil }
        return latest.rails.first(where: { $0.key == key })
    }

    public func filteredRails(for category: RailCategory) -> [HardwareRailReading] {
        let q = railSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = latest.rails.filter { rail in
            guard rail.category == category else { return false }
            if activeRailsOnly && !rail.isBudgetCap && rail.watts < 0.005 { return false }
            if !q.isEmpty {
                return rail.key.lowercased().contains(q) ||
                       rail.label.lowercased().contains(q) ||
                       rail.detail.lowercased().contains(q)
            }
            return true
        }
        switch railSortOrder {
        case .wattsDesc:
            return base.sorted { a, b in
                if a.isBudgetCap != b.isBudgetCap { return !a.isBudgetCap }
                if abs(a.watts - b.watts) > 0.0001 { return a.watts > b.watts }
                return a.key < b.key
            }
        case .keyAsc:
            return base.sorted { $0.key < $1.key }
        }
    }

    public func exportCSVInteractive() {
        let csv = store.exportCSV(window: selectedWindow)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "macpower-\(selectedWindow.rawValue)-\(Int(Date().timeIntervalSince1970)).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        if panel.runModal() == .OK, let url = panel.url {
            try? csv.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
