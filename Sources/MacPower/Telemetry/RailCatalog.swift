import Foundation

public enum RailCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case systemDelivery = "System & Power Delivery"
    case socCompute = "SoC Compute & Memory"
    case displayStorageIO = "Display, Storage & Board I/O"
    case pmicPrimaryBuck = "PMIC Primary Buck Rails"
    case pmicGPUBuck = "PMIC GPU / Secondary Buck Rails"
    case pmicSocBuck = "PMIC SoC / Aux Buck Rails"
    case pmicLDO = "PMIC LDO Regulators"
    case zonesAndLimits = "Power Zones & Hardware Caps"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .systemDelivery: return "bolt.shield.fill"
        case .socCompute: return "cpu.fill"
        case .displayStorageIO: return "display"
        case .pmicPrimaryBuck: return "memorychip"
        case .pmicGPUBuck: return "sparkles.tv.fill"
        case .pmicSocBuck: return "square.grid.3x3.middle.filled"
        case .pmicLDO: return "waveform.path.ecg"
        case .zonesAndLimits: return "gauge.with.dots.needle.67percent"
        }
    }
}

public struct RailDescriptor: Sendable {
    public let key: String
    public let label: String
    public let detail: String
    public let category: RailCategory
    public let voltageKey: String?
    public let currentKey: String?
    public let isBudgetCap: Bool
}

public enum RailCatalog {
    /// Known Apple Silicon (M1..M5 Max) SMC Power Rail metadata & V/I pairings
    private static let explicit: [String: (label: String, detail: String, cat: RailCategory, vKey: String?, iKey: String?, isCap: Bool)] = [
        // System & Power Delivery
        "PSTR": ("System Total Power", "SMC filtered total MacBook power draw", .systemDelivery, "VP0R", nil, false),
        "PDTR": ("DC-In Adapter Input", "USB-C PD / MagSafe wall input rail", .systemDelivery, "VD0R", "ID0R", false),
        "PPBR": ("Main Battery / PPBUS Rail", "Primary 13V battery & system bus (PPBUS_G3H)", .systemDelivery, "VP0R", "IPBR", false),
        "PDBC": ("DC-In / Charger Aux", "Charger / battery controller path", .systemDelivery, "VD0R", "IDBC", false),
        "PD3C": ("USB-C PD Controller", "Power delivery controller rail", .systemDelivery, nil, "ID3C", false),
        "PINC": ("Input Current Sense Power", "Adapter input monitor rail", .systemDelivery, "VD0R", "IINC", false),

        // SoC Compute & Memory
        "PHPC": ("CPU Compute Package", "High-power CPU cluster compute rail", .socCompute, nil, nil, false),
        "PHPS": ("SoC Silicon Core", "High-power SoC core logic domain", .socCompute, nil, nil, false),
        "PPSM": ("PMIC SoC Total", "Combined PMIC SoC power domains", .socCompute, nil, nil, false),
        "PSVR": ("SoC Core VRM", "Primary SoC core voltage regulator output", .socCompute, "VSVR", "ISVR", false),
        "PPMC": ("Unified Memory / DRAM", "Memory controller & LPDDR5X DRAM domain", .socCompute, nil, "IPMC", false),
        "PPSC": ("SoC Fabric & SLC Cache", "System level cache & interconnect fabric", .socCompute, nil, "IPSC", false),
        "PCMC": ("Compute / Media Aux", "Auxiliary media / compute engine domain", .socCompute, nil, "ICMC", false),
        "PHPM": ("High-Power Media / Matrix", "High-power matrix / coprocessor domain", .socCompute, nil, nil, false),
        "PHP1": ("SoC Always-On Domain 1", "Base SoC standby & clock domain 1", .socCompute, nil, nil, false),
        "PHP2": ("SoC Always-On Domain 2", "Base SoC standby & clock domain 2", .socCompute, nil, nil, false),
        "PMVR": ("Memory VRM Aux", "Auxiliary memory voltage regulator", .socCompute, nil, "IMVR", false),

        // Display, Storage & Board I/O
        "PDBR": ("Display Panel & Backlight", "Liquid Retina XDR mini-LED backlight & TCON", .displayStorageIO, "VP0R", "IDBR", false),
        "PN00": ("NVMe NAND SSD", "Internal flash storage controller & NAND", .displayStorageIO, nil, nil, false),
        "P3F2": ("3.8V Wireless & Peripherals", "Wi-Fi / Bluetooth / sub-system 3.8V rail", .displayStorageIO, "VDMA", "I3F2", false),
        "P5SR": ("5.0V System Rail", "Internal 5V USB / accessory supply", .displayStorageIO, nil, "I5SR", false),
        "Pb0f": ("13.2V Audio / Boost Rail", "Speaker amplifier & high-voltage boost rail", .displayStorageIO, "Vb0f", "Ib0f", false),
        "PFLR": ("Keyboard Backlight", "Keyboard LED backlight rail", .displayStorageIO, nil, "IFLR", false),
        "PH0R": ("Thunderbolt / USB-C Port 0", "High-speed port group 0 power", .displayStorageIO, nil, "IH0R", false),
        "PH1R": ("Thunderbolt / USB-C Port 1", "High-speed port group 1 power", .displayStorageIO, nil, "IH1R", false),
        "PHCR": ("Thunderbolt Retimer / Aux", "USB-C / Thunderbolt controller rail", .displayStorageIO, nil, "IHCR", false),
        "PHDR": ("HDMI / DisplayPort I/O", "External display interface transceiver", .displayStorageIO, nil, "IHDR", false),
        "PIDR": ("Trackpad & Input HID", "Force Touch trackpad & HID sensor rail", .displayStorageIO, nil, "IIDR", false),
        "PW3C": ("Wireless Aux 3.3V", "Secondary wireless / RF front-end rail", .displayStorageIO, nil, "IW3C", false),

        // Notable GPU & PMIC Bucks empirically verified on M5 Max
        "PR1b": ("GPU Core Buck (VDD_GPU)", "Main Metal GPU shader/core buck rail", .pmicGPUBuck, "VR1b", "IR1b", false),
        "PR4b": ("GPU SRAM / Cache Buck", "GPU local cache & fabric buck rail", .pmicGPUBuck, "VR4b", "IR4b", false),
        "PR0b": ("GPU Aux / Media Buck 0", "GPU auxiliary power phase 0", .pmicGPUBuck, "VR0b", "IR0b", false),
        "PR7b": ("GPU Aux / Media Buck 7", "GPU auxiliary power phase 7", .pmicGPUBuck, "VR7b", "IR7b", false),
        "PS4b": ("GPU / SoC Shared Buck 4", "Co-switched GPU/SoC fabric buck rail", .pmicSocBuck, "VS4b", "IS4b", false),

        // Power Zones & Hardware Caps
        "PZC0": ("Power Zone C0 (Compute)", "Thermal/power accumulation zone C0", .zonesAndLimits, nil, nil, false),
        "PZC1": ("Power Zone C1 (Graphics/Aux)", "Thermal/power accumulation zone C1", .zonesAndLimits, nil, nil, false),
        "PZD1": ("Power Zone D1 (Display/Media)", "Thermal/power accumulation zone D1", .zonesAndLimits, nil, nil, false),
        "PZCB": ("Power Zone Base", "Baseline board zone sensor", .zonesAndLimits, nil, nil, false),
        "PZCU": ("Power Zone Uncore", "Uncore / I/O zone sensor", .zonesAndLimits, nil, nil, false),
        "PTHS": ("Thermal Headroom Sensor", "SoC dynamic thermal/power sensor", .zonesAndLimits, nil, nil, false),
        "PHPB": ("Package Power Cap (Limit)", "Hardware package maximum power budget", .zonesAndLimits, nil, nil, true),
        "PZT0": ("System Thermal Cap (Limit)", "Hardware peak system power envelope", .zonesAndLimits, nil, nil, true),
    ]

