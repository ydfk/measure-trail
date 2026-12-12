import XCTest
@testable import MeasureTrail

final class InsightsRangeTests: XCTestCase {
    func testPresetRangesProduceDifferentChartDomains() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let referenceDate = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 9, hour: 15)))
        let end = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate)))
        let sevenDayStart = try XCTUnwrap(calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: referenceDate)))
        let thirtyDayStart = try XCTUnwrap(calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: referenceDate)))

        let sevenDays = TrendChartDomain.make(
            range: .days(7),
            interval: DateInterval(start: sevenDayStart, end: end),
            pointDates: [referenceDate]
        )
        let thirtyDays = TrendChartDomain.make(
            range: .days(30),
            interval: DateInterval(start: thirtyDayStart, end: end),
            pointDates: [referenceDate]
        )

        XCTAssertEqual(sevenDays.lowerBound, sevenDayStart)
        XCTAssertEqual(thirtyDays.lowerBound, thirtyDayStart)
        XCTAssertNotEqual(sevenDays, thirtyDays)
    }

    func testAllRangeUsesActualDataSpan() {
        let first = Date(timeIntervalSince1970: 1_000)
        let last = Date(timeIntervalSince1970: 10_000)
        let fallback = DateInterval(start: .distantPast, end: .distantFuture)

        XCTAssertEqual(
            TrendChartDomain.make(range: .all, interval: fallback, pointDates: [first, last]),
            first...last
        )
    }

    func testWeightYDomainUsesRecordedValuesInsteadOfZeroBaseline() {
        let domain = TrendChartYDomain.make(values: [70, 72, 75], minimumSpan: 5, roundingStep: 1)

        XCTAssertGreaterThan(domain.lowerBound, 25)
        XCTAssertLessThanOrEqual(domain.lowerBound, 70)
        XCTAssertGreaterThanOrEqual(domain.upperBound, 75)
    }

    func testSingleWeightRecordGetsReadableMinimumSpan() {
        let domain = TrendChartYDomain.make(values: [75], minimumSpan: 5, roundingStep: 1)

        XCTAssertEqual(domain, 72...78)
    }

    func testLowRecordedWeightRemainsVisible() {
        let domain = TrendChartYDomain.make(values: [20, 21], minimumSpan: 5, roundingStep: 1)

        XCTAssertLessThanOrEqual(domain.lowerBound, 20)
        XCTAssertGreaterThanOrEqual(domain.upperBound, 21)
    }
}
