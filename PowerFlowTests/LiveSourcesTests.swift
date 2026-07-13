import Foundation
import Testing
@testable import PowerFlow

/// Smoke-Tests gegen die echten IOKit-/SMC-Quellen dieser Maschine.
/// Bewusst tolerante Assertions: Auf Geräten ohne Batterie/SMC gelten die
/// jeweiligen Pfade als trivial bestanden.
@Suite("Live-Quellen (Hardware-Smoke-Tests)")
struct LiveSourcesTests {
    @Test("IOPowerSources liefert plausible Werte")
    func ioPowerSources() {
        let summary = IOPowerSourcesReader().read()
        if let percent = summary.percent {
            #expect((0...100).contains(percent))
        }
        if let watts = summary.adapterWatts {
            #expect((0...500).contains(watts))
        }
    }

    @Test("AppleSmartBattery liefert plausible Werte")
    func smartBattery() {
        guard let reader = SmartBatteryReader(), let reading = reader.read() else { return }
        if let voltage = reading.voltageMilliV {
            #expect(voltage > 5000 && voltage < 20000)
        }
        if let temperature = reading.virtualTemperatureC ?? reading.temperatureC {
            #expect(temperature > 0 && temperature < 60)
        }
        if let percent = reading.currentCapacityPercent {
            #expect((0...100).contains(percent))
        }
        if let amperage = reading.amperageMilliA {
            #expect(abs(amperage) < 50_000)   // normalisiert, keine µA
        }
    }

    @Test("SMC: Rails plausibel, unbekannte Keys → nil")
    func smc() {
        guard let smc = SMCReader() else { return }
        let power = smc.readPower()
        for value in [power.systemTotalW, power.dcInW, power.batteryW].compactMap({ $0 }) {
            #expect(value > -500 && value < 500)
        }
        #expect(smc.readValue("ZZZZ") == nil)
        #expect(smc.readValue("xy") == nil)   // kein FourCC
    }

    @Test("PowerMonitor: Snapshot-Invarianten")
    func monitorSnapshot() async {
        let monitor = PowerMonitor()
        let snapshot = await monitor.snapshot()

        #expect(abs(snapshot.timestamp.timeIntervalSinceNow) < 5)
        let flows = snapshot.flows
        for value in [flows.adapterInW, flows.systemW, flows.batteryInW,
                      flows.batteryOutW, flows.devicesW, flows.adapterLossW] {
            #expect(value >= 0)
        }
        // Nie gleichzeitig laden und entladen.
        #expect(!(flows.batteryInW > 0 && flows.batteryOutW > 0))
        if snapshot.powerSource == .battery {
            #expect(snapshot.flows.adapterInW == 0)
            #expect(snapshot.adapter == nil)
        }
    }

    @Test("PowerMonitor: noteWake markiert Snapshots als ungültig")
    func monitorWake() async {
        let monitor = PowerMonitor()
        #expect(await monitor.snapshot().isValid)
        await monitor.noteWake()
        #expect(await monitor.snapshot().isValid == false)
    }

    @Test("PowerMonitor: Diagnosetext enthält alle Quellen-Sektionen")
    func monitorDiagnostics() async {
        let monitor = PowerMonitor()
        let text = await monitor.diagnosticsText()
        #expect(text.contains("IOPowerSources"))
        #expect(text.contains("SMC"))
        #expect(text.contains("AppleSmartBattery"))
    }

    @Test("PowerMonitor: Stream liefert fortlaufende Snapshots und terminiert")
    func monitorStream() async {
        let monitor = PowerMonitor(interval: { 0.05 })
        var count = 0
        var previous = Date.distantPast
        for await snapshot in await monitor.stream() {
            #expect(snapshot.timestamp >= previous)
            previous = snapshot.timestamp
            count += 1
            if count >= 3 { break }
        }
        #expect(count == 3)
    }
}
