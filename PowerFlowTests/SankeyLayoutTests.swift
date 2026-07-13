import Foundation
import Testing
@testable import PowerFlow

@Suite("SankeyLayout — Geometrie (Knoten als Flow-Blöcke)")
struct SankeyLayoutTests {
    private let size = CGSize(width: 348, height: 208)

    private var chargingMap: SankeyFlowMap {
        var flows = PowerFlows()
        flows.adapterInW = 62
        flows.systemW = 18
        flows.batteryInW = 35
        flows.devicesW = 9
        return SankeyFlowBuilder.flows(from: flows, devicesVisible: true)
    }

    private var dischargingMap: SankeyFlowMap {
        var flows = PowerFlows()
        flows.batteryOutW = 15.5
        flows.systemW = 12
        flows.devicesW = 3.5
        return SankeyFlowBuilder.flows(from: flows, devicesVisible: true)
    }

    private func blockRects(_ layout: SankeyLayout) -> [String: CGRect] {
        Dictionary(uniqueKeysWithValues: layout.nodes.map { ($0.id, $0.blockRect) })
    }

    @Test("Laden: Netzteil links, System/Akku/Geräte rechts")
    func chargingSides() {
        let layout = SankeyLayout(flows: chargingMap, size: size)
        let sides = Dictionary(uniqueKeysWithValues: layout.nodes.map { ($0.id, $0.side) })
        #expect(sides["adapter-left"] == .left)
        #expect(sides["system-right"] == .right)
        #expect(sides["battery-right"] == .right)
        #expect(sides["devices-right"] == .right)
        #expect(layout.nodes.count == 4)
        #expect(layout.bands.count == 3)
    }

    @Test("Entladen: Akku wechselt auf die linke Seite")
    func dischargingSides() {
        let layout = SankeyLayout(flows: dischargingMap, size: size)
        #expect(layout.nodes.contains { $0.node == .battery && $0.side == .left })
        #expect(!layout.nodes.contains { $0.node == .battery && $0.side == .right })
        #expect(layout.bands.count == 2)
    }

    @Test("Bänder docken bündig an den Blockkanten an")
    func bandsAttachFlushToBlocks() {
        let layout = SankeyLayout(flows: chargingMap, size: size)
        let rects = blockRects(layout)
        for band in layout.bands {
            let fromBlock = rects["\(band.key.from)-\(SankeyLayout.Side.left)"]
            let toBlock = rects["\(band.key.to)-\(SankeyLayout.Side.right)"]
            #expect(fromBlock != nil && toBlock != nil)
            guard let fromBlock, let toBlock else { continue }
            // Horizontal flush an der Innenkante.
            #expect(abs(band.path.boundingRect.minX - fromBlock.maxX) < 0.5)
            #expect(abs(band.path.boundingRect.maxX - toBlock.minX) < 0.5)
            // Vertikal innerhalb des Blocks (keine Überstände).
            #expect(band.startY >= fromBlock.minY - 0.5)
            #expect(band.startY + band.thickness <= fromBlock.maxY + 0.5)
            #expect(band.endY >= toBlock.minY - 0.5)
            #expect(band.endY + band.thickness <= toBlock.maxY + 0.5)
        }
    }

    @Test("Blockhöhe = max(Bandsumme, Mindesthöhe)")
    func blockHeights() {
        let layout = SankeyLayout(flows: chargingMap, size: size)
        for node in layout.nodes {
            let bandSum = layout.bands
                .filter { node.side == .left ? $0.key.from == node.node : $0.key.to == node.node }
                .map(\.thickness)
                .reduce(0, +)
            let expected = max(bandSum, SankeyLayout.minNodeHeight)
            #expect(abs(node.blockRect.height - expected) < 0.5, "Knoten \(node.id)")
        }
    }

    @Test("Banddicken proportional zu Watt")
    func proportionalThickness() {
        let layout = SankeyLayout(flows: chargingMap, size: size)
        let system = layout.bands.first { $0.key.to == .system }
        let battery = layout.bands.first { $0.key.to == .battery }
        let ratio = (system?.thickness ?? 0) / (battery?.thickness ?? 1)
        #expect(near(Double(ratio), 18.0 / 35.0, 0.01))
    }

    @Test("Nahe-Null-Fluss: Mindestbanddicke, Block auf Mindesthöhe, Band zentriert")
    func minimumBandThickness() {
        let map: SankeyFlowMap = [
            SankeyFlowKey(from: .adapter, to: .system): 100,
            SankeyFlowKey(from: .adapter, to: .devices): 0.06,
        ]
        let layout = SankeyLayout(flows: map, size: size)
        let tiny = layout.bands.first { $0.key.to == .devices }
        #expect(tiny?.thickness == 5)

        let devicesBlock = layout.nodes.first { $0.id == "devices-right" }?.blockRect
        #expect(devicesBlock?.height == SankeyLayout.minNodeHeight)
        // Band sitzt mittig auf der Blockkante.
        if let block = devicesBlock, let band = tiny {
            let centeredTop = block.minY + (block.height - band.thickness) / 2
            #expect(abs(band.endY - centeredTop) < 0.5)
        }
    }

    @Test("Bänder bleiben innerhalb des Canvas")
    func bandsStayInBounds() {
        for map in [chargingMap, dischargingMap] {
            let layout = SankeyLayout(flows: map, size: size)
            for band in layout.bands {
                let bounds = band.path.boundingRect
                #expect(bounds.minY >= -0.5)
                #expect(bounds.maxY <= size.height + 0.5)
            }
        }
    }

    @Test("Blöcke einer Spalte überlappen nicht")
    func blocksDoNotOverlap() {
        let layout = SankeyLayout(flows: chargingMap, size: size)
        for side in [SankeyLayout.Side.left, .right] {
            let rects = layout.nodes.filter { $0.side == side }
                .map(\.blockRect)
                .sorted { $0.minY < $1.minY }
            for pair in zip(rects, rects.dropFirst()) {
                #expect(pair.1.minY >= pair.0.maxY - 0.5)
            }
        }
    }

    @Test("Voller Akku am Netzteil: kein 0-W-Akku-Knoten")
    func idleBatteryHidden() {
        var flows = PowerFlows()
        flows.adapterInW = 10
        flows.systemW = 9.5
        let map = SankeyFlowBuilder.flows(from: flows, devicesVisible: false)
        let layout = SankeyLayout(flows: map, size: size)
        #expect(!layout.nodes.contains { $0.node == .battery })
        #expect(layout.nodes.count == 2)
        #expect(layout.bands.count == 1)
    }

    @Test("Leere Flows → leeres Layout")
    func emptyFlows() {
        let empty = SankeyLayout(flows: [:], size: size)
        #expect(empty.nodes.isEmpty)
        #expect(empty.bands.isEmpty)
    }

    @Test("Degenerierte Größe crasht nicht")
    func degenerateSize() {
        let layout = SankeyLayout(flows: chargingMap, size: .zero)
        #expect(layout.nodes.isEmpty)
        #expect(layout.bands.isEmpty)
    }
}
