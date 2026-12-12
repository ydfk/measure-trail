import XCTest
@testable import MeasureTrail

@MainActor
final class MeasurementSelectionTests: XCTestCase {
    func testSelectedDayReturnsItsOwnWeightWaistAndNote() throws {
        let yesterday = try record("2026-12-11", weightG: 75_000, waistMM: 800, note: "昨天")
        let today = try record("2026-12-12", weightG: 80_000, waistMM: 850, note: "今天")
        let selection = try XCTUnwrap(MeasurementSelection.record(on: date("2026-12-11"), in: [today, yesterday]))
        XCTAssertEqual(selection.weightG, 75_000)
        XCTAssertEqual(selection.waistMM, 800)
        XCTAssertEqual(selection.note, "昨天")
        XCTAssertNil(MeasurementSelection.record(on: try date("2026-12-10"), in: [today, yesterday]))
    }

    func testHistoricalSummaryExcludesLaterAndDeletedRecords() throws {
        let earlier = try record("2026-12-10", weightG: 74_000)
        let selected = try record("2026-12-11", weightG: 75_000)
        let later = try record("2026-12-12", weightG: 80_000)
        let deleted = try record("2026-12-09", weightG: 73_000)
        deleted.isDeleted = true
        let history = MeasurementSelection.records(through: try date("2026-12-11"), in: [later, selected, deleted, earlier])
        XCTAssertEqual(history.map(\.id), [earlier.id, selected.id])
    }

    func testPreviousAndNextSkipEmptyDaysAndDeletedRecords() throws {
        let first = try record("2026-12-01", weightG: 74_000)
        let second = try record("2026-12-10", weightG: 75_000)
        let deleted = try record("2026-12-05", weightG: 73_000)
        deleted.isDeleted = true
        let records = [second, deleted, first]
        XCTAssertEqual(MeasurementSelection.adjacentDate(to: try date("2026-12-10"), in: records, forward: false), first.recordedOn)
        XCTAssertEqual(MeasurementSelection.adjacentDate(to: try date("2026-12-01"), in: records, forward: true), second.recordedOn)
        XCTAssertNil(MeasurementSelection.adjacentDate(to: try date("2026-12-10"), in: records, forward: true))
    }

    func testDeletedRecordIsNotPrefilledWhenRecordingAgain() throws {
        let deleted = try record("2026-12-12", weightG: 80_000)
        deleted.isDeleted = true
        XCTAssertNil(MeasurementSelection.record(on: try date("2026-12-12"), in: [deleted]))
    }

    private func date(_ value: String) throws -> Date { try XCTUnwrap(MeasurementDate.parse(value)) }
    private func record(_ day: String, weightG: Int, waistMM: Int? = nil, note: String = "") throws -> CachedMeasurement {
        CachedMeasurement(recordedOn: try date(day), weightG: weightG, waistMM: waistMM, note: note)
    }
}
