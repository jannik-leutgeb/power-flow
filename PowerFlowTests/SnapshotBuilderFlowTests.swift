import Foundation
import Testing
@testable import PowerFlow

@Suite("SnapshotBuilder.deriveFlows")
struct SnapshotBuilderFlowTests {
    @Test("Laden: Netzteil = System + Akku + Geräte")
    func chargingResidual() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: 60, systemW: 20, batteryW: 35, adapterLossW: 1
        )
        #expect(near(flows.adapterInW, 60))
        #expect(near(flows.systemW, 20))
        #expect(near(flows.batteryInW, 35))
        #expect(near(flows.batteryOutW, 0))
        #expect(near(flows.devicesW, 5))
        #expect(near(flows.balanceErrorW, 0))
        #expect(near(flows.adapterLossW, 1))
    }

    @Test("Entladen: Akku = System + Geräte")
    func dischargingResidual() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: false, adapterInW: nil, systemW: 15, batteryW: -18, adapterLossW: nil
        )
        #expect(near(flows.adapterInW, 0))
        #expect(near(flows.batteryOutW, 18))
        #expect(near(flows.batteryInW, 0))
        #expect(near(flows.devicesW, 3))
        #expect(near(flows.balanceErrorW, 0))
    }

    @Test("Schwaches Netzteil: Netzteil + Akku speisen gemeinsam")
    func batteryAssist() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: 15, systemW: 20, batteryW: -6, adapterLossW: nil
        )
        #expect(near(flows.adapterInW, 15))
        #expect(near(flows.batteryOutW, 6))
        #expect(near(flows.devicesW, 1))
    }

    @Test("Negatives Residuum wird zu Δ, nie zu negativen Geräten")
    func negativeResidualClamps() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: 10, systemW: 14, batteryW: 0, adapterLossW: nil
        )
        #expect(flows.devicesW == 0)
        #expect(near(flows.balanceErrorW, -4))
    }

    @Test("Ohne Systemmessung kollabiert das Modell aufs System (Laden)")
    func missingSystemMeasurementCharging() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: 45, systemW: nil, batteryW: 30, adapterLossW: nil
        )
        #expect(near(flows.systemW, 15))
        #expect(flows.devicesW == 0)
    }

    @Test("Ohne Systemmessung kollabiert das Modell aufs System (Entladen)")
    func missingSystemMeasurementDischarging() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: false, adapterInW: nil, systemW: nil, batteryW: -12, adapterLossW: nil
        )
        #expect(near(flows.systemW, 12))
        #expect(flows.devicesW == 0)
    }

    @Test("Unbekannte Netzteil-Leistung auf AC → adapterIn 0, Fehler sichtbar")
    func unknownAdapterPower() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: nil, systemW: 10, batteryW: 0, adapterLossW: nil
        )
        #expect(flows.adapterInW == 0)
        #expect(flows.devicesW == 0)
        #expect(near(flows.balanceErrorW, -10))
    }

    @Test("Negative Eingaben werden geklemmt")
    func negativeInputsClamped() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: -3, systemW: -5, batteryW: 0, adapterLossW: -1
        )
        #expect(flows.adapterInW == 0)
        #expect(flows.systemW == 0)
        #expect(flows.adapterLossW == 0)
        #expect(flows.devicesW == 0)
    }

    @Test("Idle-Hold: kleines Geräte-Residuum")
    func idleHoldResidual() {
        let flows = SnapshotBuilder.deriveFlows(
            onAC: true, adapterInW: 6.1, systemW: 5.9, batteryW: 0, adapterLossW: 0.4
        )
        #expect(near(flows.devicesW, 0.2, 1e-6))
    }
}
