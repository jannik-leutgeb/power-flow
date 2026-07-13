import AppKit
import Foundation
import SwiftUI

/// Headless verification mode (Phase 1 acceptance):
/// `PowerFlow --cli [--samples N] [--interval S] [--raw] [--render DIR]`
enum PowerCLI {
    static func run() async {
        let arguments = CommandLine.arguments
        let samples = int(after: "--samples", in: arguments) ?? 5
        let interval = double(after: "--interval", in: arguments) ?? 1.0
        let monitor = PowerMonitor(interval: { interval })

        if arguments.contains("--selftest") {
            exit(selfTest() ? 0 : 1)
        }

        if let renderDirectory = value(after: "--render", in: arguments) {
            await renderTestImages(to: renderDirectory, monitor: monitor)
            return
        }

        if arguments.contains("--raw") {
            print(await monitor.diagnosticsText())
            print("")
        }

        print("PowerFlow CLI — \(samples) samples @ \(String(format: "%.2f", interval))s")
        var count = 0
        for await snapshot in await monitor.stream() {
            print(line(for: snapshot))
            count += 1
            if count >= samples { break }
        }
    }

    private static func line(for snapshot: PowerSnapshot) -> String {
        let flows = snapshot.flows
        let time = snapshot.timestamp.formatted(date: .omitted, time: .standard)
        let source = snapshot.powerSource == .ac ? "AC  " : "BATT"
        let percent = snapshot.chargePercent.map { String(format: "%3d%%", $0) } ?? "  --"
        let state = snapshot.chargeState.rawValue + (snapshot.chargingOnHold ? "(hold)" : "")

        var parts: [String] = []
        parts.append("[\(time)] \(source) \(percent) \(state.padding(toLength: 18, withPad: " ", startingAt: 0))")
        parts.append(String(format: "adapter %6.2fW%@", flows.adapterInW, adapterSpec(snapshot)))
        parts.append(String(format: "system %6.2fW", flows.systemW))
        parts.append(String(
            format: "battery %+7.2fW (%5.2fV, %+6.3fA)",
            snapshot.batteryPowerW, snapshot.batteryVoltage ?? 0, snapshot.batteryCurrent ?? 0
        ))
        parts.append(String(format: "devices %5.2fW", flows.devicesW))
        parts.append(String(format: "loss %4.2fW", flows.adapterLossW))
        parts.append(String(format: "Δ %+5.2fW", flows.balanceErrorW))
        parts.append(healthSummary(snapshot))
        parts.append(timeSummary(snapshot))
        parts.append(snapshot.isValid ? "valid" : "INVALID(wake)")
        return parts.joined(separator: " | ")
    }

    private static func adapterSpec(_ snapshot: PowerSnapshot) -> String {
        guard let adapter = snapshot.adapter else { return "" }
        let negotiated = adapter.negotiatedWatts.map { String(format: "%.0f", $0) } ?? "?"
        let maximum = adapter.maximumWatts.map { String(format: "%.0f", $0) } ?? "?"
        return " (neg \(negotiated)W/max \(maximum)W)"
    }

    private static func healthSummary(_ snapshot: PowerSnapshot) -> String {
        let health = snapshot.health
        let percent = health.healthPercent.map { String(format: "%.1f%%", $0) } ?? "?"
        let capacity = "\(health.maxCapacitymAh.map(String.init) ?? "?")/\(health.designCapacitymAh.map(String.init) ?? "?")mAh"
        let cycles = health.cycleCount.map(String.init) ?? "?"
        let temperature = health.temperatureC.map { String(format: "%.1f°C", $0) } ?? "?"
        return "health \(percent) \(capacity) \(cycles)cyc \(temperature)"
    }

    private static func timeSummary(_ snapshot: PowerSnapshot) -> String {
        switch snapshot.timeRemaining {
        case .toFull(let minutes): return String(format: "full in %d:%02d", minutes / 60, minutes % 60)
        case .toEmpty(let minutes): return String(format: "empty in %d:%02d", minutes / 60, minutes % 60)
        case .calculating: return "time: calculating"
        case nil: return "time: –"
        }
    }

