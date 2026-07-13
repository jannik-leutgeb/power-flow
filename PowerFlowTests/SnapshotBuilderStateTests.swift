import Foundation
import Testing
@testable import PowerFlow

@Suite("SnapshotBuilder.build — Zustände, Prioritäten, Health")
struct SnapshotBuilderStateTests {
    private func chargingReading() -> SmartBatteryReading {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.isCharging = true
        reading.voltageMilliV = 12000
        reading.amperageMilliA = 2500   // +2.5 A -> +30 W
        reading.nominalChargeCapacitymAh = 4177
        reading.designCapacitymAh = 4563
        reading.cycleCount = 169
        reading.virtualTemperatureC = 32.39
        reading.temperatureC = 30.56
        var adapter = AdapterInfo()
        adapter.negotiatedWatts = 60
        adapter.maximumWatts = 96
        reading.adapter = adapter
        return reading
    }

    @Test("Laden: Zustand, Vorzeichen, Flows, Restzeit, Prozent-Priorität")
    func charging() {
        var ioPS = IOPSSummary()
        ioPS.percent = 45
        ioPS.timeToFullMinutes = 84
        ioPS.batteryHealth = "Good"
        let smc = SMCPowerReadings(systemTotalW: 18, dcInW: 55, batteryW: nil)

        let snapshot = SnapshotBuilder.build(battery: chargingReading(), ioPS: ioPS, smc: smc)

        #expect(snapshot.chargeState == .charging)
        #expect(near(snapshot.batteryPowerW, 30))
        #expect(snapshot.chargePercent == 45)
        #expect(snapshot.powerSource == .ac)
        #expect(snapshot.batteryIsSource == false)
        #expect(snapshot.timeRemaining == .toFull(minutes: 84))
        #expect(snapshot.adapterPowerW == 55)            // SMC PDTR hat Vorrang
        #expect(snapshot.systemPowerW == 18)             // SMC PSTR hat Vorrang
        #expect(near(snapshot.flows.devicesW, 7))        // 55 − 18 − 30
        #expect(snapshot.adapter?.negotiatedWatts == 60)
        #expect(snapshot.health.temperatureC == 32.39)   // Virtual bevorzugt
        #expect(snapshot.isValid)
    }

    @Test("Laden ohne IOPS-Restzeit → Calculating")
    func chargingWithoutTime() {
        let snapshot = SnapshotBuilder.build(battery: chargingReading(), ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.timeRemaining == .calculating)
    }

    @Test("Entladen: Seite kippt, Netzteil verschwindet aus dem Snapshot")
    func discharging() {
        var reading = chargingReading()
        reading.externalConnected = false
        reading.isCharging = false
        reading.amperageMilliA = -1250   // −15 W
        var ioPS = IOPSSummary()
        ioPS.timeToEmptyMinutes = 313

        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: ioPS, smc: nil)

