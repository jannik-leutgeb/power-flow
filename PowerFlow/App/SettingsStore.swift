import Foundation
import Observation

enum MenuBarDisplayMode: String, CaseIterable, Identifiable {
    case symbol
    case liveWatts
    var id: Self { self }
}

enum LiveWattsMetric: String, CaseIterable, Identifiable {
    /// Current system load in watts (default).
    case systemPower
    /// Signed net battery power, e.g. "+58 W" while charging.
    case batteryNet
    var id: Self { self }
}

/// UserDefaults-backed settings. All persisted keys live here.
@MainActor @Observable
final class SettingsStore {
    /// Also read directly by `PowerMonitor`'s interval closure (off-main).
    nonisolated static let updateIntervalKey = "updateInterval"

    var updateInterval: TimeInterval {
        didSet { defaults.set(updateInterval, forKey: Self.updateIntervalKey) }
    }
    var menuBarDisplay: MenuBarDisplayMode {
        didSet { defaults.set(menuBarDisplay.rawValue, forKey: "menuBarDisplay") }
    }
    var liveWattsMetric: LiveWattsMetric {
        didSet { defaults.set(liveWattsMetric.rawValue, forKey: "liveWattsMetric") }
    }
    var showChargeGroup: Bool {
        didSet { defaults.set(showChargeGroup, forKey: "showChargeGroup") }
    }
    var showPowerGroup: Bool {
        didSet { defaults.set(showPowerGroup, forKey: "showPowerGroup") }
    }
    var showHealthGroup: Bool {
        didSet { defaults.set(showHealthGroup, forKey: "showHealthGroup") }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        updateInterval = defaults.object(forKey: Self.updateIntervalKey) as? Double ?? PowerMonitor.defaultInterval
        menuBarDisplay = defaults.string(forKey: "menuBarDisplay").flatMap(MenuBarDisplayMode.init) ?? .symbol
        liveWattsMetric = defaults.string(forKey: "liveWattsMetric").flatMap(LiveWattsMetric.init) ?? .systemPower
        showChargeGroup = defaults.object(forKey: "showChargeGroup") as? Bool ?? true
        showPowerGroup = defaults.object(forKey: "showPowerGroup") as? Bool ?? true
        showHealthGroup = defaults.object(forKey: "showHealthGroup") as? Bool ?? true
    }
}
