import Foundation

/// Pure assembly of a `PowerSnapshot` from the three sources, including flow derivation.
enum SnapshotBuilder {
    /// Below this magnitude the battery counts as idle (neither charging nor discharging).
    static let batteryIdleThresholdW = 0.25

    static func build(
        battery: SmartBatteryReading?,
        ioPS: IOPSSummary,
        smc: SMCPowerReadings?,
        invalidUntil: Date? = nil,
        now: Date = .init()
    ) -> PowerSnapshot {
        var snapshot = PowerSnapshot(timestamp: now)
        snapshot.isValid = invalidUntil.map { now >= $0 } ?? true

        guard let battery else {
            // No AppleSmartBattery node (e.g. desktop): AC-only view from SMC.
            snapshot.hasBattery = false
            snapshot.powerSource = .ac
            snapshot.chargeState = .full
            snapshot.systemPowerW = smc?.systemTotalW
            snapshot.adapterPowerW = smc?.dcInW
            snapshot.flows = deriveFlows(
                onAC: true,
                adapterInW: snapshot.adapterPowerW,
                systemW: snapshot.systemPowerW,
                batteryW: 0,
                adapterLossW: nil
            )
            return snapshot
        }

        let onAC = battery.externalConnected
        snapshot.powerSource = onAC ? .ac : .battery
        snapshot.chargePercent = ioPS.percent ?? battery.currentCapacityPercent

        // Battery electricals. V * I is the primary signal; telemetry is the fallback.
        snapshot.batteryVoltage = battery.voltageMilliV.map { $0 / 1000 }
        snapshot.batteryCurrent = battery.amperageMilliA.map { $0 / 1000 }
        var batteryW = (snapshot.batteryVoltage ?? 0) * (snapshot.batteryCurrent ?? 0)
        if batteryW == 0, let telemetryW = battery.telemetry?.batteryPowerW {
            batteryW = telemetryW
        }
        snapshot.batteryPowerW = batteryW

        // Charge state.
        if !onAC {
            snapshot.chargeState = .discharging
        } else if battery.fullyCharged || ioPS.isCharged {
            snapshot.chargeState = .full
        } else if battery.isCharging || batteryW > Self.batteryIdleThresholdW {
            snapshot.chargeState = .charging
        } else if batteryW < -Self.batteryIdleThresholdW {
            snapshot.chargeState = .discharging   // adapter too weak, battery assists
        } else {
            snapshot.chargeState = .notCharging
        }
        snapshot.chargingOnHold = snapshot.chargeState == .notCharging
            && (battery.notChargingReason ?? 0) != 0

        switch snapshot.chargeState {
        case .charging:
            snapshot.timeRemaining = ioPS.timeToFullMinutes.map { .toFull(minutes: $0) } ?? .calculating
        case .discharging:
            snapshot.timeRemaining = ioPS.timeToEmptyMinutes.map { .toEmpty(minutes: $0) }
                ?? (onAC ? nil : .calculating)
        case .full, .notCharging:
            snapshot.timeRemaining = nil
        }

        // Power rails: SMC first — it updates on every read, while AppleSmartBattery
        // republishes its properties (incl. PowerTelemetryData) well below 1 Hz in
        // steady state. Telemetry serves as fallback and cross-check.
        snapshot.systemPowerW = smc?.systemTotalW ?? battery.telemetry?.systemLoadW
        snapshot.adapterPowerW = onAC
            ? smc?.dcInW ?? battery.adapterPowerW ?? battery.telemetry?.systemPowerInW
            : nil
        snapshot.adapter = onAC ? battery.adapter : nil

        // Unplug race: ExternalConnected flips immediately (event-driven), but
        // the gauge keeps publishing the previous charging Amperage for a few
        // seconds. On battery the pack is the only source — a non-negative
        // battery power is impossible there, so reconcile it against the live
        // system rail instead of showing "charging" while discharging.
        if !onAC, batteryW >= 0, let system = snapshot.systemPowerW, system > 0 {
            batteryW = -system
            snapshot.batteryPowerW = batteryW
            if let voltage = snapshot.batteryVoltage, voltage > 0 {
                snapshot.batteryCurrent = batteryW / voltage
            }
        }

        // Health.
        var health = BatteryHealthInfo()
        health.designCapacitymAh = battery.designCapacitymAh
        health.maxCapacitymAh = battery.nominalChargeCapacitymAh ?? battery.rawMaxCapacitymAh
        if let design = health.designCapacitymAh, design > 0, let max = health.maxCapacitymAh {
            health.healthPercent = Double(max) / Double(design) * 100
        }
        health.cycleCount = battery.cycleCount
        health.designCycleCount = battery.designCycleCount
        health.temperatureC = battery.virtualTemperatureC ?? battery.temperatureC
        let failed = (battery.permanentFailureStatus ?? 0) != 0
        let poorHealth = (health.healthPercent ?? 100) < 80
        let iopsPoor = ioPS.batteryHealth.map { $0 != "Good" } ?? false
        health.serviceRecommended = failed || poorHealth || iopsPoor
        snapshot.health = health

        snapshot.flows = deriveFlows(
            onAC: onAC,
            adapterInW: snapshot.adapterPowerW,
            systemW: snapshot.systemPowerW,
            batteryW: batteryW,
            adapterLossW: battery.telemetry?.adapterEfficiencyLossW
        )
        snapshot.batteryIsSource = batteryW < -Self.batteryIdleThresholdW
        return snapshot
    }

    /// Flow balance:
    ///   charging     — adapter = system + battery(in) + devices
    ///   discharging  — battery(out) [+ adapter] = system + devices
    /// `devices` is the clamped residual and explicitly an estimate.
    static func deriveFlows(
        onAC: Bool,
        adapterInW: Double?,
        systemW: Double?,
        batteryW: Double,
        adapterLossW: Double?
    ) -> PowerFlows {
        var flows = PowerFlows()
        flows.adapterLossW = max(0, adapterLossW ?? 0)
        flows.batteryInW = max(0, batteryW)
        flows.batteryOutW = max(0, -batteryW)
        flows.adapterInW = onAC ? max(0, adapterInW ?? 0) : 0

        let sourcesW = flows.adapterInW + flows.batteryOutW
        guard let measuredSystem = systemW else {
            // Without a system measurement the residual model collapses:
            // attribute everything that is not charging the battery to the system.
            flows.systemW = max(0, sourcesW - flows.batteryInW)
            return flows
        }
        flows.systemW = max(0, measuredSystem)
        let residual = sourcesW - flows.systemW - flows.batteryInW
        flows.devicesW = max(0, residual)
        flows.balanceErrorW = residual - flows.devicesW   // < 0 when sources under-measure
        return flows
    }
}
