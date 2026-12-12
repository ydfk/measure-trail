import Charts
import SwiftData
import SwiftUI

struct InsightsView: View {
    enum Metric: String, CaseIterable, Identifiable {
        case weight = "体重", waist = "腰围", bmi = "BMI", ratio = "腰高比"
        var id: Self { self }
        var unit: String {
            switch self {
            case .weight: WeightUnit.label
            case .waist: "cm"
            case .bmi, .ratio: ""
            }
        }
        func value(weightG: Int, waistMM: Int?, heightMM: Int?) -> Double? {
            switch self {
            case .weight: WeightUnit.value(fromGrams: weightG)
            case .waist: waistMM.map { Double($0) / 10 }
            case .bmi: BodyMetrics.bmi(weightG: weightG, heightMM: heightMM)
            case .ratio: BodyMetrics.waistHeightRatio(waistMM: waistMM, heightMM: heightMM)
            }
        }
    }

    enum Range: Hashable, Identifiable {
        case days(Int)
        case all
        case custom

        static let presets: [Range] = [.days(7), .days(14), .days(30), .days(60), .days(90), .days(180), .days(365), .all]

        var id: String {
            switch self {
            case let .days(days): "days-\(days)"
            case .all: "all"
            case .custom: "custom"
            }
        }

        var title: String {
            switch self {
            case let .days(days): "\(days) 天"
            case .all: "全部"
            case .custom: "自定义日期"
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Query(sort: \CachedMeasurement.recordedOn) private var measurements: [CachedMeasurement]
    @State private var metric: Metric = .weight
    @State private var range: Range = .days(30)
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -29, to: .now) ?? .now
    @State private var customEnd = Date.now
    @State private var draftStart = Date.now
    @State private var draftEnd = Date.now
    @State private var selectedDate: Date?
    @State private var showingCustomRange = false
    @State private var showingFullscreenChart = false
    @AppStorage("preferredWeightUnit") private var preferredUnit = WeightUnit.defaultUnit
    private var heightMM: Int? { ProfileStore.shared.profile?.heightMM }

    private var usesExpandedLayout: Bool { horizontalSizeClass == .regular || verticalSizeClass == .compact }
    private var points: [CachedMeasurement] {
        measurements.filter {
            !$0.isDeleted && $0.recordedOn >= dateInterval.start && $0.recordedOn < dateInterval.end && metric.value(weightG: $0.weightG, waistMM: $0.waistMM, heightMM: heightMM) != nil
        }
    }

    private var dateInterval: DateInterval {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: range == .custom ? customEnd : .now)) ?? .distantFuture
        switch range {
        case let .days(days):
            let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: .now)) ?? .distantPast
            return DateInterval(start: start, end: end)
        case .all:
            return DateInterval(start: .distantPast, end: end)
        case .custom:
            return DateInterval(start: calendar.startOfDay(for: customStart), end: end)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("指标", selection: $metric) {
                        ForEach(Metric.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                Section {
                    if points.isEmpty {
                        emptyState
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            chartHeader
                            trendChart
                            Text(summary).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    }
                } footer: {
                    if metric == .bmi || metric == .ratio {
                        if heightMM == nil {
                            NavigationLink("完善身高以查看身体指标") { ProfileSettingsView() }
                        } else {
                            Text("按当前身高计算，身高更新后历史指标会重新计算。")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .measureTrailNavigationTitle("趋势")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { rangeMenu }
            }
        }
        .sheet(isPresented: $showingCustomRange) { customRangeSheet }
        .fullScreenCover(isPresented: $showingFullscreenChart) {
            FullscreenTrendChart(
                points: points,
                metric: metric,
                heightMM: heightMM,
                rangeLabel: rangeLabel,
                chartDomain: chartDomain,
                yDomain: yDomain
            )
        }
        .onChange(of: metric) { _, _ in selectedDate = nil }
        .onChange(of: range) { _, _ in selectedDate = nil }
    }

    private var rangeMenu: some View {
        Menu {
            Section("预设范围") {
                ForEach(Range.presets) { option in
                    Button { range = option } label: {
                        if range == option {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Text(option.title)
                        }
                    }
                }
            }
            Button("自定义日期…", systemImage: "calendar") {
                draftStart = customStart
                draftEnd = customEnd
                showingCustomRange = true
            }
        } label: {
            HStack(spacing: 4) {
                Text(rangeLabel)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline)
        }
        .accessibilityLabel("趋势时间范围：\(rangeLabel)")
        .accessibilityIdentifier("trend-range")
    }

    private var rangeLabel: String {
        guard range == .custom else { return range.title }
        return "\(customStart.formatted(.dateTime.month().day())) 至 \(customEnd.formatted(.dateTime.month().day()))"
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "还没有\(metric.rawValue)趋势",
            systemImage: "chart.line.uptrend.xyaxis",
            description: Text(metric == .waist || metric == .ratio ? "需要此范围内的腰围记录；腰高比还需要资料中的身高。缺失数据不会被当作 0。" : (metric == .bmi ? "请先完善身高，并在此范围内记录体重。" : "在这个时间范围内记录体重后，会在这里呈现真实的变化。"))
        )
        .frame(minHeight: usesExpandedLayout ? 320 : 280)
        .frame(maxWidth: .infinity)
    }

    private var trendChart: some View {
        Chart(points) { point in
            LineMark(x: .value("日期", point.recordedOn), y: .value(metric.rawValue, value(of: point)))
                .foregroundStyle(MeasureTrailStyle.blue)
                .interpolationMethod(.catmullRom)
            PointMark(x: .value("日期", point.recordedOn), y: .value(metric.rawValue, value(of: point)))
                .foregroundStyle(MeasureTrailStyle.ink)
        }
        .chartXSelection(value: $selectedDate)
        .chartXScale(domain: chartDomain)
        .chartYScale(domain: yDomain)
        .chartYAxisLabel(metric.unit)
        .frame(height: usesExpandedLayout ? 340 : 260)
        .accessibilityLabel("\(rangeLabel)\(metric.rawValue)趋势图")
    }

    private var chartHeader: some View {
        HStack(alignment: .top) {
            if let selected = closestPoint {
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayValue(selected)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(selected.recordedOn, format: .dateTime.year().month().day())
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("选中记录：\(selected.recordedOn.formatted(date: .long, time: .omitted))，\(displayValue(selected))")
            }
            Spacer()
            Button { showingFullscreenChart = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(MeasureTrailStyle.accent)
            .accessibilityLabel("全屏查看图表")
        }
    }

    private var customRangeSheet: some View {
        NavigationStack {
            Form {
                DatePicker("开始日期", selection: $draftStart, in: ...draftEnd, displayedComponents: .date)
                DatePicker("结束日期", selection: $draftEnd, in: draftStart...Date.now, displayedComponents: .date)
            }
            .measureTrailNavigationTitle("日期范围")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showingCustomRange = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        customStart = draftStart
                        customEnd = draftEnd
                        range = .custom
                        showingCustomRange = false
                    }
                }
            }
        }
    }

    private var closestPoint: CachedMeasurement? {
        guard let selectedDate else { return points.last }
        return points.min { abs($0.recordedOn.timeIntervalSince(selectedDate)) < abs($1.recordedOn.timeIntervalSince(selectedDate)) }
    }

    private var chartDomain: ClosedRange<Date> {
        TrendChartDomain.make(range: range, interval: dateInterval, pointDates: points.map(\.recordedOn))
    }

    private var yDomain: ClosedRange<Double> {
        let minimumSpan: Double
        let roundingStep: Double
        if metric == .weight, WeightUnit.current == "jin" {
            minimumSpan = 10
            roundingStep = 2
        } else if metric == .ratio {
            minimumSpan = 0.1
            roundingStep = 0.01
        } else if metric == .bmi {
            minimumSpan = 2
            roundingStep = 0.5
        } else {
            minimumSpan = metric == .weight ? 5 : 10
            roundingStep = 1
        }
        return TrendChartYDomain.make(values: points.map(value), minimumSpan: minimumSpan, roundingStep: roundingStep)
    }

    private func value(of measurement: CachedMeasurement) -> Double {
        metric.value(weightG: measurement.weightG, waistMM: measurement.waistMM, heightMM: heightMM) ?? 0
    }

    private func displayValue(_ measurement: CachedMeasurement) -> String {
        "\(value(of: measurement).formatted(.number.precision(.fractionLength(metric == .ratio ? 2 : 1)))) \(metric.unit)"
    }

    private var summary: String {
        guard let first = points.first, let last = points.last else { return "" }
        let change = value(of: last) - value(of: first)
        let direction = change == 0 ? "保持不变" : (change > 0 ? "增加" : "减少")
        guard points.count > 1 else { return "此范围只有一条记录，继续记录后可比较变化。" }
        return "此范围内记录的\(metric.rawValue)较第一条\(direction) \(abs(change).formatted(.number.precision(.fractionLength(metric == .ratio ? 2 : 1)))) \(metric.unit)。"
    }
}

