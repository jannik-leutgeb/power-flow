import Foundation

/// High-level charge state of the internal battery.
enum BatteryChargeState: String, Sendable {
    case charging
    case discharging
    case full
    /// On AC, not charging and not full — e.g. charge held at a limit
    /// (optimized battery charging) or thermally inhibited.
    case notCharging
}

enum PowerSourceKind: String, Sendable {
    case ac
    case battery
}

enum TimeRemaining: Sendable, Equatable {
    case toFull(minutes: Int)
    case toEmpty(minutes: Int)
    case calculating
}

struct AdapterInfo: Sendable, Equatable {
    var name: String?
    var manufacturer: String?
    var adapterDescription: String?
    /// Negotiated PD contract in watts (`AdapterDetails.Watts`).
    var negotiatedWatts: Double?
    /// Maximum wattage the adapter offers (largest `UsbHvcMenu` profile).
    var maximumWatts: Double?
    /// Negotiated contract voltage (V) / current (A).
    var negotiatedVoltage: Double?
    var negotiatedCurrent: Double?
    var isWireless: Bool = false
}

struct BatteryHealthInfo: Sendable, Equatable {
    var designCapacitymAh: Int?
    /// Controller estimate of the current full-charge capacity
    /// (`NominalChargeCapacity` — same basis as System Settings).
    var maxCapacitymAh: Int?
    var healthPercent: Double?
    var cycleCount: Int?
    var designCycleCount: Int?
    var serviceRecommended: Bool?
    var temperatureC: Double?
}

/// Direction-resolved power flows in watts; every field is ≥ 0.
struct PowerFlows: Sendable, Equatable {
    /// Power actually drawn from the adapter (0 without adapter).
    var adapterInW: Double = 0
    var systemW: Double = 0
    /// Power flowing into the battery (charging side).
    var batteryInW: Double = 0
    /// Power drawn from the battery (discharging side).
    var batteryOutW: Double = 0
    /// Residual attributed to connected devices — a derived estimate, not a measurement.
    var devicesW: Double = 0
    /// Adapter conversion loss reported by telemetry (informational).
    var adapterLossW: Double = 0
    /// Signed residual the model could not attribute (~0 when sources are consistent).
    var balanceErrorW: Double = 0
}

struct PowerSnapshot: Sendable, Equatable {
    var timestamp: Date = .init()
    /// False while the battery gauge is settling (~30 s after wake from sleep).
    var isValid: Bool = true

    var powerSource: PowerSourceKind = .battery
    var chargeState: BatteryChargeState = .discharging
    var chargePercent: Int?
    var timeRemaining: TimeRemaining?
    /// True when the charger reports a non-zero NotChargingReason (e.g. 80 % charge hold).
    var chargingOnHold: Bool = false

    /// Signed battery power in W: positive = charging, negative = discharging.
    var batteryPowerW: Double = 0
    var batteryVoltage: Double?   // V
    var batteryCurrent: Double?   // A, signed like batteryPowerW
    var systemPowerW: Double?     // W
    /// Power actually drawn from the adapter right now (nil when disconnected/unknown).
    var adapterPowerW: Double?

    var adapter: AdapterInfo?
    var health: BatteryHealthInfo = .init()
    var hasBattery: Bool = true

    var flows: PowerFlows = .init()
    /// True when the battery acts as a source (left side of the Sankey).
    var batteryIsSource: Bool = false
}
