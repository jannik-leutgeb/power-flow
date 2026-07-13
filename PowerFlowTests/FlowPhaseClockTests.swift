import Foundation
import SwiftUI
import Testing
@testable import PowerFlow

@Suite("FlowPhaseClock — kontinuierliche Flow-Animation")
struct FlowPhaseClockTests {
    private let key = SankeyFlowKey(from: .adapter, to: .system)
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let frame = 1.0 / 30

    private func band(watts: Double) -> SankeyLayout.BandLayout {
        SankeyLayout.BandLayout(
            key: key, path: Path(), centerline: Path(), thickness: 10,
            watts: watts, startY: 0, endY: 0
        )
    }

    @Test("Phase ist das Integral der Geschwindigkeit")
    func integratesSpeed() {
        let clock = FlowPhaseClock()
        _ = clock.advance(to: t0, bands: [band(watts: 10)])
        let phase = clock.advance(to: t0.addingTimeInterval(frame), bands: [band(watts: 10)])[key]
        #expect(near(phase ?? -1, FlowPhaseClock.speed(forWatts: 10) * frame, 1e-4))
    }

    @Test("Watt-Änderung (Tween) erzeugt keinen Phasensprung")
    func noJumpOnSpeedChange() {
        let clock = FlowPhaseClock()
        _ = clock.advance(to: t0, bands: [band(watts: 10)])
        let before = clock.advance(to: t0.addingTimeInterval(frame), bands: [band(watts: 10)])[key] ?? 0
        let after = clock.advance(to: t0.addingTimeInterval(2 * frame), bands: [band(watts: 50)])[key] ?? 0
        let delta = after - before
        // Höchstens dt × speed(50) — vorher sprang die Phase um Größenordnungen,
        // weil t × speed mit absoluter Zeit multipliziert wurde.
        #expect(delta > 0)
        #expect(delta <= FlowPhaseClock.speed(forWatts: 50) * frame + 1e-4)
    }

    @Test("Stillstand der Timeline: dt wird geklemmt, kein Aufhol-Sprint")
    func clampsStall() {
        let clock = FlowPhaseClock()
        _ = clock.advance(to: t0, bands: [band(watts: 10)])
        let phase = clock.advance(to: t0.addingTimeInterval(5), bands: [band(watts: 10)])[key]
        #expect(near(phase ?? -1, FlowPhaseClock.speed(forWatts: 10) * 0.1, 1e-4))
    }

    @Test("Rückwärtslaufende Zeit bewegt die Phase nicht")
    func ignoresBackwardsTime() {
        let clock = FlowPhaseClock()
        _ = clock.advance(to: t0, bands: [band(watts: 10)])
        let forward = clock.advance(to: t0.addingTimeInterval(0.05), bands: [band(watts: 10)])[key] ?? -1
        let backward = clock.advance(to: t0, bands: [band(watts: 10)])[key] ?? -2
        #expect(near(forward, backward, 1e-4))
    }

    @Test("Phase bleibt immer im Dash-Periodenfenster")
    func wrapsWithinPeriod() {
        let clock = FlowPhaseClock()
        var time = t0
        _ = clock.advance(to: time, bands: [band(watts: 50)])
        for _ in 0..<300 {
            time.addTimeInterval(0.1)
            let phase = clock.advance(to: time, bands: [band(watts: 50)])[key] ?? -1
            #expect(phase >= 0 && phase < FlowPhaseClock.dashPeriod)
        }
    }

    @Test("Verschwundene Bänder werden aus dem Phasenspeicher entfernt")
    func prunesVanishedBands() {
        let clock = FlowPhaseClock()
        _ = clock.advance(to: t0, bands: [band(watts: 10)])
        _ = clock.advance(to: t0.addingTimeInterval(frame), bands: [band(watts: 10)])
        // Band verschwindet, taucht wieder auf → Phase startet frisch bei dt×speed.
        _ = clock.advance(to: t0.addingTimeInterval(2 * frame), bands: [])
        let phase = clock.advance(to: t0.addingTimeInterval(3 * frame), bands: [band(watts: 10)])[key]
        #expect(near(phase ?? -1, FlowPhaseClock.speed(forWatts: 10) * frame, 1e-4))
    }
}
