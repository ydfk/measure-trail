import SwiftUI

struct HistoryDateFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode
    @State private var year: Int
    @State private var month: Int
    @State private var start: Date
    @State private var end: Date
    let oldestDate: Date?
    let newestDate: Date?
    let apply: (HistoryDateFilter) -> Void

    init(selection: HistoryDateFilter, oldestDate: Date?, newestDate: Date?, apply: @escaping (HistoryDateFilter) -> Void) {
        self.oldestDate = oldestDate
        self.newestDate = newestDate
        self.apply = apply
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var initialYear = calendar.component(.year, from: today)
        var initialMonth = calendar.component(.month, from: today)
        var initialStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        var initialEnd = today
        let initialMode: Mode
        switch selection {
        case .all: initialMode = .all
        case .year(let value):
            initialMode = .year
            initialYear = value
        case .month(let selectedYear, let selectedMonth):
            initialMode = .month
            initialYear = selectedYear
            initialMonth = selectedMonth
        case .custom(let from, let to):
            initialMode = .custom
            initialStart = min(from, to)
            initialEnd = max(from, to)
        }
        _mode = State(initialValue: initialMode)
        _year = State(initialValue: initialYear)
        _month = State(initialValue: initialMonth)
        _start = State(initialValue: initialStart)
        _end = State(initialValue: initialEnd)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("日期范围", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("history-date-mode")
                }
                if mode == .year || mode == .month {
                    Section {
                        Picker("年份", selection: $year) {
                            ForEach(years, id: \.self) { Text("\(String($0)) 年").tag($0) }
                        }
                        .accessibilityIdentifier("history-year")
                        if mode == .month {
                            Picker("月份", selection: $month) {
                                ForEach(1...12, id: \.self) { Text("\($0) 月").tag($0) }
                            }
                            .accessibilityIdentifier("history-month")
                        }
                    }
                } else if mode == .custom {
                    Section {
                        DatePicker("开始日期", selection: $start, in: ...end, displayedComponents: .date)
                            .accessibilityIdentifier("history-start-date")
                        DatePicker("结束日期", selection: $end, in: start...max(.now, newestDate ?? .now), displayedComponents: .date)
                            .accessibilityIdentifier("history-end-date")
                    } footer: {
                        Text("包含开始和结束当天的全部记录。")
                    }
                }
                Section {
                    LabeledContent("筛选范围", value: selection.title)
                }
            }
            .measureTrailNavigationTitle("日期范围")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { apply(selection); dismiss() }
                        .accessibilityIdentifier("history-apply-dates")
                }
            }
        }
    }

    private var selection: HistoryDateFilter {
        switch mode {
        case .all: .all
        case .year: .year(year)
        case .month: .month(year: year, month: month)
        case .custom: .custom(start: start, end: end)
        }
    }

    private var years: [Int] {
        let calendar = Calendar.current
        let current = calendar.component(.year, from: Date.now)
        let first = min(year, calendar.component(.year, from: oldestDate ?? .now), current)
        let last = max(year, calendar.component(.year, from: newestDate ?? .now), current)
        return Array((first...last).reversed())
    }

    private enum Mode: String, CaseIterable, Identifiable {
        case all = "全部"
        case year = "按年"
        case month = "按月"
        case custom = "自定义"
        var id: Self { self }
    }
}