    public static func describe(powerKey: String, availableV: Set<String>, availableI: Set<String>) -> RailDescriptor {
        let suffix = String(powerKey.dropFirst())
        let autoV = availableV.contains("V" + suffix) ? ("V" + suffix) : nil
        let autoI = availableI.contains("I" + suffix) ? ("I" + suffix) : nil

        if let hit = explicit[powerKey] {
            return RailDescriptor(
                key: powerKey,
                label: hit.label,
                detail: hit.detail,
                category: hit.cat,
                voltageKey: hit.vKey ?? autoV,
                currentKey: hit.iKey ?? autoI,
                isBudgetCap: hit.isCap
            )
        }

        // Pattern-based PMIC Buck & LDO decoding: PP*b, PR*b, PS*b and PP*l, PR*l, PS*l
        let chars = Array(powerKey)
        if chars.count == 4, chars[0] == "P" {
            let pmic = chars[1]
            let chan = String(chars[2]).uppercased()
            let kind = chars[3]

            if kind == "b" && (pmic == "P" || pmic == "R" || pmic == "S") {
                let (pmicName, cat): (String, RailCategory) = {
                    switch pmic {
                    case "P": return ("Primary PMIC", .pmicPrimaryBuck)
                    case "R": return ("GPU/Right PMIC", .pmicGPUBuck)
                    default:  return ("SoC/Sec PMIC", .pmicSocBuck)
                    }
                }()
                return RailDescriptor(
                    key: powerKey,
                    label: "\(pmicName) Buck \(chan)",
                    detail: "Hardware step-down buck converter phase \(chan) (\(powerKey))",
                    category: cat,
                    voltageKey: autoV,
                    currentKey: autoI,
                    isBudgetCap: false
                )
            }

            if kind == "l" && (pmic == "P" || pmic == "R" || pmic == "S") {
                let pmicName: String = (pmic == "P") ? "Primary PMIC" : ((pmic == "R") ? "GPU/Right PMIC" : "SoC/Sec PMIC")
                return RailDescriptor(
                    key: powerKey,
                    label: "\(pmicName) LDO \(chan)",
                    detail: "Low-dropout linear regulator channel \(chan) (\(powerKey))",
                    category: .pmicLDO,
                    voltageKey: autoV,
                    currentKey: autoI,
                    isBudgetCap: false
                )
            }
        }

        return RailDescriptor(
            key: powerKey,
            label: "Hardware Rail \(powerKey)",
            detail: "AppleSMC monitored power sensor (\(powerKey))",
            category: .displayStorageIO,
            voltageKey: autoV,
            currentKey: autoI,
            isBudgetCap: false
        )
    }
}