    /// Offscreen renders of the Sankey view (live + synthetic charge/discharge),
    /// for visual verification without clicking the menu bar.
    @MainActor
    private static func renderTestImages(to directory: String, monitor: PowerMonitor) async {
        let live = await monitor.snapshot()
        let scenarios: [(String, PowerSnapshot)] = [
            ("live", live),
            ("charging", syntheticSnapshot(adapterW: 62, systemW: 18, batteryW: 35, percent: 45)),
            ("discharging", syntheticSnapshot(adapterW: nil, systemW: 12, batteryW: -15.5, percent: 63)),
        ]
        let directoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        for (name, snapshot) in scenarios {
            let view = SankeyView(snapshot: snapshot, interval: 1)
                .environment(\.flatRendering, true)
                .frame(width: 348, height: 208)
                .padding(10)
                .background(Color(white: 0.92))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:])
            else {
                print("render FAILED: \(name)")
                continue
            }
            let url = directoryURL.appendingPathComponent("sankey-\(name).png")
            do {
                try png.write(to: url)
                print("rendered \(url.path)")
            } catch {
                print("render write FAILED: \(name) — \(error)")
            }
        }
    }

    private static func syntheticSnapshot(
        adapterW: Double?, systemW: Double, batteryW: Double, percent: Int
    ) -> PowerSnapshot {
        var snapshot = PowerSnapshot()
        snapshot.powerSource = adapterW != nil ? .ac : .battery
        snapshot.chargePercent = percent
        snapshot.batteryPowerW = batteryW
        snapshot.batteryVoltage = 12.4
        snapshot.batteryCurrent = batteryW / 12.4
        snapshot.systemPowerW = systemW
        snapshot.adapterPowerW = adapterW
        if let adapterW {
            var adapter = AdapterInfo()
            adapter.negotiatedWatts = (adapterW + 8).rounded()
            adapter.maximumWatts = 96
            snapshot.adapter = adapter
        }
        snapshot.chargeState = batteryW > 0.25 ? .charging : (batteryW < -0.25 ? .discharging : .notCharging)
        snapshot.flows = SnapshotBuilder.deriveFlows(
            onAC: adapterW != nil, adapterInW: adapterW,
            systemW: systemW, batteryW: batteryW, adapterLossW: 1.2
        )
        snapshot.batteryIsSource = batteryW < -0.25
        return snapshot
    }

    /// Synthetic scenarios for the derivation logic — covers cases that cannot be
    /// provoked on the live machine (unplugging, side flip, µA firmware, …).
    private static func selfTest() -> Bool {
        var allPassed = true
        func check(_ name: String, _ passed: Bool) {
            print(passed ? "  ✓ \(name)" : "  ✗ FAILED \(name)")
            allPassed = allPassed && passed
        }
        func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.001) -> Bool { abs(a - b) < tolerance }

        print("Self-test: flow derivation")
        // Charging: 60W adapter = 20W system + 35W charge + 5W devices.
        var flows = SnapshotBuilder.deriveFlows(onAC: true, adapterInW: 60, systemW: 20, batteryW: 35, adapterLossW: 1)
        check("charging: devices = residual (5W)", near(flows.devicesW, 5) && near(flows.balanceErrorW, 0))
        check("charging: battery on consumer side", flows.batteryInW == 35 && flows.batteryOutW == 0)

        // Discharging on battery: 18W battery = 15W system + 3W devices.
        flows = SnapshotBuilder.deriveFlows(onAC: false, adapterInW: nil, systemW: 15, batteryW: -18, adapterLossW: nil)
        check("discharging: devices = residual (3W)", near(flows.devicesW, 3) && flows.adapterInW == 0)
        check("discharging: battery on source side", flows.batteryOutW == 18 && flows.batteryInW == 0)

        // Weak adapter, battery assists: 15W adapter + 6W battery = 20W system + 1W devices.
        flows = SnapshotBuilder.deriveFlows(onAC: true, adapterInW: 15, systemW: 20, batteryW: -6, adapterLossW: nil)
        check("assist: adapter and battery both sources", near(flows.devicesW, 1) && flows.batteryOutW == 6)

        // Idle hold: nothing flows into the battery, tiny residual.
        flows = SnapshotBuilder.deriveFlows(onAC: true, adapterInW: 6.1, systemW: 5.9, batteryW: 0, adapterLossW: 0.4)
        check("idle hold: small devices residual", near(flows.devicesW, 0.2))

        // Under-measured sources surface as negative balance error, never negative devices.
        flows = SnapshotBuilder.deriveFlows(onAC: true, adapterInW: 10, systemW: 14, batteryW: 0, adapterLossW: nil)
        check("negative residual clamps to Δ", flows.devicesW == 0 && near(flows.balanceErrorW, -4))

        print("Self-test: builder state mapping")
        var reading = SmartBatteryReading()
        reading.externalConnected = true
        reading.isCharging = true
        reading.voltageMilliV = 12000
        reading.amperageMilliA = 2500          // +2.5A -> 30W charge
        var snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        check("charging: state + sign (+30W)", snapshot.chargeState == .charging && near(snapshot.batteryPowerW, 30))
        check("charging: battery not source", !snapshot.batteryIsSource)

        reading.externalConnected = false
        reading.isCharging = false
        reading.amperageMilliA = -1500         // -1.5A -> -18W discharge
        snapshot = SnapshotBuilder.build(battery: reading, ioPS: IOPSSummary(), smc: nil)
        check("discharging: state + sign (-18W)", snapshot.chargeState == .discharging && near(snapshot.batteryPowerW, -18))
        check("discharging: battery is source (side flip)", snapshot.batteryIsSource)
        check("discharging: no adapter in snapshot", snapshot.adapterPowerW == nil && snapshot.flows.adapterInW == 0)

        print("Self-test: parser")
        let wrapped = SmartBatteryReader.parse(["Amperage": NSNumber(value: UInt32(4294966593))])
        check("UInt32 two's-complement wrap (-703mA)", wrapped.amperageMilliA == -703)
        let microAmps = SmartBatteryReader.parse(["Amperage": NSNumber(value: -1_200_000)])
        check("µA firmware normalized to mA (-1200mA)", microAmps.amperageMilliA == -1200)
        let wake = SnapshotBuilder.build(
            battery: SmartBatteryReading(), ioPS: IOPSSummary(), smc: nil,
            invalidUntil: Date().addingTimeInterval(10)
        )
        check("wake window marks snapshot invalid", !wake.isValid)

        print(allPassed ? "SELF-TEST PASSED" : "SELF-TEST FAILED")
        return allPassed
    }

    private static func int(after flag: String, in arguments: [String]) -> Int? {
        value(after: flag, in: arguments).flatMap(Int.init)
    }

    private static func double(after flag: String, in arguments: [String]) -> Double? {
        value(after: flag, in: arguments).flatMap(Double.init)
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
