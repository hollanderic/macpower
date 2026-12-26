import Foundation
import IOKit

public struct SmartBatteryTelemetry: Sendable, Codable {
    public var externalConnected: Bool = false
    public var isCharging: Bool = false
    public var currentCapacityMah: Int = 0
    public var maxCapacityMah: Int = 1
    public var designCapacityMah: Int = 1
    public var stateOfChargePercent: Double = 100.0
    public var cycleCount: Int = 0
    public var voltageVolts: Double = 0.0
    public var amperageAmps: Double = 0.0      // signed: + charging, - discharging
    public var batteryNetWatts: Double = 0.0   // signed: + into battery, - out of battery
    public var temperatureCelsius: Double = 0.0
    public var timeRemainingMinutes: Int? = nil

    // Adapter USB-PD details
    public var adapterRatedWatts: Int = 0
    public var adapterNegotiatedVolts: Double = 0.0
    public var adapterNegotiatedAmps: Double = 0.0
    public var adapterDescription: String = "Battery"

    // PowerTelemetryData
    public var telemetrySystemLoadWatts: Double = 0.0
    public var telemetrySystemPowerInWatts: Double = 0.0
    public var telemetryAdapterLossWatts: Double = 0.0
    public var telemetryVoltageInVolts: Double = 0.0
    public var telemetryCurrentInAmps: Double = 0.0

    public init() {}
}

public enum SmartBatteryReader {
    public static func read() -> SmartBatteryTelemetry {
        var info = SmartBatteryTelemetry()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return info }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = propsRef?.takeRetainedValue() as? [String: Any] else {
            return info
        }

        info.externalConnected = (dict["ExternalConnected"] as? Bool) ?? false
        info.isCharging = (dict["IsCharging"] as? Bool) ?? false

        let battData = dict["BatteryData"] as? [String: Any]
        let rawCur = (battData?["RemainingCapacity"] as? Int)
            ?? (dict["AppleRawCurrentCapacity"] as? Int)
            ?? (dict["CurrentCapacity"] as? Int) ?? 0
        let rawMax = (battData?["FullChargeCapacity"] as? Int)
            ?? (dict["AppleRawMaxCapacity"] as? Int)
            ?? (dict["MaxCapacity"] as? Int) ?? 1
        info.currentCapacityMah = rawCur
        info.maxCapacityMah = max(1, rawMax)
        info.designCapacityMah = (battData?["DesignCapacity"] as? Int)
            ?? (dict["DesignCapacity"] as? Int)
            ?? info.maxCapacityMah

        if let pct = dict["CurrentCapacity"] as? Int, (dict["MaxCapacity"] as? Int) == 100 {
            info.stateOfChargePercent = Double(pct)
        } else {
            info.stateOfChargePercent = min(100.0, max(0.0, (Double(rawCur) / Double(info.maxCapacityMah)) * 100.0))
        }

        info.cycleCount = (dict["CycleCount"] as? Int) ?? 0

        if let mv = dict["Voltage"] as? Int {
            info.voltageVolts = Double(mv) / 1000.0
        }
        // InstantAmperage in IORegistry can be unsigned 64-bit representation of negative Int
        if let rawAmp = dict["InstantAmperage"] as? Int {
            let signedMa = Int(Int64(bitPattern: UInt64(bitPattern: Int64(rawAmp))))
            info.amperageAmps = Double(signedMa) / 1000.0
        } else if let rawAmp = dict["Amperage"] as? Int {
            let signedMa = Int(Int64(bitPattern: UInt64(bitPattern: Int64(rawAmp))))
            info.amperageAmps = Double(signedMa) / 1000.0
        }
        info.batteryNetWatts = info.voltageVolts * info.amperageAmps

        if let tempRaw = dict["Temperature"] as? Int {
            info.temperatureCelsius = Double(tempRaw) / 100.0
        }

        if let tr = dict["TimeRemaining"] as? Int, tr > 0 && tr < 6000 {
            info.timeRemainingMinutes = tr
        }

        if let adapter = dict["AdapterDetails"] as? [String: Any] {
            info.adapterRatedWatts = (adapter["Watts"] as? Int) ?? 0
            if let mv = adapter["AdapterVoltage"] as? Int {
                info.adapterNegotiatedVolts = Double(mv) / 1000.0
            }
            if let ma = adapter["Current"] as? Int {
                info.adapterNegotiatedAmps = Double(ma) / 1000.0
            }
            if let desc = adapter["Description"] as? String, !desc.isEmpty {
                info.adapterDescription = desc.uppercased()
            } else if info.externalConnected {
                info.adapterDescription = "AC Adapter"
            }
        }

        if let ptd = dict["PowerTelemetryData"] as? [String: Any] {
            if let mw = ptd["SystemLoad"] as? Int {
                info.telemetrySystemLoadWatts = Double(mw) / 1000.0
            }
            if let mw = ptd["SystemPowerIn"] as? Int {
                info.telemetrySystemPowerInWatts = Double(mw) / 1000.0
            }
            if let mw = ptd["AdapterEfficiencyLoss"] as? Int {
                info.telemetryAdapterLossWatts = Double(mw) / 1000.0
            }
            if let mv = ptd["SystemVoltageIn"] as? Int {
                info.telemetryVoltageInVolts = Double(mv) / 1000.0
            }
            if let ma = ptd["SystemCurrentIn"] as? Int {
                info.telemetryCurrentInAmps = Double(ma) / 1000.0
            }
        }

        return info
    }
}
