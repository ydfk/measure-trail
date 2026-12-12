import Foundation

enum HistoryDateFilter: Hashable {
    case all
    case year(Int)
    case month(year: Int, month: Int)
    case custom(start: Date, end: Date)

    // 上界取下一天零点，保证自定义范围包含结束当天，也兼容夏令时。
    func interval(calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .all: return nil
        case .year(let year):
            guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let end = calendar.date(byAdding: .year, value: 1, to: start) else { return nil }
            return DateInterval(start: start, end: end)
        case .month(let year, let month):
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let end = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
            return DateInterval(start: start, end: end)
        case .custom(let start, let end):
            let first = calendar.startOfDay(for: min(start, end))
            let last = calendar.startOfDay(for: max(start, end))
            guard let upper = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            return DateInterval(start: first, end: upper)
        }
    }

    var title: String {
        switch self {
        case .all: "全部日期"
        case .year(let year): "\(String(year)) 年"
        case .month(let year, let month): "\(String(year)) 年 \(month) 月"
        case .custom(let start, let end):
            "\(min(start, end).formatted(date: .numeric, time: .omitted)) – \(max(start, end).formatted(date: .numeric, time: .omitted))"
        }
    }
}
