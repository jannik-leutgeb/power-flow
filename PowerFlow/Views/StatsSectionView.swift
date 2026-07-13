import SwiftUI

/// The toggleable stat groups below the Sankey diagram.
struct StatsSectionsView: View {
    @Environment(AppModel.self) private var model
    let snapshot: PowerSnapshot

    var body: some View {
        let settings = model.settings
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                if settings.showChargeGroup { chargeGroup }
                if settings.showPowerGroup { powerGroup }
                if settings.showHealthGroup { healthGroup }
            }
        }
    }

    // MARK: - Charge

    private var chargeGroup: some View {
        StatsGroup(title: "Charge", systemImage: batterySymbol) {
            if let percent = snapshot.chargePercent {
                StatRow(label: "Charge level", value: Formatters.percent(Double(percent)))
            }
            StatRow(label: "State", value: stateText)
            switch snapshot.timeRemaining {
            case .toFull(let minutes):
                StatRow(label: "Time to full", value: Formatters.minutes(minutes))
            case .toEmpty(let minutes):
                StatRow(label: "Time to empty", value: Formatters.minutes(minutes))
            case .calculating:
                StatRow(
                    label: snapshot.chargeState == .charging ? "Time to full" : "Time to empty",
                    value: String(localized: "Calculating…")
                )
            case nil:
                EmptyView()
            }
            StatRow(label: "Power source", value: powerSourceText)
        }
    }

    private var batterySymbol: String {
        guard let percent = snapshot.chargePercent else { return "battery.100percent" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var stateText: String {
        if snapshot.chargingOnHold { return String(localized: "Not charging (held)") }
        switch snapshot.chargeState {
        case .charging: return String(localized: "Charging")
        case .discharging: return String(localized: "Discharging")
        case .full: return String(localized: "Fully charged")
        case .notCharging: return String(localized: "Not charging")
        }
    }

    private var powerSourceText: String {
        switch snapshot.powerSource {
        case .ac:
            if let name = snapshot.adapter?.name { return name }
            return String(localized: "Power adapter")
        case .battery:
            return String(localized: "Battery")
        }
    }

    // MARK: - Power

    private var powerGroup: some View {
        StatsGroup(title: "Power", systemImage: "gauge.with.dots.needle.67percent") {
            if let system = snapshot.systemPowerW {
                StatRow(label: "System power", value: Formatters.watts(system))
            }
            if let adapterIn = snapshot.adapterPowerW {
                StatRow(label: "Adapter input", value: Formatters.watts(adapterIn))
            }
            if let adapter = snapshot.adapter,
               let negotiated = adapter.negotiatedWatts,
               let maximum = adapter.maximumWatts {
                StatRow(
                    label: "Negotiated",
                    value: String(localized: "\(Formatters.watts(negotiated, digits: 0)) of \(Formatters.watts(maximum, digits: 0))")
                )
            }
            StatRow(
                label: snapshot.batteryPowerW >= 0 ? "Charge power" : "Discharge power",
                value: Formatters.wattsSigned(snapshot.batteryPowerW)
            )
            if let voltage = snapshot.batteryVoltage {
                StatRow(label: "Voltage", value: Formatters.volts(voltage))
            }
            if let current = snapshot.batteryCurrent {
                StatRow(label: "Current", value: Formatters.amps(current))
            }
        }
    }

    // MARK: - Health

    private var healthGroup: some View {
        StatsGroup(title: "Health", systemImage: "heart.text.square") {
            if let health = snapshot.health.healthPercent {
                StatRow(label: "Maximum capacity", value: Formatters.percent(health, digits: 1))
            }
            if let maxCapacity = snapshot.health.maxCapacitymAh,
               let design = snapshot.health.designCapacitymAh {
                StatRow(
                    label: "Capacity",
                    value: String(localized: "\(Formatters.milliampereHours(maxCapacity)) of \(Formatters.milliampereHours(design))")
                )
            }
            if let cycles = snapshot.health.cycleCount {
                StatRow(label: "Cycle count", value: cycles.formatted())
            }
            if let serviceRecommended = snapshot.health.serviceRecommended {
                StatRow(
                    label: "Condition",
                    value: serviceRecommended
                        ? String(localized: "Service recommended")
                        : String(localized: "Normal")
                )
            }
            if let temperature = snapshot.health.temperatureC {
                StatRow(label: "Temperature", value: Formatters.celsius(temperature))
            }
        }
    }
}

// MARK: - Building blocks

struct StatsGroup<Rows: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
            rows
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }
}

struct StatRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .monospacedDigit()
        }
        .font(.callout)
    }
}
