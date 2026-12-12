import SwiftData
import XCTest
@testable import MeasureTrail

final class SyncChangeApplicationTests: XCTestCase {
    @MainActor
    func testRepeatedChangeForSameServerIDDoesNotCreateDuplicateRecords() throws {
        let context = try context()
        let coordinator = SyncCoordinator()
        try coordinator.apply([change(version: 2), change(version: 2), change(version: 3)], context: context)
        try context.save()
        let measurements = try context.fetch(FetchDescriptor<CachedMeasurement>())
        XCTAssertEqual(measurements.count, 1)
        XCTAssertEqual(measurements.first?.version, 3)
        XCTAssertEqual(measurements.first?.serverID, "remote-id")
        XCTAssertTrue(Calendar.current.isDate(try XCTUnwrap(measurements.first?.recordedOn), inSameDayAs: try XCTUnwrap(MeasurementDate.parse("2026-12-12"))))
    }

    @MainActor
    func testRemoteChangePreservesPendingLocalEdits() throws {
        let context = try context()
        let local = CachedMeasurement(recordedOn: .now, weightG: 90_000, waistMM: nil, note: "待上传的修改", version: 1, serverID: "remote-id")
        context.insert(local)
        context.insert(PendingMutation(operation: "upsertMeasurement", measurementID: local.id, recordedOn: .now, expectedVersion: 1))
        try context.save()
        try SyncCoordinator().apply([change(version: 2)], context: context)
        XCTAssertEqual(local.weightG, 90_000)
        XCTAssertEqual(local.note, "待上传的修改")
        XCTAssertEqual(local.syncState, "pending")
    }

    @MainActor
    func testRemoteDeletionRemovesSyncedRecord() throws {
        let context = try context()
        let coordinator = SyncCoordinator()
        try coordinator.apply([change(version: 1)], context: context)
        try context.save()
        try coordinator.apply([change(version: 2, deletedAt: "2026-12-12T08:00:00Z")], context: context)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CachedMeasurement>()), 0)
    }

    @MainActor
    private func context() throws -> ModelContext {
        let container = try ModelContainer(for: CachedMeasurement.self, PendingMutation.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    private func change(version: Int, deletedAt: String? = nil) -> APIClient.MeasurementChange {
        APIClient.MeasurementChange(id: "remote-id", recordedOn: "2026-12-12", weightG: 80_000, waistMM: 850, note: "云端", source: "manual", healthkitUuid: nil, version: version, deletedAt: deletedAt, updatedAt: "2026-12-12T08:00:00.123Z")
    }
}
