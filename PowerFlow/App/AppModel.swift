import AppKit
import Foundation
import Observation

/// Main-actor view model: consumes the monitor stream, owns settings, handles wake.
@MainActor @Observable
final class AppModel {
    private(set) var snapshot: PowerSnapshot?
    let settings: SettingsStore

    private let monitor: PowerMonitor
    private var streamTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?

    init(settings: SettingsStore = SettingsStore()) {
        self.settings = settings
        // The closure runs on the monitor's executor — read defaults directly.
        self.monitor = PowerMonitor(interval: {
            UserDefaults.standard.object(forKey: SettingsStore.updateIntervalKey) as? Double
                ?? PowerMonitor.defaultInterval
        })
        startStreaming()
        observeWake()
    }

    private func startStreaming() {
        streamTask?.cancel()
        streamTask = Task { [monitor] in
            for await snapshot in await monitor.stream() {
                self.snapshot = snapshot
            }
        }
    }

    /// Restarts the stream so a shorter interval takes effect immediately.
    func intervalDidChange() {
        startStreaming()
    }

    /// One immediate poll, e.g. when the popover opens.
    func refreshNow() {
        Task { [monitor] in
            self.snapshot = await monitor.snapshot()
        }
    }

    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [monitor] _ in
            Task { await monitor.noteWake() }
        }
    }

    /// Text for the menu bar in live-watts mode; nil shows the SF symbol instead.
    var menuBarText: String? {
        Self.menuBarText(
            snapshot: snapshot,
            display: settings.menuBarDisplay,
            metric: settings.liveWattsMetric
        )
    }

    /// Pure mapping, separated for testability.
    static func menuBarText(
        snapshot: PowerSnapshot?,
        display: MenuBarDisplayMode,
        metric: LiveWattsMetric
    ) -> String? {
        guard display == .liveWatts, let snapshot, snapshot.isValid else { return nil }
        switch metric {
        case .systemPower:
            guard let watts = snapshot.systemPowerW else { return nil }
            return Formatters.menuBarWatts(watts, signed: false)
        case .batteryNet:
            return Formatters.menuBarWatts(snapshot.batteryPowerW, signed: true)
        }
    }
}