        #expect(snapshot.chargeState == .discharging)
        #expect(snapshot.powerSource == .battery)
        #expect(near(snapshot.batteryPowerW, -15))
        #expect(snapshot.batteryIsSource)
        #expect(snapshot.adapterPowerW == nil)
        #expect(snapshot.adapter == nil)                 // trotz reading.adapter
        #expect(snapshot.flows.adapterInW == 0)
        #expect(snapshot.timeRemaining == .toEmpty(minutes: 313))
        #expect(snapshot.chargePercent == 80 || snapshot.chargePercent == nil)
    }

    @Test("Prozent-Fallback auf Registry, wenn IOPS nichts liefert")
    func percentFallback() {
        var reading = chargingReading()
        reading.currentCapacityPercent = 80
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.chargePercent == 80)
    }

    @Test("Voll geladen gewinnt gegen IsCharging")
    func fullyCharged() {
        var reading = chargingReading()
        reading.fullyCharged = true
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.chargeState == .full)
        #expect(snapshot.timeRemaining == nil)
    }

    @Test("Lade-Hold: notCharging + Hold-Flag aus NotChargingReason")
    func chargeHold() {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.voltageMilliV = 12391
        reading.amperageMilliA = 0
        reading.notChargingReason = 16777216
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.chargeState == .notCharging)
        #expect(snapshot.chargingOnHold)
        #expect(snapshot.timeRemaining == nil)
    }

    @Test("notCharging ohne Reason → kein Hold-Flag")
    func notChargingWithoutReason() {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.voltageMilliV = 12391
        reading.amperageMilliA = 0
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.chargeState == .notCharging)
        #expect(snapshot.chargingOnHold == false)
    }

    @Test("Akku-Assist am Netzteil: discharging trotz AC, Akku ist Quelle")
    func assistOnAC() {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.voltageMilliV = 12000
        reading.amperageMilliA = -500    // −6 W
        let smc = SMCPowerReadings(systemTotalW: 20, dcInW: 15, batteryW: nil)
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: smc)
        #expect(snapshot.chargeState == .discharging)
        #expect(snapshot.powerSource == .ac)
        #expect(snapshot.batteryIsSource)
        #expect(snapshot.adapterPowerW == 15)
    }

    @Test("Absteck-Race: veraltete Lade-Amperage wird gegen die Live-System-Rail aufgelöst")
    func staleAmperageAfterUnplug() {
        var reading = SmartBatteryReading()
        reading.externalConnected = false      // kippt sofort beim Abstecken
        reading.voltageMilliV = 12350
        reading.amperageMilliA = 350           // Gauge publiziert noch den Ladewert
        let smc = SMCPowerReadings(systemTotalW: 9.4, dcInW: 0, batteryW: nil)

        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: smc)

        #expect(snapshot.chargeState == .discharging)
        #expect(near(snapshot.batteryPowerW, -9.4))
        #expect(snapshot.batteryIsSource)
        #expect(snapshot.batteryCurrent.map { $0 < 0 } == true)
        #expect(near(snapshot.flows.batteryOutW, 9.4))
        #expect(near(snapshot.flows.systemW, 9.4))
        // Der Flow hat wieder eine Quelle — das Sankey bleibt nicht leer.
        #expect(snapshot.flows.batteryOutW > 0)
    }

    @Test("Absteck-Race ohne Systemmessung: keine Erfindung von Werten")
    func staleAmperageWithoutSystemRail() {
        var reading = SmartBatteryReading()
        reading.externalConnected = false
        reading.voltageMilliV = 12350
        reading.amperageMilliA = 350
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        // Ohne Live-Rail bleibt der (stale) Wert stehen — nächster Gauge-Publish korrigiert.
        #expect(near(snapshot.batteryPowerW, 12.35 * 0.35, 0.01))
    }

    @Test("Batterie-Leistung: Telemetrie-Fallback nur bei V×I == 0")
    func batteryPowerFallback() {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.voltageMilliV = 12000
        reading.amperageMilliA = 0
        var telemetry = PowerTelemetry()
        telemetry.batteryPowerW = -4.2
        reading.telemetry = telemetry
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(near(snapshot.batteryPowerW, -4.2))
        #expect(snapshot.batteryIsSource)
    }

    @Test("Rail-Prioritäten: SMC → BatteryData.AdapterPower → Telemetrie")
    func railPriorities() {
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.voltageMilliV = 12000
        reading.amperageMilliA = 0
        reading.adapterPowerW = 5.98
        var telemetry = PowerTelemetry()
        telemetry.systemPowerInW = 5.984
        telemetry.systemLoadW = 5.9
        reading.telemetry = telemetry

        // SMC vorhanden → gewinnt
        var snapshot = SnapshotBuilder.build(
            battery: reading, ioPS: IOPSSummary(),
            smc: SMCPowerReadings(systemTotalW: 11.5, dcInW: 13.2, batteryW: nil)
        )
        #expect(snapshot.adapterPowerW == 13.2)
        #expect(snapshot.systemPowerW == 11.5)

        // Ohne SMC → BatteryData.AdapterPower, Telemetrie-SystemLoad
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.adapterPowerW == 5.98)
        #expect(snapshot.systemPowerW == 5.9)

        // Ohne BatteryData → Telemetrie-SystemPowerIn
        reading.adapterPowerW = nil
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.adapterPowerW == 5.984)
    }

    @Test("Health: Prozent, Zyklen, Condition")
    func health() {
        var reading = chargingReading()
        reading.permanentFailureStatus = 0
        var ioPS = IOPSSummary()
        ioPS.batteryHealth = "Good"

        var snapshot = SnapshotBuilder.build(battery: reading, ioPS: ioPS, smc: nil)
        #expect(near(snapshot.health.healthPercent ?? 0, 4177.0 / 4563.0 * 100, 1e-6))
        #expect(snapshot.health.cycleCount == 169)
        #expect(snapshot.health.serviceRecommended == false)

        // Permanent failure → Service empfohlen
        reading.permanentFailureStatus = 2
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: ioPS, smc: nil)
        #expect(snapshot.health.serviceRecommended == true)

        // Schwache Kapazität → Service empfohlen
        reading.permanentFailureStatus = 0
        reading.nominalChargeCapacitymAh = 3000   // ~66 %
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: ioPS, smc: nil)
        #expect(snapshot.health.serviceRecommended == true)

        // IOPS meldet nicht "Good" → Service empfohlen
        reading.nominalChargeCapacitymAh = 4177
        ioPS.batteryHealth = "Poor"
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: ioPS, smc: nil)
        #expect(snapshot.health.serviceRecommended == true)
    }

    @Test("DesignCapacity 0 → kein Health-Prozent (kein Div/0)")
    func zeroDesignCapacity() {
        var reading = chargingReading()
        reading.designCapacitymAh = 0
        let snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        #expect(snapshot.health.healthPercent == nil)
    }

    @Test("Wake-Fenster markiert Snapshots als ungültig")
    func wakeWindow() {
        let reading = SmartBatteryReading()
        let future = Date().addingTimeInterval(10)
        let past = Date().addingTimeInterval(-1)
        #expect(SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil, invalidUntil: future).isValid == false)
        #expect(SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil, invalidUntil: past).isValid)
        #expect(SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil, invalidUntil: nil).isValid)
    }

    @Test("Desktop ohne Batterie: AC-only-Snapshot aus SMC")
    func desktopWithoutBattery() {
        let smc = SMCPowerReadings(systemTotalW: 42, dcInW: 45, batteryW: nil)
        let snapshot = SnapshotBuilder.build(battery: nil, ioPS: IOPSSummary(), smc: smc)
        #expect(snapshot.hasBattery == false)
        #expect(snapshot.powerSource == .ac)
        #expect(snapshot.systemPowerW == 42)
        #expect(snapshot.adapterPowerW == 45)
        #expect(near(snapshot.flows.devicesW, 3))
        #expect(snapshot.batteryIsSource == false)
    }
}
