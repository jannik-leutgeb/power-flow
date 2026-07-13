import Foundation

/// Locale-aware formatting for all displayed values. Defaults to the system
/// locale (no hardcoded language); tests inject fixed locales.
enum Formatters {
    static func watts(_ value: Double, digits: Int = 1, locale: Locale = .current) -> String {
        Measurement<UnitPower>(value: value, unit: .watts).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(digits)))
            .locale(locale)
        )
    }

    static func wattsSigned(_ value: Double, digits: Int = 1, locale: Locale = .current) -> String {
        Measurement<UnitPower>(value: value, unit: .watts).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(digits))
                             .sign(strategy: .always(includingZero: false)))
            .locale(locale)
        )
    }

    /// Compact form for the menu bar ("12W", "+58W").
    static func menuBarWatts(_ value: Double, signed: Bool, locale: Locale = .current) -> String {
        let number: FloatingPointFormatStyle<Double> = signed
            ? .number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))
            : .number.precision(.fractionLength(0))
        return Measurement<UnitPower>(value: value, unit: .watts).formatted(
            .measurement(width: .narrow, usage: .asProvided, numberFormatStyle: number)
                .locale(locale)
        )
    }

    static func volts(_ value: Double, locale: Locale = .current) -> String {
        Measurement<UnitElectricPotentialDifference>(value: value, unit: .volts).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(2)))
            .locale(locale)
        )
    }

    static func amps(_ value: Double, locale: Locale = .current) -> String {
        Measurement<UnitElectricCurrent>(value: value, unit: .amperes).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(2))
                             .sign(strategy: .always(includingZero: false)))
            .locale(locale)
        )
    }

    static func celsius(_ value: Double, locale: Locale = .current) -> String {
        Measurement<UnitTemperature>(value: value, unit: .celsius).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(1)))
            .locale(locale)
        )
    }

    static func milliampereHours(_ value: Int, locale: Locale = .current) -> String {
        Measurement<UnitElectricCharge>(value: Double(value), unit: .milliampereHours).formatted(
            .measurement(width: .abbreviated, usage: .asProvided,
                         numberFormatStyle: .number.precision(.fractionLength(0)))
            .locale(locale)
        )
    }

    static func percent(_ value: Double, digits: Int = 0, locale: Locale = .current) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(digits)).locale(locale))
    }

    static func minutes(_ minutes: Int, locale: Locale = .current) -> String {
        Duration.seconds(minutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(locale)
        )
    }

    static func seconds(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let fractionDigits = seconds.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 1
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: fractionDigits))
                .locale(locale)
        )
    }
}
