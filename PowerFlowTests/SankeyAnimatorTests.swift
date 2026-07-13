import Foundation
import Testing
@testable import PowerFlow

@Suite("SankeyAnimator — Tween zwischen Snapshots")
struct SankeyAnimatorTests {
    private let key = SankeyFlowKey(from: .adapter, to: .system)
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    @Test("snap zeigt sofort den Zielwert")
    func snapIsImmediate() {
        var animator = SankeyAnimator()
        animator.snap(to: [key: 10])
        #expect(near(animator.displayed(at: t0)[key] ?? -1, 10))
        #expect(near(animator.displayed(at: t0.addingTimeInterval(999))[key] ?? -1, 10))
    }

    @Test("Tween: 0 → Ziel mit Smoothstep")
    func tweenRampsUp() {
        var animator = SankeyAnimator()
        animator.retarget([key: 10], at: t0, duration: 1)

        #expect(animator.displayed(at: t0).isEmpty)   // Startwert 0 wird gefiltert
        let mid = animator.displayed(at: t0.addingTimeInterval(0.5))[key] ?? -1
        #expect(near(mid, 5))                          // smoothstep(0.5) == 0.5
        let quarter = animator.displayed(at: t0.addingTimeInterval(0.25))[key] ?? -1
        #expect(quarter > 0 && quarter < 2.5)          // eased, nicht linear
        #expect(near(animator.displayed(at: t0.addingTimeInterval(1))[key] ?? -1, 10))
    }

    @Test("Verschwindende Bänder tweenen auf 0 und fallen dann raus")
    func tweenRampsDown() {
        var animator = SankeyAnimator()
        animator.snap(to: [key: 10])
        animator.retarget([:], at: t0, duration: 1)
        #expect(near(animator.displayed(at: t0.addingTimeInterval(0.5))[key] ?? -1, 5))
        #expect(animator.displayed(at: t0.addingTimeInterval(1)).isEmpty)
    }

    @Test("Retarget mitten im Tween: kein Sprung")
    func midflightRetargetIsContinuous() {
        var animator = SankeyAnimator()
        animator.retarget([key: 10], at: t0, duration: 1)
        let halfway = t0.addingTimeInterval(0.5)
        let before = animator.displayed(at: halfway)[key] ?? -1

        animator.retarget([key: 0], at: halfway, duration: 1)
        let after = animator.displayed(at: halfway)[key] ?? -1
        #expect(near(before, after))                   // Basis = zuletzt Angezeigtes
        let later = animator.displayed(at: halfway.addingTimeInterval(0.5))[key] ?? 0
        #expect(later < before)
    }

    @Test("Seitenwechsel: alter Key schrumpft, neuer wächst")
    func sideFlipCrossfades() {
        let chargeKey = SankeyFlowKey(from: .adapter, to: .battery)
        let dischargeKey = SankeyFlowKey(from: .battery, to: .system)
        var animator = SankeyAnimator()
        animator.snap(to: [chargeKey: 20])
        animator.retarget([dischargeKey: 12], at: t0, duration: 1)

        let mid = animator.displayed(at: t0.addingTimeInterval(0.5))
        #expect(near(mid[chargeKey] ?? -1, 10))
        #expect(near(mid[dischargeKey] ?? -1, 6))

        let end = animator.displayed(at: t0.addingTimeInterval(1))
        #expect(end[chargeKey] == nil)
        #expect(near(end[dischargeKey] ?? -1, 12))
    }

    @Test("Dauer wird nach unten geklemmt (min 0.12 s)")
    func durationClamp() {
        var animator = SankeyAnimator()
        animator.retarget([key: 10], at: t0, duration: 0.05)
        // Bei ungeklemmter Dauer (0.05 s) wäre nach 0.06 s bereits das Ziel erreicht.
        let value = animator.displayed(at: t0.addingTimeInterval(0.06))[key] ?? -1
        #expect(value < 9.99)
        #expect(near(animator.displayed(at: t0.addingTimeInterval(0.12))[key] ?? -1, 10))
    }
}
