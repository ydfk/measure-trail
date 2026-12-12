import Foundation

enum BodyMetrics {
    static func bmi(weightG: Int, heightMM: Int?) -> Double? {
        guard weightG > 0, let heightMM, heightMM > 0 else { return nil }
        let meters = Double(heightMM) / 1_000
        return Double(weightG) / 1_000 / (meters * meters)
    }

    static func waistHeightRatio(waistMM: Int?, heightMM: Int?) -> Double? {
        guard let waistMM, waistMM > 0, let heightMM, heightMM > 0 else { return nil }
        return Double(waistMM) / Double(heightMM)
    }
}

enum MeasurementDate {
    static func timestamp(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    static func string(_ date: Date, timeZone: TimeZone = .current) -> String {
        formatter(timeZone: timeZone).string(from: date)
    }

    static func parse(_ value: String, timeZone: TimeZone = .current) -> Date? {
        formatter(timeZone: timeZone).date(from: value)
    }

    private static func formatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }
}

enum DecimalInput {
    static func parse(_ text: String) -> Decimal? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard normalized.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }
}
