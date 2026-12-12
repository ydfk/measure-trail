import SwiftData
import XCTest
@testable import MeasureTrail

@MainActor
final class HistoryPagerTests: XCTestCase {
    func testPagesStayOrderedAndDoNotRepeatRecords() async throws {
        let context = try makeContext()
        try seed(95, in: context)
        let pager = HistoryPager()
        await pager.reload(context: context, criteria: HistoryCriteria())
        XCTAssertEqual(pager.measurements.count, 30)
        XCTAssertTrue(pager.hasMore)
        await pager.loadMore(context: context)
        XCTAssertEqual(pager.measurements.count, 60)
        await pager.loadMore(context: context)
        XCTAssertEqual(pager.measurements.count, 90)
        await pager.loadMore(context: context)
        XCTAssertEqual(pager.measurements.count, 95)
        XCTAssertFalse(pager.hasMore)
        XCTAssertEqual(Set(pager.measurements.map(\.id)).count, 95)
        let dates = pager.measurements.map(\.recordedOn)
        XCTAssertEqual(dates, dates.sorted(by: >))
        XCTAssertNil(pager.errorMessage)
    }

    func testYearMonthAndInclusiveCustomDateRange() async throws {
        let context = try makeContext()
        for day in ["2023-12-31", "2024-01-01", "2024-02-01", "2024-02-29", "2024-03-01", "2025-01-01"] {
            context.insert(record(day))
        }
        try context.save()
        let pager = HistoryPager()
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .year(2024)))
        XCTAssertEqual(pager.measurements.count, 4)
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .month(year: 2024, month: 2)))
        XCTAssertEqual(pager.measurements.map { MeasurementDate.string($0.recordedOn) }, ["2024-02-29", "2024-02-01"])
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .custom(start: date("2024-02-29"), end: date("2024-03-01"))))
        XCTAssertEqual(pager.measurements.map { MeasurementDate.string($0.recordedOn) }, ["2024-03-01", "2024-02-29"])
        XCTAssertFalse(pager.hasMore)
    }

    func testCustomRangeUsesCalendarDaysAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let interval = try XCTUnwrap(HistoryDateFilter.custom(start: day, end: day).interval(calendar: calendar))
        XCTAssertEqual(interval.duration, 23 * 60 * 60)
        XCTAssertEqual(calendar.component(.day, from: interval.end), 9)
    }

    func testSearchFindsOlderPagesAndRespectsDateAndContentFilters() async throws {
        let context = try makeContext()
        try seed(95, in: context)
        let old = record("2023-02-01", note: "较早的晨起记录")
        old.waistMM = 810
        context.insert(old)
        let whitespace = record("2023-02-02", note: "  \n ")
        context.insert(whitespace)
        try context.save()
        let pager = HistoryPager()
        await pager.reload(context: context, criteria: HistoryCriteria(search: "较早"))
        XCTAssertEqual(pager.measurements.map(\.id), [old.id])
        XCTAssertFalse(pager.hasMore)
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .year(2023), content: .withNote))
        XCTAssertEqual(pager.measurements.map(\.id), [old.id])
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .year(2023), content: .withWaist, search: "81.0"))
        XCTAssertEqual(pager.measurements.map(\.id), [old.id])
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .year(2024), search: "较早"))
        XCTAssertTrue(pager.measurements.isEmpty)
        XCTAssertFalse(pager.hasMore)
    }

    func testReloadAfterChangesPreservesPageSizeWithoutSkippingRecords() async throws {
        let context = try makeContext()
        try seed(95, in: context)
        let pager = HistoryPager()
        let criteria = HistoryCriteria()
        await pager.reload(context: context, criteria: criteria)
        await pager.loadMore(context: context)
        let removed = try XCTUnwrap(pager.measurements.first)
        context.delete(removed)
        let inserted = record("2027-01-01")
        context.insert(inserted)
        try context.save()
        await pager.reload(context: context, criteria: criteria)
        XCTAssertEqual(pager.measurements.count, 60)
        XCTAssertEqual(pager.measurements.first?.id, inserted.id)
        while pager.hasMore { await pager.loadMore(context: context) }
        XCTAssertEqual(pager.measurements.count, 95)
        XCTAssertEqual(Set(pager.measurements.map(\.id)).count, 95)
        await pager.reload(context: context, criteria: HistoryCriteria(dates: .year(2027)))
        XCTAssertEqual(pager.measurements.map(\.id), [inserted.id])
    }

    func testDeletedRecordsStayHiddenButConflictsRemainAvailable() async throws {
        let context = try makeContext()
        let deleted = record("2024-01-01")
        deleted.isDeleted = true
        let conflict = record("2024-01-02")
        conflict.isDeleted = true
        conflict.syncState = "conflict"
        context.insert(deleted)
        context.insert(conflict)
        try context.save()
        let pager = HistoryPager()
        await pager.reload(context: context, criteria: HistoryCriteria())
        XCTAssertEqual(pager.totalCount, 1)
        XCTAssertEqual(pager.measurements.map(\.id), [conflict.id])
    }

    func testCancelledPrefetchCanResumeWithoutSkippingRecords() async throws {
        let context = try makeContext()
        try seed(95, in: context)
        let pager = HistoryPager()
        await pager.reload(context: context, criteria: HistoryCriteria())
        let loading = Task { await pager.loadMore(context: context) }
        loading.cancel()
        await loading.value
        while pager.hasMore { await pager.loadMore(context: context) }
        XCTAssertEqual(pager.measurements.count, 95)
        XCTAssertEqual(Set(pager.measurements.map(\.id)).count, 95)
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: CachedMeasurement.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    private func seed(_ count: Int, in context: ModelContext) throws {
        for offset in 0..<count {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: date("2024-01-01"))!
            context.insert(CachedMeasurement(recordedOn: day, weightG: 80_000, waistMM: nil, note: ""))
        }
        try context.save()
    }

    private func record(_ day: String, note: String = "") -> CachedMeasurement {
        CachedMeasurement(recordedOn: date(day), weightG: 80_000, waistMM: nil, note: note)
    }

    private func date(_ day: String) -> Date { MeasurementDate.parse(day)! }
}
