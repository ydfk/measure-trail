import Foundation

struct RecordingDestination: Identifiable {
    let id = UUID()
    let date: Date
    var measurement: CachedMeasurement?
}

enum MeasurementSelection {
    static func record(on date: Date, in measurements: [CachedMeasurement], calendar: Calendar = .current) -> CachedMeasurement? {
        measurements.filter { !$0.isDeleted && calendar.isDate($0.recordedOn, inSameDayAs: date) }
            .max { $0.updatedAt < $1.updatedAt }
    }

    static func records(through date: Date, in measurements: [CachedMeasurement], calendar: Calendar = .current) -> [CachedMeasurement] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return measurements.filter { !$0.isDeleted && $0.recordedOn < end }.sorted { $0.recordedOn < $1.recordedOn }
    }

    static func adjacentDate(to date: Date, in measurements: [CachedMeasurement], forward: Bool, calendar: Calendar = .current) -> Date? {
        let day = calendar.startOfDay(for: date)
        let candidates = measurements.filter { !$0.isDeleted }.map { calendar.startOfDay(for: $0.recordedOn) }
        return forward ? candidates.filter { $0 > day }.min() : candidates.filter { $0 < day }.max()
    }
}
