import SwiftUI

public struct WidgetRootView: View {
    @ObservedObject var vm: PowerMonitorViewModel

    public init(vm: PowerMonitorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: vm.isExpanded ? 12 : 10) {
            topChromeBar

            if vm.isExpanded {
                expandedBody
            } else {
                compactBody
            }
        }
        .padding(vm.isExpanded ? 16 : 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Top Chrome / Header Bar

    private var topChromeBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(colors: [.cyan, .mint], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                Text("MacPower")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))

                Text(vm.latest.chipBrand)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Power source pill
            powerSourceBadge

            // Pin mode selector button
            Menu {
                Section("Desktop Placement Mode") {
                    ForEach(WindowPinMode.allCases) { mode in
                        Button {
                            vm.pinMode = mode
                        } label: {
                            Label(mode.rawValue, systemImage: vm.pinMode == mode ? "checkmark" : mode.icon)
                        }
                    }
                }
                Section("Sample Interval") {
                    ForEach([0.5, 1.0, 2.0, 5.0], id: \.self) { sec in
                        Button {
                            vm.pollInterval = sec
                        } label: {
                            Label(String(format: "%.1fs", sec), systemImage: vm.pollInterval == sec ? "checkmark" : "timer")
                        }
                    }
                }
                Divider()
                Button("Export History CSV…") {
                    vm.exportCSVInteractive()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.pinMode.icon)
                        .font(.system(size: 10.5, weight: .semibold))
                    if vm.isExpanded {
                        Text(vm.pinMode.rawValue)
                            .font(.system(size: 10.5, weight: .medium))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Window pinning mode & settings")

            // Compact <-> Expanded toggle
            Button {
                vm.isExpanded.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vm.isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(vm.isExpanded ? "Compact" : "Inspector")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .help(vm.isExpanded ? "Switch to compact desktop widget" : "Expand full rail inspector & statistics")
        }
    }

    private var powerSourceBadge: some View {
        let b = vm.latest.battery
        let icon = b.externalConnected ? (b.isCharging ? "bolt.batteryblock.fill" : "powerplug.fill") : "battery.75percent"
        let text: String = {
            if b.externalConnected {
                if b.adapterRatedWatts > 0 {
                    return "\(b.adapterRatedWatts)W PD · \(Int(b.stateOfChargePercent))%"
                }
                return "AC · \(Int(b.stateOfChargePercent))%"
            } else {
                return "Batt \(Int(b.stateOfChargePercent))%"
            }
        }()

        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10.5))
                .foregroundStyle(b.externalConnected ? Color.green : Color.orange)
            Text(text)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    // MARK: - Compact Desktop Widget Mode

