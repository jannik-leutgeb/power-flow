import Foundation
import os

/// Polls the IOKit/SMC sources off the main actor and publishes `PowerSnapshot`s.
actor PowerMonitor {
    static let defaultInterval: TimeInterval = 1.0

    private let log = Logger(subsystem: "de.familie-leutgeb.PowerFlow", category: "PowerMonitor")
    private let ioPS = IOPowerSourcesReader()
    private let battery = SmartBatteryReader()
    private let smc = SMCReader()
    private var invalidUntil: Date?

    /// Read every cycle, so interval changes apply without restarting the stream.
    private let interval: @Sendable () -> TimeInterval

    init(interval: @escaping @Sendable () -> TimeInterval = { PowerMonitor.defaultInterval }) {
        self.interval = interval
        if battery == nil { log.warning("AppleSmartBattery not found — running without battery data") }
        if smc == nil { log.info("AppleSMC unavailable — falling back to telemetry only") }
    }

    /// Marks the window after wake in which the battery gauge publishes stale values.
    func noteWake() {
        let seconds = TimeInterval(battery?.read()?.invalidWakeSeconds ?? 30)
        invalidUntil = Date().addingTimeInterval(seconds)
        log.info("Wake detected — snapshots marked invalid for \(seconds, format: .fixed(precision: 0))s")
    }

    func snapshot() -> PowerSnapshot {
        SnapshotBuilder.build(
            battery: battery?.read(),
            ioPS: ioPS.read(),
            smc: smc?.readPower(),
            invalidUntil: invalidUntil
        )
    }

    /// Endless snapshot stream at the configured interval. Terminates on cancellation.
    func stream() -> AsyncStream<PowerSnapshot> {
        AsyncStream { continuation in
            let task = Task { [weak self] in
                while !Task.isCancelled, let self {
                    continuation.yield(await self.snapshot())
                    let wait = await self.currentInterval()
                    try? await Task.sleep(for: .seconds(wait))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func currentInterval() -> TimeInterval {
        min(max(interval(), 0.25), 60)
    }

    /// Raw source values for CLI verification (`--raw`).
    func diagnosticsText() -> String {
        var lines: [String] = []
        lines.append("=== IOPowerSources ===")
        lines.append(String(describing: ioPS.read()))
        lines.append("=== SMC (Apple Silicon rails) ===")
        if let smc {
            let power = smc.readPower()
            lines.append("PSTR (system total) = \(power.systemTotalW.map { String(format: "%.3f W", $0) } ?? "n/a")")
            lines.append("PDTR (DC in)        = \(power.dcInW.map { String(format: "%.3f W", $0) } ?? "n/a")")
            lines.append("PPBR (battery)      = \(power.batteryW.map { String(format: "%.3f W", $0) } ?? "n/a")")
        } else {
            lines.append("AppleSMC connection unavailable")
        }
        lines.append("=== AppleSmartBattery ===")
        if let props = battery?.rawProperties() {
            for key in props.keys.sorted() {
                lines.append("\(key) = \(Self.describe(props[key]))")
            }
        } else {
            lines.append("AppleSmartBattery unavailable")
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ value: Any?, depth: Int = 0) -> String {
        switch value {
        case let data as Data:
            return "<\(data.count) bytes>"
        case let dict as [String: Any]:
            guard depth < 2 else { return "{…}" }
            let inner = dict.keys.sorted()
                .map { "\($0)=\(describe(dict[$0], depth: depth + 1))" }
                .joined(separator: ", ")
            return "{\(inner)}"
        case let array as [Any]:
            guard depth < 2 else { return "[…]" }
            return "[" + array.map { describe($0, depth: depth + 1) }.joined(separator: ", ") + "]"
        case let value?:
            return "\(value)"
        case nil:
            return "nil"
        }
    }
}
