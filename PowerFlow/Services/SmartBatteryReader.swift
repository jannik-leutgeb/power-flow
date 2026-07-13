import Foundation
import IOKit

/// Values read from the `AppleSmartBattery` IORegistry node — the primary data source.
struct SmartBatteryReading: Sendable {
    var externalConnected: Bool = false
    var isCharging: Bool = false
    var fullyCharged: Bool = false
    var currentCapacityPercent: Int?
    var voltageMilliV: Double?
    /// Signed: positive = charging, negative = discharging. Normalized to mA.
    var amperageMilliA: Double?
    var instantAmperageMilliA: Double?
    var designCapacitymAh: Int?
    var nominalChargeCapacitymAh: Int?
    var rawMaxCapacitymAh: Int?
    var rawCurrentCapacitymAh: Int?
    var cycleCount: Int?
    var designCycleCount: Int?
    var temperatureC: Double?
    var virtualTemperatureC: Double?
    var permanentFailureStatus: Int?
    var notChargingReason: Int?
    var adapter: AdapterInfo?
    var telemetry: PowerTelemetry?
    /// `BatteryData.AdapterPower` — adapter power in W as a float, when present.
    var adapterPowerW: Double?
    var invalidWakeSeconds: Int?
    var updateTime: Date?
}

/// Subset of `PowerTelemetryData` (source values are mW/mA/mV, converted here to W/A/V).
struct PowerTelemetry: Sendable {
    var systemPowerInW: Double?
    var systemLoadW: Double?
    /// Signed like `Amperage`: discharge negative.
    var batteryPowerW: Double?
    var adapterEfficiencyLossW: Double?
    var systemVoltageInV: Double?
    var systemCurrentInA: Double?
}

final class SmartBatteryReader {
    private var service: io_service_t = 0

    init?() {
        service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
    }

    deinit {
        if service != 0 { IOObjectRelease(service) }
    }

    func read() -> SmartBatteryReading? {
        rawProperties().map(Self.parse)
    }

    /// Full property dictionary, for diagnostics.
    func rawProperties() -> [String: Any]? {
        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return props
    }

    static func parse(_ props: [String: Any]) -> SmartBatteryReading {
        var reading = SmartBatteryReading()
        reading.externalConnected = bool(props["ExternalConnected"])
        reading.isCharging = bool(props["IsCharging"])
        reading.fullyCharged = bool(props["FullyCharged"])
        reading.currentCapacityPercent = int(props["CurrentCapacity"])   // percent on Apple Silicon
        reading.voltageMilliV = num(props["Voltage"])
        reading.amperageMilliA = signedMilliAmps(props["Amperage"])
        reading.instantAmperageMilliA = signedMilliAmps(props["InstantAmperage"])
        reading.designCapacitymAh = int(props["DesignCapacity"])
        reading.nominalChargeCapacitymAh = int(props["NominalChargeCapacity"])
        reading.rawMaxCapacitymAh = int(props["AppleRawMaxCapacity"])
        reading.rawCurrentCapacitymAh = int(props["AppleRawCurrentCapacity"])
        reading.cycleCount = int(props["CycleCount"])
        reading.designCycleCount = int(props["DesignCycleCount9C"])
        reading.temperatureC = num(props["Temperature"]).map { $0 / 100 }
        reading.virtualTemperatureC = num(props["VirtualTemperature"]).map { $0 / 100 }
        reading.permanentFailureStatus = int(props["PermanentFailureStatus"])
        reading.invalidWakeSeconds = int(props["InvalidWakeSeconds"])
        reading.updateTime = int(props["UpdateTime"]).map { Date(timeIntervalSince1970: TimeInterval($0)) }

        if let charger = props["ChargerData"] as? [String: Any] {
            reading.notChargingReason = int(charger["NotChargingReason"])
        }
        if let batteryData = props["BatteryData"] as? [String: Any] {
            reading.adapterPowerW = num(batteryData["AdapterPower"])
        }
        if reading.externalConnected, let details = props["AdapterDetails"] as? [String: Any] {
            reading.adapter = parseAdapter(details)
        }
        if let telemetry = props["PowerTelemetryData"] as? [String: Any] {
            reading.telemetry = parseTelemetry(telemetry)
        }
        return reading
    }

    private static func parseAdapter(_ details: [String: Any]) -> AdapterInfo? {
        var adapter = AdapterInfo(isWireless: bool(details["IsWireless"]))
        adapter.name = details["Name"] as? String
        adapter.manufacturer = details["Manufacturer"] as? String
        adapter.adapterDescription = details["Description"] as? String
        if let watts = num(details["Watts"]), watts > 0 { adapter.negotiatedWatts = watts }
        adapter.negotiatedVoltage = num(details["AdapterVoltage"]).map { $0 / 1000 }
        adapter.negotiatedCurrent = num(details["Current"]).map { $0 / 1000 }
        let menuMax = (details["UsbHvcMenu"] as? [[String: Any]])?
            .compactMap { profile -> Double? in
                guard let maxVoltage = num(profile["MaxVoltage"]),
                      let maxCurrent = num(profile["MaxCurrent"]) else { return nil }
                return maxVoltage * maxCurrent / 1_000_000   // mV * mA -> W
            }
            .max()
        adapter.maximumWatts = [menuMax, adapter.negotiatedWatts].compactMap(\.self).max()
        // An all-nil adapter (nothing negotiated yet) is not worth reporting.
        return adapter.negotiatedWatts == nil && adapter.maximumWatts == nil ? nil : adapter
    }

    private static func parseTelemetry(_ telemetry: [String: Any]) -> PowerTelemetry {
        var result = PowerTelemetry()
        result.systemPowerInW = num(telemetry["SystemPowerIn"]).map { $0 / 1000 }
        result.systemLoadW = num(telemetry["SystemLoad"]).map { $0 / 1000 }
        result.batteryPowerW = signedNum(telemetry["BatteryPower"]).map { $0 / 1000 }
        result.adapterEfficiencyLossW = num(telemetry["AdapterEfficiencyLoss"]).map { $0 / 1000 }
        result.systemVoltageInV = num(telemetry["SystemVoltageIn"]).map { $0 / 1000 }
        result.systemCurrentInA = num(telemetry["SystemCurrentIn"]).map { $0 / 1000 }
        return result
    }

    // MARK: - Numeric coercion

    private static func num(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    private static func bool(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? false
    }

    /// Signed value that may arrive as a two's-complement UInt32 (kext quirk).
    private static func signedNum(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        var raw = number.int64Value
        if raw > Int64(Int32.max), raw <= Int64(UInt32.max) {
            raw -= Int64(UInt32.max) + 1
        }
        return Double(raw)
    }

    /// `Amperage` is documented in mA on Apple Silicon; some firmware reports µA.
    /// Anything beyond ±50 A cannot be mA, so it is scaled down.
    private static func signedMilliAmps(_ value: Any?) -> Double? {
        guard var milliAmps = signedNum(value) else { return nil }
        if abs(milliAmps) > 50_000 { milliAmps /= 1000 }
        return milliAmps
    }
}
