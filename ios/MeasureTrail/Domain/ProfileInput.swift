import Foundation

enum ProfileInput {
    static func heightInMillimeters(_ value: String) -> Int?? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .some(nil) }
        guard let centimeters = DecimalInput.parse(trimmed), (50...300).contains(centimeters) else { return nil }
        let millimeters = rounded(centimeters * 10)
        return (500...3_000).contains(millimeters) ? .some(millimeters) : nil
    }

    static func weightInGrams(_ value: String, unit: String) -> Int?? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .some(nil) }
        guard let weight = DecimalInput.parse(trimmed), weight <= 1_000 else { return nil }
        let grams = rounded(weight * (unit == "jin" ? 500 : 1_000))
        return (10_000...500_000).contains(grams) ? .some(grams) : nil
    }

    static func rounded(_ value: Decimal) -> Int {
        NSDecimalNumber(decimal: value).rounding(accordingToBehavior: NSDecimalNumberHandler(roundingMode: .plain, scale: 0, raiseOnExactness: false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)).intValue
    }

    static func displayHeight(_ millimeters: Int) -> String { (Double(millimeters) / 10).formatted(.number.precision(.fractionLength(1))) }
    static func displayWeight(_ grams: Int, unit: String) -> String { (Double(grams) / (unit == "jin" ? 500 : 1_000)).formatted(.number.precision(.fractionLength(1))) }
}
