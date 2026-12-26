import Foundation
import CSMC

public struct HardwareRailReading: Identifiable, Codable, Sendable, Hashable {
    public let key: String           // e.g. "PR1b", "PDTR", "PDBR"
    public let label: String         // e.g. "GPU Core Buck (VDD_GPU)"
    public let detail: String
    public let category: RailCategory
    public let watts: Double
    public let volts: Double?
    public let amps: Double?
    public let isBudgetCap: Bool

    public var id: String { key }
}

public struct PowerSnapshot: Sendable, Codable {
    public let timestamp: Date
    public let chipBrand: String

    // Primary headline power figures (Watts)
    public let systemTotalWatts: Double       // Instantaneous total system power draw
    public let smcFilteredTotalWatts: Double  // Raw SMC PSTR (2-3s filtered)
    public let dcInWatts: Double              // Wall / USB-C PD input power (PDTR)
    public let dcInVolts: Double              // VD0R
    public let dcInAmps: Double               // ID0R

    // Subsystem breakdown (Watts)
    public let cpuWatts: Double               // PHPC / PSVR
    public let gpuWatts: Double               // max(GPU PMIC rails, IOReport GPU Energy)
    public let gpuIOReportWatts: Double       // IOReport Energy Model GPU Energy
    public let dramWatts: Double              // PPMC
    public let socFabricWatts: Double         // PPSC
    public let displayWatts: Double           // PDBR
    public let ssdWatts: Double               // PN00
    public let boardAndIOWatts: Double        // P3F2 + P5SR + Pb0f + ports
    public let residualOtherWatts: Double     // Remainder of systemTotalWatts

    // Battery & Adapter state
    public let battery: SmartBatteryTelemetry

    // Full hardware rails inventory (~81 rails on M5 Max)
    public let rails: [HardwareRailReading]
}

public final class HardwareSampler {
    private var smcReader: OpaquePointer?
    private var ioReportReader: OpaquePointer?
    private var rawBuffer: [CSMCRawReading] = []
    public let chipBrand: String

    public init() {
        self.smcReader = csmc_open()
        self.ioReportReader = cioreport_open()
        let count = max(256, Int(csmc_key_count(self.smcReader)) + 16)
        self.rawBuffer = Array(repeating: CSMCRawReading(name: (0, 0, 0, 0, 0), kind: 0, value: 0), count: count)
        self.chipBrand = Self.readChipBrand()
    }

    deinit {
        if let r = smcReader { csmc_close(r) }
        if let io = ioReportReader { cioreport_close(io) }
    }

