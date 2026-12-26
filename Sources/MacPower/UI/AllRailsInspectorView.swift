import SwiftUI

public struct AllRailsInspectorView: View {
    @ObservedObject var vm: PowerMonitorViewModel

    private var maxActiveRailWatts: Double {
        let m = vm.latest.rails
            .filter { !$0.isBudgetCap }
            .map(\.watts)
            .max() ?? 1.0
        return max(1.0, m)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Toolbar: title, count, search, active filter, sort order
            HStack(spacing: 10) {
                Label("Hardware Power Rails (\(vm.latest.rails.count))", systemImage: "cpu")
                    .font(.system(size: 12.5, weight: .bold))

                Text("Click any rail to plot its dedicated history")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                Spacer()

                Toggle("Active (>5 mW)", isOn: $vm.activeRailsOnly)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))

                Picker("", selection: $vm.railSortOrder) {
                    ForEach(RailSortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .frame(width: 155)
                .controlSize(.small)

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("Filter rails (e.g. GPU, PR1b, Buck)…", text: $vm.railSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 175)
                    if !vm.railSearchText.isEmpty {
                        Button {
                            vm.railSearchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }

            // Column headers
            HStack(spacing: 8) {
                Text("KEY")
                    .frame(width: 48, alignment: .leading)
                Text("HARDWARE RAIL / REGULATOR")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("LOAD")
                    .frame(width: 90, alignment: .leading)
                Text("VOLTAGE")
                    .frame(width: 72, alignment: .trailing)
                Text("CURRENT")
                    .frame(width: 78, alignment: .trailing)
                Text("POWER")
                    .frame(width: 86, alignment: .trailing)
            }
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)

            // Grouped rail list
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(RailCategory.allCases) { category in
                        let items = vm.filteredRails(for: category)
                        if !items.isEmpty {
                            categorySection(category: category, items: items)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func categorySection(category: RailCategory, items: [HardwareRailReading]) -> some View {
        let isOpen = vm.expandedCategories.contains(category) || !vm.railSearchText.isEmpty
        let catSum = items.filter { !$0.isBudgetCap }.reduce(0.0) { $0 + $1.watts }

        return VStack(alignment: .leading, spacing: 3) {
            Button {
                if vm.expandedCategories.contains(category) {
                    vm.expandedCategories.remove(category)
                } else {
                    vm.expandedCategories.insert(category)
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)

                    Image(systemName: category.symbolName)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)

                    Text(category.rawValue)
                        .font(.system(size: 11.5, weight: .semibold))

                    Text("\(items.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if category != .systemDelivery && category != .zonesAndLimits {
                        Text("Group Sum: " + PowerFormatting.watts(catSum))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(spacing: 2) {
                    ForEach(items) { rail in
                        railRow(rail)
                    }
                }
            }
        }
    }

    private func railRow(_ rail: HardwareRailReading) -> some View {
        let isSelected = (vm.selectedRailKey == rail.key && vm.chartMode == .selectedRail)
        let ratio = rail.isBudgetCap ? 0.0 : min(1.0, max(0.0, rail.watts / maxActiveRailWatts))

        return Button {
            vm.selectAndChartRail(rail)
        } label: {
            HStack(spacing: 8) {
                Text(rail.key)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isSelected ? Color.orange : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .frame(width: 48, alignment: .leading)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(rail.label)
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                        if rail.isBudgetCap {
                            Text("CAP")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.purple.opacity(0.2)))
                                .foregroundStyle(.purple)
                        }
                    }
                    Text(rail.detail)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Proportional bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.07))
                            .frame(height: 5)
                        if !rail.isBudgetCap && ratio > 0.003 {
                            Capsule()
                                .fill(barColor(for: rail))
                                .frame(width: max(3, geo.size.width * ratio), height: 5)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(width: 90, height: 14)

                Text(rail.volts.map { String(format: "%.3f V", $0) } ?? "—")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .trailing)

                Text(rail.amps.map { PowerFormatting.amps($0) } ?? "—")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .trailing)

                Text(PowerFormatting.watts(rail.watts))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(rail.isBudgetCap ? .secondary : (rail.watts >= 1.0 ? Color.primary : Color.secondary))
                    .frame(width: 86, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.orange.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(rail.key) — \(rail.label): \(rail.detail)")
    }

    private func barColor(for rail: HardwareRailReading) -> Color {
        switch rail.category {
        case .systemDelivery: return .green
        case .socCompute: return .cyan
        case .displayStorageIO: return .amberAccent
        case .pmicGPUBuck: return .purple
        case .pmicPrimaryBuck, .pmicSocBuck: return .mint
        case .pmicLDO: return .blue
        case .zonesAndLimits: return .orange
        }
    }
}
