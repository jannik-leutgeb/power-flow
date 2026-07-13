import Foundation
import Testing
@testable import PowerFlow

@Suite("SmartBatteryReader.parse")
struct SmartBatteryParserTests {
    /// Modeled 1:1 after a real `ioreg -rn AppleSmartBattery` dump (M-series, macOS 26.5).
    private var realisticProps: [String: Any] {
        [
            "ExternalConnected": true,
            "IsCharging": false,
            "FullyCharged": false,
            "CurrentCapacity": 80,
            "Voltage": 12391,
            "Amperage": 0,
            "InstantAmperage": 0,
            "DesignCapacity": 4563,
            "NominalChargeCapacity": 4177,
            "AppleRawMaxCapacity": 4050,
            "AppleRawCurrentCapacity": 3125,
            "CycleCount": 169,
            "DesignCycleCount9C": 1000,
            "Temperature": 3056,
            "VirtualTemperature": 3239,
            "PermanentFailureStatus": 0,
            "UpdateTime": 1783022962,
            "ChargerData": [
                "NotChargingReason": 16777216,
                "ChargingVoltage": 4183,
                "ChargingCurrent": 0,
            ],
            "BatteryData": ["AdapterPower": 5.984051704406738],
            "AdapterDetails": [
                "Watts": 15,
                "AdapterVoltage": 5000,
                "Current": 3000,
                "IsWireless": false,
                "UsbHvcMenu": [["Index": 0, "MaxVoltage": 5000, "MaxCurrent": 3000]],
            ],
            "PowerTelemetryData": [
                "SystemPowerIn": 5984,
                "SystemLoad": 5984,
                "BatteryPower": 0,
                "AdapterEfficiencyLoss": 414,
                "SystemVoltageIn": 4939,
                "SystemCurrentIn": 1211,
            ],
        ]
    }

    @Test("Realistischer Registry-Dump wird vollständig geparst")
    func realisticDump() {
        let reading = SmartBatteryReader.parse(realisticProps)

        #expect(reading.externalConnected)
        #expect(reading.isCharging == false)
        #expect(reading.fullyCharged == false)
        #expect(reading.currentCapacityPercent == 80)
        #expect(reading.voltageMilliV == 12391)
        #expect(reading.amperageMilliA == 0)
        #expect(reading.designCapacitymAh == 4563)
        #expect(reading.nominalChargeCapacitymAh == 4177)
        #expect(reading.rawMaxCapacitymAh == 4050)
        #expect(reading.rawCurrentCapacitymAh == 3125)
        #expect(reading.cycleCount == 169)
        #expect(reading.designCycleCount == 1000)
        #expect(near(reading.temperatureC ?? 0, 30.56))
        #expect(near(reading.virtualTemperatureC ?? 0, 32.39))
        #expect(reading.permanentFailureStatus == 0)
        #expect(reading.notChargingReason == 16777216)
        #expect(near(reading.adapterPowerW ?? 0, 5.984051704406738))
        #expect(reading.invalidWakeSeconds == nil)
        #expect(reading.updateTime == Date(timeIntervalSince1970: 1783022962))
    }

    @Test("PowerTelemetryData: mW/mA/mV → W/A/V")
    func telemetryConversion() {
        let telemetry = SmartBatteryReader.parse(realisticProps).telemetry
        #expect(near(telemetry?.systemPowerInW ?? -1, 5.984))
        #expect(near(telemetry?.systemLoadW ?? -1, 5.984))
        #expect(telemetry?.batteryPowerW == 0)
        #expect(near(telemetry?.adapterEfficiencyLossW ?? -1, 0.414))
        #expect(near(telemetry?.systemVoltageInV ?? -1, 4.939))
        #expect(near(telemetry?.systemCurrentInA ?? -1, 1.211))
    }

    @Test("Telemetrie fehlt → nil")
    func missingTelemetry() {
        var props = realisticProps
        props.removeValue(forKey: "PowerTelemetryData")
        #expect(SmartBatteryReader.parse(props).telemetry == nil)
    }

    @Test("Adapter: ausgehandelt vs. maximal aus UsbHvcMenu")
    func adapterParsing() {
        let adapter = SmartBatteryReader.parse(realisticProps).adapter
        #expect(adapter?.negotiatedWatts == 15)
        #expect(adapter?.maximumWatts == 15)
        #expect(adapter?.negotiatedVoltage == 5.0)
        #expect(adapter?.negotiatedCurrent == 3.0)
        #expect(adapter?.isWireless == false)
    }

    @Test("Adapter-Maximum = größtes UsbHvcMenu-Profil")
    func adapterMenuMaximum() {
        var props = realisticProps
        props["AdapterDetails"] = [
            "Watts": 100,
            "UsbHvcMenu": [
                ["Index": 0, "MaxVoltage": 5000, "MaxCurrent": 3000],   // 15 W
                ["Index": 1, "MaxVoltage": 9000, "MaxCurrent": 3000],   // 27 W
                ["Index": 2, "MaxVoltage": 20000, "MaxCurrent": 4700],  // 94 W
            ],
        ]
        let adapter = SmartBatteryReader.parse(props).adapter
        #expect(adapter?.negotiatedWatts == 100)
        #expect(adapter?.maximumWatts == 100)   // max(94, 100)

        props["AdapterDetails"] = [
            "UsbHvcMenu": [["Index": 0, "MaxVoltage": 20000, "MaxCurrent": 4700]],
        ]
        let menuOnly = SmartBatteryReader.parse(props).adapter
        #expect(menuOnly?.negotiatedWatts == nil)
        #expect(near(menuOnly?.maximumWatts ?? 0, 94))
    }

    @Test("Kein Adapter ohne ExternalConnected; leere Details → nil")
    func adapterGating() {
        var props = realisticProps
        props["ExternalConnected"] = false
        #expect(SmartBatteryReader.parse(props).adapter == nil)

        props = realisticProps
        props["AdapterDetails"] = [String: Any]()
        #expect(SmartBatteryReader.parse(props).adapter == nil)

        props["AdapterDetails"] = ["Watts": 0]
        #expect(SmartBatteryReader.parse(props).adapter == nil)
    }

    @Test("Amperage: negativ, 32-Bit-Wrap, 64-Bit-Wrap, µA-Normalisierung")
    func amperageVariants() {
        #expect(SmartBatteryReader.parse(["Amperage": -703]).amperageMilliA == -703)
        #expect(SmartBatteryReader.parse(["Amperage": 703]).amperageMilliA == 703)
        #expect(SmartBatteryReader.parse(["Amperage": NSNumber(value: UInt32(4294966593))]).amperageMilliA == -703)
        #expect(SmartBatteryReader.parse(["Amperage": NSNumber(value: UInt64(18446744073709550913))]).amperageMilliA == -703)
        #expect(SmartBatteryReader.parse(["Amperage": -1_200_000]).amperageMilliA == -1200)
        #expect(SmartBatteryReader.parse(["Amperage": 2_500_000]).amperageMilliA == 2500)
        #expect(SmartBatteryReader.parse([:]).amperageMilliA == nil)
        #expect(SmartBatteryReader.parse(["InstantAmperage": -450]).instantAmperageMilliA == -450)
    }

    @Test("Fehlende Felder → nil/Defaults statt Crash")
    func emptyDict() {
        let reading = SmartBatteryReader.parse([:])
        #expect(reading.externalConnected == false)
        #expect(reading.voltageMilliV == nil)
        #expect(reading.cycleCount == nil)
        #expect(reading.adapter == nil)
        #expect(reading.telemetry == nil)
        #expect(reading.updateTime == nil)
    }
}
