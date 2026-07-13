import Foundation
import Testing
@testable import PowerFlow

@Suite("Formatters — System-Locale, keine Hardcodings")
struct FormattersTests {
    private let enUS = Locale(identifier: "en_US")
    private let deDE = Locale(identifier: "de_DE")

    @Test("Watt: Nachkommastellen & Locale")
    func watts() {
        #expect(normalized(Formatters.watts(12.34, locale: enUS)) == "12.3 W")
        #expect(normalized(Formatters.watts(12.34, digits: 0, locale: enUS)) == "12 W")
        #expect(normalized(Formatters.watts(12.34, locale: deDE)).contains("12,3"))
        #expect(normalized(Formatters.watts(12.34, locale: deDE)).contains("W"))
    }

    @Test("Watt signiert: Plus nur bei ≠ 0")
    func wattsSigned() {
        #expect(normalized(Formatters.wattsSigned(5, locale: enUS)) == "+5.0 W")
        #expect(normalized(Formatters.wattsSigned(-5, locale: enUS)) == "-5.0 W")
        #expect(!normalized(Formatters.wattsSigned(0, locale: enUS)).contains("+"))
    }

    @Test("Menüleiste: kompakt, gerundet, signiert")
    func menuBar() {
        #expect(normalized(Formatters.menuBarWatts(12.4, signed: false, locale: enUS)) == "12W")
        #expect(normalized(Formatters.menuBarWatts(58.4, signed: true, locale: enUS)) == "+58W")
        #expect(normalized(Formatters.menuBarWatts(-12.4, signed: true, locale: enUS)) == "-12W")
        #expect(normalized(Formatters.menuBarWatts(9.7, signed: false, locale: deDE)).contains("W"))
        #expect(normalized(Formatters.menuBarWatts(9.7, signed: false, locale: deDE)).contains("10"))
    }

    @Test("Spannung / Strom")
    func voltsAndAmps() {
        #expect(normalized(Formatters.volts(12.371, locale: enUS)) == "12.37 V")
        #expect(normalized(Formatters.amps(1.456, locale: enUS)) == "+1.46 A")
        #expect(normalized(Formatters.amps(-0.033, locale: enUS)) == "-0.03 A")
    }

    @Test("Temperatur")
    func temperature() {
        #expect(normalized(Formatters.celsius(30.56, locale: enUS)).contains("30.6"))
        #expect(normalized(Formatters.celsius(30.56, locale: deDE)).contains("30,6"))
    }

    @Test("Kapazität mit Tausendergruppierung")
    func capacity() {
        #expect(normalized(Formatters.milliampereHours(4177, locale: enUS)) == "4,177 mAh")
        #expect(normalized(Formatters.milliampereHours(4177, locale: deDE)) == "4.177 mAh")
    }

    @Test("Prozent")
    func percent() {
        #expect(normalized(Formatters.percent(80, locale: enUS)) == "80%")
        #expect(normalized(Formatters.percent(91.54, digits: 1, locale: enUS)) == "91.5%")
        #expect(normalized(Formatters.percent(91.54, digits: 1, locale: deDE)).contains("91,5"))
    }

    @Test("Restzeit in Stunden/Minuten")
    func minutes() {
        #expect(normalized(Formatters.minutes(84, locale: enUS)) == "1h 24m")
        #expect(normalized(Formatters.minutes(45, locale: enUS)) == "45m")
    }

    @Test("Intervall-Sekunden")
    func seconds() {
        let half = normalized(Formatters.seconds(0.5, locale: enUS))
        let one = normalized(Formatters.seconds(1, locale: enUS))
        #expect(half.contains("0.5"))
        #expect(one.contains("1"))
        #expect(half.lowercased().contains("s"))
        #expect(normalized(Formatters.seconds(0.5, locale: deDE)).contains("0,5"))
    }
}
