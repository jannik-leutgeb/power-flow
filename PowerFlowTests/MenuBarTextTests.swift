import Foundation
import Testing
@testable import PowerFlow

@MainActor
@Suite("AppModel.menuBarText — Modus & Metrik")
struct MenuBarTextTests {
    private var snapshot: PowerSnapshot {
        var snapshot = PowerSnapshot()
        snapshot.systemPowerW = 12.4
        snapshot.batteryPowerW = -8.2
        return snapshot
    }

    @Test("Symbol-Modus zeigt keinen Text")
    func symbolMode() {
        #expect(AppModel.menuBarText(snapshot: snapshot, display: .symbol, metric: .systemPower) == nil)
    }

    @Test("Live-Watt ohne Snapshot oder ohne Systemwert → nil")
    func missingData() {
        #expect(AppModel.menuBarText(snapshot: nil, display: .liveWatts, metric: .systemPower) == nil)
        var withoutSystem = snapshot
        withoutSystem.systemPowerW = nil
        #expect(AppModel.menuBarText(snapshot: withoutSystem, display: .liveWatts, metric: .systemPower) == nil)
    }

    @Test("Wake-Fenster unterdrückt den Text (Symbol-Fallback)")
    func invalidSnapshot() {
        var invalid = snapshot
        invalid.isValid = false
        #expect(AppModel.menuBarText(snapshot: invalid, display: .liveWatts, metric: .systemPower) == nil)
    }

    @Test("Systemleistung: kompakter Watt-Text")
    func systemPowerMetric() {
        let text = AppModel.menuBarText(snapshot: snapshot, display: .liveWatts, metric: .systemPower)
        #expect(text?.contains("W") == true)
        #expect(text?.contains("12") == true)
    }

    @Test("Netto-Akkuleistung: mit Vorzeichen")
    func batteryNetMetric() {
        let discharge = AppModel.menuBarText(snapshot: snapshot, display: .liveWatts, metric: .batteryNet)
        #expect(discharge?.contains("8") == true)
        #expect(discharge?.contains("-") == true || discharge?.contains("−") == true)

        var charging = snapshot
        charging.batteryPowerW = 58.4
        let text = AppModel.menuBarText(snapshot: charging, display: .liveWatts, metric: .batteryNet)
        #expect(text?.contains("+") == true)
    }
}
