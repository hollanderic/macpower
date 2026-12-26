import SwiftUI
import Charts

private struct StackedSeriesPoint: Identifiable {
    let id: String
    let timestamp: Date
    let subsystem: String
    let watts: Double
}

public struct HistoryChartsView: View {
    @ObservedObject var vm: PowerMonitorViewModel
    let compact: Bool

    @State private var hoverDate: Date? = nil

    private static let subsystemOrder: [String] = [
        "CPU", "GPU", "Display", "Memory & SLC", "SSD & I/O", "Board & Other"
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            headerControls

            if vm.chartMode == .selectedRail, let rail = vm.selectedRailReading {
                selectedRailChart(rail: rail)
            } else if vm.chartMode == .delivery {
                powerDeliveryChart
            } else {
                stackedSubsystemsChart
            }
        }
        .padding(compact ? 10 : 14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var headerControls: some View {
        HStack(spacing: 8) {
            if !compact {
                Picker("", selection: $vm.chartMode) {
                    ForEach(ChartDisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)
            } else {
                Label("Power History", systemImage: "chart.xyaxis.line")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 3) {
                ForEach(HistoryWindow.allCases) { win in
                    Button {
                        vm.selectedWindow = win
                    } label: {
                        Text(win.rawValue)
                            .font(.system(size: 10.5, weight: vm.selectedWindow == win ? .bold : .medium, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(vm.selectedWindow == win ? Color.accentColor : Color.primary.opacity(0.07))
                            )
                            .foregroundStyle(vm.selectedWindow == win ? Color.white : Color.primary.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var stackedData: [StackedSeriesPoint] {
        var result: [StackedSeriesPoint] = []
        result.reserveCapacity(vm.historyPoints.count * 6)
        for p in vm.historyPoints {
            let t = p.timestamp.timeIntervalSince1970
            result.append(StackedSeriesPoint(id: "\(t)-cpu", timestamp: p.timestamp, subsystem: "CPU", watts: p.cpuWatts))
            result.append(StackedSeriesPoint(id: "\(t)-gpu", timestamp: p.timestamp, subsystem: "GPU", watts: p.gpuWatts))
            result.append(StackedSeriesPoint(id: "\(t)-disp", timestamp: p.timestamp, subsystem: "Display", watts: p.displayWatts))
            result.append(StackedSeriesPoint(id: "\(t)-mem", timestamp: p.timestamp, subsystem: "Memory & SLC", watts: p.dramWatts + p.socFabricWatts))
            result.append(StackedSeriesPoint(id: "\(t)-io", timestamp: p.timestamp, subsystem: "SSD & I/O", watts: p.ssdWatts + p.boardIOWatts))
            result.append(StackedSeriesPoint(id: "\(t)-oth", timestamp: p.timestamp, subsystem: "Board & Other", watts: p.otherWatts))
        }
        return result
    }

    private var nearestHistoryPoint: HistoricalPoint? {
        guard let hoverDate, !vm.historyPoints.isEmpty else { return nil }
        return vm.historyPoints.min(by: {
            abs($0.timestamp.timeIntervalSince(hoverDate)) < abs($1.timestamp.timeIntervalSince(hoverDate))
        })
    }

    private var stackedSubsystemsChart: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let hovered = nearestHistoryPoint {
                HStack(spacing: 10) {
                    Text(hovered.timestamp, style: .time)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: "Total %.1fW", hovered.totalWatts))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    Text(String(format: "CPU %.1fW · GPU %.1fW · Disp %.1fW · Mem %.1fW",
                                hovered.cpuWatts, hovered.gpuWatts, hovered.displayWatts, hovered.dramWatts + hovered.socFabricWatts))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Chart {
                ForEach(stackedData) { item in
                    AreaMark(
                        x: .value("Time", item.timestamp),
                        y: .value("Watts", item.watts)
                    )
                    .foregroundStyle(by: .value("Subsystem", item.subsystem))
                    .interpolationMethod(.catmullRom)
                }

                if let hovered = nearestHistoryPoint {
                    RuleMark(x: .value("Hover", hovered.timestamp))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartForegroundStyleScale([
                "CPU": Color.cyan,
                "GPU": Color.purple,
                "Display": Color.amberAccent,
                "Memory & SLC": Color.mint,
                "SSD & I/O": Color.blue,
                "Board & Other": Color.gray.opacity(0.55)
            ])
            .chartLegend(compact ? .hidden : .visible)
            .chartYAxis {
                AxisMarks(position: .leading) { val in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        .foregroundStyle(Color.primary.opacity(0.12))
                    AxisValueLabel {
                        if let d = val.as(Double.self) {
                            Text("\(Int(d))W")
                                .font(.system(size: 9.5, design: .monospaced))
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: compact ? 4 : 6)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.primary.opacity(0.06))
                    AxisValueLabel()
                        .font(.system(size: 9.5))
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - geo[proxy.plotFrame!].origin.x
                                if x >= 0, x <= proxy.plotSize.width,
                                   let date: Date = proxy.value(atX: x) {
                                    hoverDate = date
                                }
                            case .ended:
                                hoverDate = nil
                            }
                        }
                }
            }
            .frame(height: compact ? 115 : 185)
        }
    }

    private var powerDeliveryChart: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let hovered = nearestHistoryPoint {
                HStack(spacing: 12) {
                    Text(hovered.timestamp, style: .time)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: "System Load: %.2fW", hovered.totalWatts))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.cyan)
                    Text(String(format: "Wall DC-In: %.2fW", hovered.dcInWatts))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.green)
                    Text(String(format: "Battery Net: %+.2fW", hovered.batteryNetWatts))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.orange)
                }
            }

            Chart {
                ForEach(vm.historyPoints) { pt in
                    AreaMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Watts", pt.totalWatts)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.cyan.opacity(0.30), Color.cyan.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Watts", pt.totalWatts),
                        series: .value("Channel", "System Load")
                    )
                    .foregroundStyle(Color.cyan)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Watts", pt.dcInWatts),
                        series: .value("Channel", "Wall DC-In")
                    )
                    .foregroundStyle(Color.green)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 2]))
                    .interpolationMethod(.catmullRom)
                }

                if let hovered = nearestHistoryPoint {
                    RuleMark(x: .value("Hover", hovered.timestamp))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { val in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        .foregroundStyle(Color.primary.opacity(0.12))
                    AxisValueLabel {
                        if let d = val.as(Double.self) {
                            Text("\(Int(d))W")
                                .font(.system(size: 9.5, design: .monospaced))
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let x = loc.x - geo[proxy.plotFrame!].origin.x
                                if x >= 0, x <= proxy.plotSize.width,
                                   let date: Date = proxy.value(atX: x) {
                                    hoverDate = date
                                }
                            case .ended:
                                hoverDate = nil
                            }
                        }
                }
            }
            .frame(height: 185)

            HStack(spacing: 14) {
                legendDot(color: .cyan, label: "System Load (W)")
                legendDot(color: .green, label: "Wall DC-In PDTR (W)")
            }
            .font(.system(size: 10.5))
        }
    }

    private func selectedRailChart(rail: HardwareRailReading) -> some View {
        let st = vm.selectedRailStats
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(rail.key)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.18)))
                    .foregroundStyle(Color.accentColor)

                Text(rail.label)
                    .font(.system(size: 12, weight: .semibold))

                Text("— \(rail.detail)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Text(PowerFormatting.watts(rail.watts))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.orange)
            }

            Chart {
                ForEach(vm.selectedRailHistory) { pt in
                    AreaMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Watts", pt.watts)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange.opacity(0.35), Color.orange.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", pt.timestamp),
                        y: .value("Watts", pt.watts)
                    )
                    .foregroundStyle(Color.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.catmullRom)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { val in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                        .foregroundStyle(Color.primary.opacity(0.12))
                    AxisValueLabel {
                        if let d = val.as(Double.self) {
                            Text(PowerFormatting.wattsShort(d))
                                .font(.system(size: 9.5, design: .monospaced))
                        }
                    }
                }
            }
            .frame(height: 155)

            HStack(spacing: 14) {
                miniStat("Mean", PowerFormatting.watts(st.avgWatts))
                miniStat("Min", PowerFormatting.watts(st.minWatts))
                miniStat("P95", PowerFormatting.watts(st.p95Watts))
                miniStat("Peak", PowerFormatting.watts(st.maxWatts))
                miniStat("Energy", PowerFormatting.energyWh(st.energyWattHours))
                if let v = rail.volts {
                    miniStat("Volts", String(format: "%.3f V", v))
                }
                if let a = rail.amps {
                    miniStat("Current", PowerFormatting.amps(a))
                }
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
        }
    }

    private func miniStat(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title + ":")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        }
    }
}

public enum PowerFormatting {
    public static func watts(_ w: Double) -> String {
        if w >= 10.0 {
            return String(format: "%.2f W", w)
        } else if w >= 0.1 {
            return String(format: "%.3f W", w)
        } else {
            return String(format: "%.1f mW", w * 1000.0)
        }
    }

    public static func wattsShort(_ w: Double) -> String {
        if w >= 1.0 {
            return String(format: "%.1fW", w)
        } else {
            return String(format: "%.0fmW", w * 1000.0)
        }
    }

    public static func amps(_ a: Double) -> String {
        if abs(a) >= 0.1 {
            return String(format: "%.3f A", a)
        } else {
            return String(format: "%.1f mA", a * 1000.0)
        }
    }

    public static func energyWh(_ wh: Double) -> String {
        if wh >= 1.0 {
            return String(format: "%.2f Wh", wh)
        } else {
            return String(format: "%.1f mWh", wh * 1000.0)
        }
    }
}

extension Color {
    static let amberAccent = Color(red: 0.98, green: 0.72, blue: 0.15)
}
