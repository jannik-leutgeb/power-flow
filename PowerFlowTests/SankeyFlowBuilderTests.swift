import Foundation
import Testing
@testable import PowerFlow

@Suite("SankeyFlowBuilder")
struct SankeyFlowBuilderTests {
    @Test("Laden: ein Band je Senke, Werte 1:1")
    func charging() {
        var flows = PowerFlows()
        flows.adapterInW = 60
        flows.systemW = 20
        flows.batteryInW = 35
        flows.devicesW = 5
        let map = SankeyFlowBuilder.flows(from: flows, devicesVisible: true)

        #expect(map.count == 3)
        #expect(near(map[SankeyFlowKey(from: .adapter, to: .system)] ?? -1, 20))
        #expect(near(map[SankeyFlowKey(from: .adapter, to: .battery)] ?? -1, 35))
        #expect(near(map[SankeyFlowKey(from: .adapter, to: .devices)] ?? -1, 5))
    }

    @Test("Geräte-Sichtbarkeit steuert das Geräte-Band")
    func devicesVisibility() {
        var flows = PowerFlows()
        flows.adapterInW = 60
        flows.systemW = 20
        flows.devicesW = 5
        let hidden = SankeyFlowBuilder.flows(from: flows, devicesVisible: false)
        #expect(hidden[SankeyFlowKey(from: .adapter, to: .devices)] == nil)
        #expect(hidden[SankeyFlowKey(from: .adapter, to: .system)] != nil)
    }

    @Test("Entladen: Akku ist Quelle")
    func discharging() {
        var flows = PowerFlows()
        flows.batteryOutW = 15.5
        flows.systemW = 12
        flows.devicesW = 3.5
        let map = SankeyFlowBuilder.flows(from: flows, devicesVisible: true)

        #expect(map.count == 2)
        #expect(near(map[SankeyFlowKey(from: .battery, to: .system)] ?? -1, 12))
        #expect(near(map[SankeyFlowKey(from: .battery, to: .devices)] ?? -1, 3.5))
        #expect(map.keys.allSatisfy { $0.from == .battery })
    }

    @Test("Zwei Quellen: proportionale Zuteilung, Summen konsistent")
    func dualSourceProportional() {
        var flows = PowerFlows()
        flows.adapterInW = 15
        flows.batteryOutW = 6
        flows.systemW = 20
        flows.devicesW = 1
        let map = SankeyFlowBuilder.flows(from: flows, devicesVisible: true)

        #expect(map.count == 4)
        // Jede Senke bekommt in Summe exakt ihren Wert.
        let systemSum = map.filter { $0.key.to == .system }.values.reduce(0, +)
        let devicesSum = map.filter { $0.key.to == .devices }.values.reduce(0, +)
        #expect(near(systemSum, 20))
        #expect(near(devicesSum, 1))
        // Quellen teilen proportional (15:6).
        let adapterShare = map[SankeyFlowKey(from: .adapter, to: .system)] ?? -1
        #expect(near(adapterShare, 20 * 15.0 / 21.0))
    }

    @Test("Flüsse unter der Schwelle entfallen")
    func thresholding() {
        var flows = PowerFlows()
        flows.adapterInW = 0.04   // < minFlowW
        flows.systemW = 10
        #expect(SankeyFlowBuilder.flows(from: flows, devicesVisible: true).isEmpty)

        flows.adapterInW = 10
        flows.systemW = 0.04
        #expect(SankeyFlowBuilder.flows(from: flows, devicesVisible: true).isEmpty)
    }

    @Test("Kein Selbst-Band Akku→Akku")
    func noSelfFlow() {
        var flows = PowerFlows()
        flows.batteryOutW = 5
        flows.batteryInW = 5
        flows.systemW = 3
        let map = SankeyFlowBuilder.flows(from: flows, devicesVisible: true)
        #expect(map[SankeyFlowKey(from: .battery, to: .battery)] == nil)
        #expect(map[SankeyFlowKey(from: .battery, to: .system)] != nil)
    }

    @Test("Leere Flows → leere Map")
    func empty() {
        #expect(SankeyFlowBuilder.flows(from: PowerFlows(), devicesVisible: true).isEmpty)
    }
}