    private var compactBody: some View {
        let s = vm.latest
        let st = vm.summaryStats

        return VStack(alignment: .leading, spacing: 10) {
            // Headline watts + mini subsystem pills
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SYSTEM POWER")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(String(format: "%.2f", s.systemTotalWatts))
                            .font(.system(size: 30, weight: .bold, design: .monospaced))
                        Text("W")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "Wall In: %.1f W (%.1fV)", s.dcInWatts, s.dcInVolts))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.green)
                    Text(String(format: "Battery: %+.2f W", s.battery.batteryNetWatts))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(s.battery.batteryNetWatts < -0.1 ? .orange : .secondary)
                    Text("\(s.rails.count) hardware rails live")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                }
            }

            // 5 subsystem quick meters
            HStack(spacing: 6) {
                compactPill(title: "CPU", watts: s.cpuWatts, color: .cyan)
                compactPill(title: "GPU", watts: s.gpuWatts, color: .purple)
                compactPill(title: "Disp", watts: s.displayWatts, color: .amberAccent)
                compactPill(title: "DRAM", watts: s.dramWatts + s.socFabricWatts, color: .mint)
                compactPill(title: "SSD", watts: s.ssdWatts, color: .blue)
            }

            HistoryChartsView(vm: vm, compact: true)

            // Statistics strip
            HStack(spacing: 0) {
                compactStatCell("AVG (\(vm.selectedWindow.rawValue))", String(format: "%.1f W", st.avgWatts))
                Divider().frame(height: 22)
                compactStatCell("P95", String(format: "%.1f W", st.p95Watts))
                Divider().frame(height: 22)
                compactStatCell("PEAK", String(format: "%.1f W", st.maxWatts))
                Divider().frame(height: 22)
                compactStatCell("ENERGY", PowerFormatting.energyWh(st.energyWattHours))
            }
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        }
    }

    private func compactPill(title: String, watts: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(String(format: "%.1fW", watts))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private func compactStatCell(_ label: String, _ val: String) -> some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(val)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Expanded Full Dashboard & All-Rails Inspector

    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            headlineSummaryCards
            HistoryChartsView(vm: vm, compact: false)
            statisticsAndBreakdownCard
            AllRailsInspectorView(vm: vm)
                .frame(maxHeight: .infinity)
        }
    }

    private var headlineSummaryCards: some View {
        let s = vm.latest
        let b = s.battery
        let st = vm.summaryStats

        return HStack(spacing: 10) {
            // Card 1: System Total Power
            summaryCard(
                title: "SYSTEM TOTAL LOAD",
                icon: "bolt.fill",
                accent: .cyan,
                primary: String(format: "%.2f W", s.systemTotalWatts),
                secondary: String(format: "SMC PSTR: %.2f W · %d rails", s.smcFilteredTotalWatts, s.rails.count),
                progress: min(1.0, s.systemTotalWatts / max(60.0, Double(max(b.adapterRatedWatts, 96))))
            )

            // Card 2: Wall / USB-C PD Adapter
            let adapterCap = max(1, b.adapterRatedWatts)
            summaryCard(
                title: b.externalConnected ? "WALL DC-IN (\(b.adapterDescription))" : "WALL DC-IN (DISCONNECTED)",
                icon: "powerplug.fill",
                accent: .green,
                primary: String(format: "%.2f W", s.dcInWatts),
                secondary: b.externalConnected
                    ? String(format: "%.2f V × %.3f A · %d%% of %dW", s.dcInVolts, s.dcInAmps, Int((s.dcInWatts / Double(adapterCap)) * 100), b.adapterRatedWatts)
                    : "Running on internal battery",
                progress: b.externalConnected ? min(1.0, s.dcInWatts / Double(adapterCap)) : 0.0
            )

            // Card 3: Battery Pack
            let battFlowLabel: String = {
                if abs(b.batteryNetWatts) < 0.08 {
                    return "Idle / Trickle (0.00 W)"
                } else if b.batteryNetWatts > 0 {
                    return String(format: "Charging +%0.2f W", b.batteryNetWatts)
                } else {
                    return String(format: "Discharging %.2f W", b.batteryNetWatts)
                }
            }()
            summaryCard(
                title: "BATTERY (\(Int(b.stateOfChargePercent))% · \(b.cycleCount) CYC)",
                icon: b.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                accent: b.batteryNetWatts < -0.1 ? .orange : .mint,
                primary: battFlowLabel,
                secondary: String(format: "%.2f V · %.1f °C · %d mAh", b.voltageVolts, b.temperatureCelsius, b.currentCapacityMah),
                progress: b.stateOfChargePercent / 100.0
            )

            // Card 4: Window Statistics & Cumulative Energy
            summaryCard(
                title: "ENERGY (\(vm.selectedWindow.title.uppercased()))",
                icon: "chart.bar.fill",
                accent: .purple,
                primary: PowerFormatting.energyWh(st.energyWattHours),
                secondary: String(format: "Avg %.1fW · P95 %.1fW · Peak %.1fW", st.avgWatts, st.p95Watts, st.maxWatts),
                progress: min(1.0, st.avgWatts / max(1.0, st.maxWatts))
            )
        }
    }

    private func summaryCard(title: String, icon: String, accent: Color, primary: String, secondary: String, progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(primary)
                .font(.system(size: 16.5, weight: .bold, design: .monospaced))
                .lineLimit(1)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08)).frame(height: 4)
                    Capsule().fill(accent).frame(width: max(3, geo.size.width * min(1.0, max(0.0, progress))), height: 4)
                }
            }
            .frame(height: 4)

            Text(secondary)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private var statisticsAndBreakdownCard: some View {
        let s = vm.latest
        let st = vm.summaryStats
        let totalWh = max(1e-9, st.cpuWh + st.gpuWh + st.displayWh + st.dramSocWh + st.ssdIOWh + st.otherWh)

        let shares: [(name: String, nowW: Double, wh: Double, pct: Double, color: Color)] = [
            ("CPU", s.cpuWatts, st.cpuWh, (st.cpuWh / totalWh) * 100.0, .cyan),
            ("GPU", s.gpuWatts, st.gpuWh, (st.gpuWh / totalWh) * 100.0, .purple),
            ("Display", s.displayWatts, st.displayWh, (st.displayWh / totalWh) * 100.0, .amberAccent),
            ("DRAM & SLC", s.dramWatts + s.socFabricWatts, st.dramSocWh, (st.dramSocWh / totalWh) * 100.0, .mint),
            ("SSD & Ports", s.ssdWatts + s.boardAndIOWatts, st.ssdIOWh, (st.ssdIOWh / totalWh) * 100.0, .blue),
            ("Board/Other", s.residualOtherWatts, st.otherWh, (st.otherWh / totalWh) * 100.0, .gray)
        ]

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Statistics & Subsystem Energy Breakdown (\(vm.selectedWindow.title))", systemImage: "sum")
                    .font(.system(size: 11.5, weight: .bold))

                Spacer()

                HStack(spacing: 14) {
                    statKv("Min", String(format: "%.2f W", st.minWatts))
                    statKv("Mean", String(format: "%.2f W", st.avgWatts))
                    statKv("StdDev", String(format: "±%.2f W", st.stdDevWatts))
                    statKv("P95", String(format: "%.2f W", st.p95Watts))
                    statKv("Peak", String(format: "%.2f W", st.maxWatts))
                    statKv("Samples", "\(st.sampleCount)")
                }
            }

            // Stacked horizontal energy proportion bar
            GeometryReader { geo in
                HStack(spacing: 1.5) {
                    ForEach(shares, id: \.name) { item in
                        let w = max(2, geo.size.width * CGFloat(item.pct / 100.0))
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(item.color)
                            .frame(width: w)
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())

            // Subsystem stats pills
            HStack(spacing: 8) {
                ForEach(shares, id: \.name) { item in
                    HStack(spacing: 5) {
                        Circle().fill(item.color).frame(width: 6.5, height: 6.5)
                        Text(item.name)
                            .font(.system(size: 10.5, weight: .semibold))
                        Spacer(minLength: 2)
                        Text(String(format: "%.1fW (%.0f%%)", item.nowW, item.pct))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func statKv(_ k: String, _ v: String) -> some View {
        HStack(spacing: 3) {
            Text(k + ":")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(v)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        }
    }
}
