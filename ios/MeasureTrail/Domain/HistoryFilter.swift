import Foundation

enum HistoryPagination {
    static let pageSize = 30
}

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all
    case recent30Days
    case withWaist
    case withNote

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "全部记录"
        case .recent30Days: "近 30 天"
        case .withWaist: "有腰围"
        case .withNote: "有备注"
        }
    }

    var symbol: String {
        switch self {
        case .all: "list.bullet"
        case .recent30Days: "calendar"
        case .withWaist: "ruler"
        case .withNote: "note.text"
        }
    }

    func matches(recordedOn: Date, waistMM: Int?, note: String, referenceDate: Date = .now, calendar: Calendar = .current) -> Bool {
        switch self {
        case .all:
            true
        case .recent30Days:
            recordedOn >= (calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: referenceDate)) ?? .distantPast)
        case .withWaist:
            waistMM != nil
        case .withNote:
            !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}
