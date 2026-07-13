import Foundation

func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool {
    abs(a - b) < tolerance
}

/// Formatters may emit NBSP/narrow-NBSP between number and unit depending on
/// locale data — normalize for stable comparisons.
func normalized(_ string: String) -> String {
    string
        .replacingOccurrences(of: "\u{00A0}", with: " ")
        .replacingOccurrences(of: "\u{202F}", with: " ")
}