enum TrendChartDomain {
    static func make(range: InsightsView.Range, interval: DateInterval, pointDates: [Date]) -> ClosedRange<Date> {
        if range == .all, let first = pointDates.first, let last = pointDates.last {
            if first == last {
                return first.addingTimeInterval(-12 * 60 * 60)...last.addingTimeInterval(12 * 60 * 60)
            }
            return first...last
        }
        return interval.start...interval.end.addingTimeInterval(-1)
    }
}

enum TrendChartYDomain {
    static func make(values: [Double], minimumSpan: Double, roundingStep: Double) -> ClosedRange<Double> {
        let finiteValues = values.filter(\.isFinite)
        guard let minimum = finiteValues.min(), let maximum = finiteValues.max() else {
            return 0...minimumSpan
        }

        let dataSpan = maximum - minimum
        let paddedSpan = max(dataSpan * 1.4, minimumSpan)
        let center = (minimum + maximum) / 2
        let lower = max(0, floor((center - paddedSpan / 2) / roundingStep) * roundingStep)
        let upper = ceil((center + paddedSpan / 2) / roundingStep) * roundingStep
        return lower...max(upper, lower + roundingStep)
    }
}

private struct FullscreenTrendChart: View {
    @Environment(\.dismiss) private var dismiss
    let points: [CachedMeasurement]
    let metric: InsightsView.Metric
    let heightMM: Int?
    let rangeLabel: String
    let chartDomain: ClosedRange<Date>
    let yDomain: ClosedRange<Double>
    @State private var selectedDate: Date?

    var body: some View {
        NavigationStack {
            Chart(points) { point in
                LineMark(x: .value("日期", point.recordedOn), y: .value(metric.rawValue, value(of: point)))
                    .foregroundStyle(MeasureTrailStyle.blue)
                    .interpolationMethod(.catmullRom)
                PointMark(x: .value("日期", point.recordedOn), y: .value(metric.rawValue, value(of: point)))
                    .foregroundStyle(MeasureTrailStyle.ink)
            }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: chartDomain)
            .chartYScale(domain: yDomain)
            .chartYAxisLabel(metric.unit)
            .padding(.horizontal)
            .padding(.bottom)
            .accessibilityLabel("\(rangeLabel)\(metric.rawValue)横屏全屏趋势图")
            .measureTrailNavigationTitle("\(metric.rawValue) · \(rangeLabel)")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { close() }
                }
            }
        }
        .task { AppOrientation.request(.landscape) }
        .onDisappear { AppOrientation.request(.portrait) }
    }

    private func value(of measurement: CachedMeasurement) -> Double {
        metric.value(weightG: measurement.weightG, waistMM: measurement.waistMM, heightMM: heightMM) ?? 0
    }

    private func close() {
        AppOrientation.request(.portrait)
        dismiss()
    }
}
