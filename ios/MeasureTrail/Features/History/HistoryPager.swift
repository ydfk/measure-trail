import Foundation
import Observation
import SwiftData

struct HistoryCriteria: Hashable {
    var dates = HistoryDateFilter.all
    var content = HistoryFilter.all
    var search = ""
    var unit = WeightUnit.defaultUnit

    func predicate(referenceDate: Date = .now, calendar: Calendar = .current) -> Predicate<CachedMeasurement> {
        let interval = dates.interval(calendar: calendar)
        var start = interval?.start ?? .distantPast
        let end = interval?.end ?? .distantFuture
        if content == .recent30Days {
            start = max(start, calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: referenceDate)) ?? start)
        }
        let lower = start
        let needsWaist = content == .withWaist
        let needsNote = content == .withNote
        return #Predicate {
            (!$0.isDeleted || $0.syncState == "conflict") && $0.recordedOn >= lower && $0.recordedOn < end
                && (!needsWaist || $0.waistMM != nil) && (!needsNote || $0.note != "")
        }
    }

    func matches(_ measurement: CachedMeasurement) -> Bool {
        if content == .withNote && measurement.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let weight = Double(measurement.weightG) / (unit == "jin" ? 500 : 1_000)
        let values = [
            measurement.note,
            MeasurementDate.string(measurement.recordedOn),
            measurement.recordedOn.formatted(date: .numeric, time: .omitted),
            "\(weight.formatted(.number.precision(.fractionLength(1)))) \(unit == "jin" ? "斤" : "kg")",
            measurement.waistMM.map { "\(Double($0) / 10) cm" } ?? "",
        ]
        return values.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

@Observable
@MainActor
final class HistoryPager {
    private(set) var measurements: [CachedMeasurement] = []
    private(set) var hasMore = false
    private(set) var isLoading = false
    private(set) var totalCount = 0
    private(set) var oldestDate: Date?
    private(set) var newestDate: Date?
    private(set) var errorMessage: String?
    private var criteria: HistoryCriteria?
    private var buffer: [CachedMeasurement] = []
    private var offset = 0
    private var exhausted = false
    private var generation = UUID()

    func reload(context: ModelContext, criteria next: HistoryCriteria) async {
        let target = criteria == next ? max(HistoryPagination.pageSize, measurements.count) : HistoryPagination.pageSize
        generation = UUID()
        criteria = next
        buffer = []
        offset = 0
        exhausted = false
        do {
            let predicate = HistoryCriteria().predicate()
            totalCount = try context.fetchCount(FetchDescriptor<CachedMeasurement>(predicate: predicate))
            var first = FetchDescriptor<CachedMeasurement>(predicate: predicate, sortBy: [SortDescriptor(\CachedMeasurement.recordedOn)])
            first.fetchLimit = 1
            oldestDate = try context.fetch(first).first?.recordedOn
            first.sortBy = [SortDescriptor(\CachedMeasurement.recordedOn, order: .reverse)]
            newestDate = try context.fetch(first).first?.recordedOn
            await read(context: context, criteria: next, target: target, existing: [])
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    func loadMore(context: ModelContext) async {
        guard hasMore, !isLoading, let criteria else { return }
        await read(context: context, criteria: criteria, target: measurements.count + HistoryPagination.pageSize, existing: measurements)
    }

    private func read(context: ModelContext, criteria: HistoryCriteria, target: Int, existing: [CachedMeasurement]) async {
        let ticket = generation
        isLoading = true
        errorMessage = nil
        defer { if generation == ticket { isLoading = false } }
        let previousOffset = offset
        let previousExhausted = exhausted
        let previousBuffer = buffer
        var matches = existing + buffer
        buffer = []
        do {
            // 多读一条匹配项判断是否有下一页；搜索逐批扫描，不把全库装入数组。
            while matches.count <= target && !exhausted {
                try Task.checkCancellation()
                guard generation == ticket else { return }
                var descriptor = FetchDescriptor<CachedMeasurement>(predicate: criteria.predicate(), sortBy: [SortDescriptor(\CachedMeasurement.recordedOn, order: .reverse), SortDescriptor(\CachedMeasurement.updatedAt, order: .reverse)])
                descriptor.fetchLimit = HistoryPagination.pageSize
                descriptor.fetchOffset = offset
                let batch = try context.fetch(descriptor)
                offset += batch.count
                exhausted = batch.count < HistoryPagination.pageSize
                matches.append(contentsOf: batch.filter { criteria.matches($0) })
                await Task.yield()
            }
            try Task.checkCancellation()
            guard generation == ticket else { return }
            measurements = Array(matches.prefix(target))
            buffer = Array(matches.dropFirst(target))
            hasMore = !buffer.isEmpty || !exhausted
        } catch is CancellationError {
            // 离开列表取消预加载时保留游标，下一次滑动不会跳过尚未显示的记录。
            if generation == ticket {
                offset = previousOffset
                exhausted = previousExhausted
                buffer = previousBuffer
            }
        } catch {
            if generation == ticket {
                offset = previousOffset
                exhausted = previousExhausted
                buffer = previousBuffer
                errorMessage = error.localizedDescription
            }
        }
    }
}
