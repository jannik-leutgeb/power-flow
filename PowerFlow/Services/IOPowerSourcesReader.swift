import Foundation
import IOKit.ps

/// High-level state from the IOPowerSources API (charge %, state, remaining time).
struct IOPSSummary: Sendable {
    var providingAC: Bool = false
    var percent: Int?
    var isCharging: Bool = false
    var isCharged: Bool = false
    var timeToEmptyMinutes: Int?   // nil = unknown / still calculating
    var timeToFullMinutes: Int?
    var batteryHealth: String?
    var adapterWatts: Int?
}

struct IOPowerSourcesReader: Sendable {
    func read() -> IOPSSummary {
        var summary = IOPSSummary()
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return summary }
        if let providing = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? {
            summary.providingAC = providing == kIOPSACPowerValue
        }
        if let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let description = IOPSGetPowerSourceDescription(snapshot, source)?
                    .takeUnretainedValue() as? [String: Any],
                    description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
                else { continue }
                summary.percent = description[kIOPSCurrentCapacityKey] as? Int
                summary.isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
                summary.isCharged = description[kIOPSIsChargedKey] as? Bool ?? false
                if let minutes = description[kIOPSTimeToEmptyKey] as? Int, minutes > 0 {
                    summary.timeToEmptyMinutes = minutes
                }
                if let minutes = description[kIOPSTimeToFullChargeKey] as? Int, minutes > 0 {
                    summary.timeToFullMinutes = minutes
                }
                summary.batteryHealth = description[kIOPSBatteryHealthKey] as? String
            }
        }
        if let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
            summary.adapterWatts = adapter[kIOPSPowerAdapterWattsKey] as? Int
        }
        return summary
    }
}
