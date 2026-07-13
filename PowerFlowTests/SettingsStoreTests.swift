import Foundation
import Testing
@testable import PowerFlow

@MainActor
@Suite("SettingsStore — Persistenz")
struct SettingsStoreTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "PowerFlowTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    @Test("Frische Defaults: dokumentierte Startwerte")
    func freshDefaults() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.updateInterval == 1.0)
        #expect(store.menuBarDisplay == .symbol)
        #expect(store.liveWattsMetric == .systemPower)
        #expect(store.showChargeGroup && store.showPowerGroup && store.showHealthGroup)
    }

    @Test("Änderungen überleben eine neue Instanz (Neustart-Simulation)")
    func persistenceRoundtrip() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = SettingsStore(defaults: defaults)
        store.updateInterval = 2.0
        store.menuBarDisplay = .liveWatts
        store.liveWattsMetric = .batteryNet
        store.showChargeGroup = false
        store.showHealthGroup = false

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.updateInterval == 2.0)
        #expect(reloaded.menuBarDisplay == .liveWatts)
        #expect(reloaded.liveWattsMetric == .batteryNet)
        #expect(reloaded.showChargeGroup == false)
        #expect(reloaded.showPowerGroup == true)
        #expect(reloaded.showHealthGroup == false)
    }

    @Test("Intervall-Key ist für den Monitor direkt lesbar")
    func monitorKeyVisible() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = SettingsStore(defaults: defaults)
        store.updateInterval = 5.0
        #expect(defaults.object(forKey: SettingsStore.updateIntervalKey) as? Double == 5.0)
    }

    @Test("Kaputte Rohwerte fallen auf Defaults zurück")
    func invalidRawValues() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        defaults.set("kaputt", forKey: "menuBarDisplay")
        defaults.set("kaputt", forKey: "liveWattsMetric")
        let store = SettingsStore(defaults: defaults)
        #expect(store.menuBarDisplay == .symbol)
        #expect(store.liveWattsMetric == .systemPower)
    }
}