    private static func readChipBrand() -> String {
        var size: Int = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple Silicon" }
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    private static func tupleToString(_ t: (CChar, CChar, CChar, CChar, CChar)) -> String {
        let bytes: [CChar] = [t.0, t.1, t.2, t.3, 0]
        return String(cString: bytes)
    }

    public func sample() -> PowerSnapshot {
        let now = Date()
        var pMap: [String: Double] = [:]
        var vMap: [String: Double] = [:]
        var iMap: [String: Double] = [:]
        var battTemps: [Double] = []

        if let smc = smcReader {
            let n = rawBuffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
                guard let base = ptr.baseAddress else { return 0 }
                return csmc_read_all(smc, base, Int32(ptr.count))
            }
            for idx in 0..<Int(n) {
                let item = rawBuffer[idx]
                let key = Self.tupleToString(item.name)
                let val = item.value.isFinite ? item.value : 0.0
                switch Character(UnicodeScalar(UInt8(bitPattern: item.kind))) {
                case "P": pMap[key] = max(0.0, val)
                case "V": vMap[key] = max(0.0, val)
                case "I": iMap[key] = val
                case "T":
                    if val > 1.0 && val < 110.0 { battTemps.append(val) }
                default: break
                }
            }
        }

        let gpuIOReport = ioReportReader.map { cioreport_sample_gpu_watts($0) } ?? -1.0
        var battery = SmartBatteryReader.read()
        if battery.temperatureCelsius <= 0.1, !battTemps.isEmpty {
            battery.temperatureCelsius = battTemps.reduce(0, +) / Double(battTemps.count)
        }

        let vKeys = Set(vMap.keys)
        let iKeys = Set(iMap.keys)

        var rails: [HardwareRailReading] = []
        rails.reserveCapacity(pMap.count)

        for (pKey, pVal) in pMap {
            let desc = RailCatalog.describe(powerKey: pKey, availableV: vKeys, availableI: iKeys)
            let volts = desc.voltageKey.flatMap { vMap[$0] }
            let amps = desc.currentKey.flatMap { iMap[$0] }
            rails.append(HardwareRailReading(
                key: pKey,
                label: desc.label,
                detail: desc.detail,
                category: desc.category,
                watts: pVal,
                volts: volts,
                amps: amps,
                isBudgetCap: desc.isBudgetCap
            ))
        }

        // Add synthetic IOReport GPU rail if available so user can compare PMIC vs Energy Model
        if gpuIOReport >= 0 {
            rails.append(HardwareRailReading(
                key: "IGPU",
                label: "GPU Energy Model (IOReport)",
                detail: "Apple Silicon Energy Model nJ hardware accumulator delta",
                category: .socCompute,
                watts: gpuIOReport,
                volts: vMap["VR1b"],
                amps: iMap["IR1b"],
                isBudgetCap: false
            ))
        }

        rails.sort { a, b in
            if a.category != b.category {
                return (RailCategory.allCases.firstIndex(of: a.category) ?? 0) <
                       (RailCategory.allCases.firstIndex(of: b.category) ?? 0)
            }
            if a.isBudgetCap != b.isBudgetCap {
                return !a.isBudgetCap
            }
            return a.key < b.key
        }

        // Derive headline metrics carefully (avoiding double-counting!)
        let smcPSTR = pMap["PSTR"] ?? battery.telemetrySystemLoadWatts
        let dcInW = pMap["PDTR"] ?? battery.telemetrySystemPowerInWatts
        let dcInV = vMap["VD0R"] ?? battery.telemetryVoltageInVolts
        let dcInI = iMap["ID0R"] ?? battery.telemetryCurrentInAmps

        // Instantaneous system load:
        // When plugged into AC and not discharging, PDTR - max(0, batteryChargeW) responds immediately (0ms lag vs PSTR's 2.5s filter).
        // When on battery, -batteryNetWatts or PSTR gives true load.
        let instantSystemTotal: Double = {
            if battery.externalConnected && dcInW > 0.5 {
                let chargePower = max(0.0, battery.batteryNetWatts)
                let fastEst = max(0.5, dcInW - chargePower)
                // If fastEst and PSTR are close, or during fast transients, fastEst reflects real-time spikes immediately
                return fastEst
            } else if !battery.externalConnected && battery.batteryNetWatts < -0.5 {
                return max(smcPSTR, -battery.batteryNetWatts)
            }
            return max(0.5, smcPSTR)
        }()

        let cpuW = max(pMap["PHPC"] ?? 0.0, pMap["PSVR"] ?? 0.0)
        let gpuPMICW = (pMap["PR1b"] ?? 0.0) + (pMap["PR4b"] ?? 0.0) + (pMap["PR0b"] ?? 0.0) + (pMap["PR7b"] ?? 0.0)
        let gpuW = max(gpuPMICW, max(0.0, gpuIOReport))
        let dramW = pMap["PPMC"] ?? 0.0
        let socFabricW = pMap["PPSC"] ?? 0.0
        let displayW = pMap["PDBR"] ?? 0.0
        let ssdW = pMap["PN00"] ?? 0.0
        let boardIOW = (pMap["P3F2"] ?? 0.0) + (pMap["P5SR"] ?? 0.0) + (pMap["Pb0f"] ?? 0.0) +
                       (pMap["PFLR"] ?? 0.0) + (pMap["PH0R"] ?? 0.0) + (pMap["PH1R"] ?? 0.0) +
                       (pMap["PHCR"] ?? 0.0) + (pMap["PHDR"] ?? 0.0) + (pMap["PIDR"] ?? 0.0) + (pMap["PW3C"] ?? 0.0)

        let accounted = cpuW + gpuW + dramW + socFabricW + displayW + ssdW + boardIOW
        let residualW = max(0.0, instantSystemTotal - accounted)

        return PowerSnapshot(
            timestamp: now,
            chipBrand: chipBrand,
            systemTotalWatts: instantSystemTotal,
            smcFilteredTotalWatts: smcPSTR,
            dcInWatts: dcInW,
            dcInVolts: dcInV,
            dcInAmps: dcInI,
            cpuWatts: cpuW,
            gpuWatts: gpuW,
            gpuIOReportWatts: max(0.0, gpuIOReport),
            dramWatts: dramW,
            socFabricWatts: socFabricW,
            displayWatts: displayW,
            ssdWatts: ssdW,
            boardAndIOWatts: boardIOW,
            residualOtherWatts: residualW,
            battery: battery,
            rails: rails
        )
    }
}
