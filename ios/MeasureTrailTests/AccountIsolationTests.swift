import SwiftData
import XCTest
@testable import MeasureTrail

@MainActor
final class AccountIsolationTests: XCTestCase {
    private var originalOwner: String?
    private var originalSession: (accessToken: String, refreshToken: String)?

    override func setUp() async throws {
        originalOwner = UserDefaults.standard.string(forKey: "cachedAccountOwner")
        originalSession = TokenStore().session()
        TokenStore().clear()
        UserDefaults.standard.set("account-a", forKey: "cachedAccountOwner")
    }

    override func tearDown() async throws {
        if let originalSession { try TokenStore().save(accessToken: originalSession.accessToken, refreshToken: originalSession.refreshToken) }
        else { TokenStore().clear() }
        if let originalOwner { UserDefaults.standard.set(originalOwner, forKey: "cachedAccountOwner") }
        else { UserDefaults.standard.removeObject(forKey: "cachedAccountOwner") }
    }

    func testAnotherAccountCannotUploadExistingPendingRecords() throws {
        let context = try makeContext()
        let measurement = CachedMeasurement(recordedOn: .now, weightG: 80_000, waistMM: nil, note: "account a")
        context.insert(measurement)
        context.insert(PendingMutation(operation: "upsertMeasurement", measurementID: measurement.id, recordedOn: .now))
        try context.save()
        let app = AppModel()
        XCTAssertThrowsError(try app.authenticate(session(owner: "account-b"), context: context))
        XCTAssertFalse(TokenStore().hasSession)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PendingMutation>()), 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CachedMeasurement>()).first?.note, "account a")
    }

    func testOriginalAccountCanResumePendingRecords() throws {
        let context = try makeContext()
        let measurement = CachedMeasurement(recordedOn: .now, weightG: 80_000, waistMM: nil, note: "pending")
        context.insert(measurement)
        context.insert(PendingMutation(operation: "upsertMeasurement", measurementID: measurement.id, recordedOn: .now))
        try context.save()
        let app = AppModel()
        app.expireSession()
        try app.authenticate(session(owner: "account-a"), context: context)
        XCTAssertEqual(app.state, .signedIn)
        XCTAssertNil(app.authenticationMessage)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PendingMutation>()), 1)
    }

    func testSwitchingAccountClearsSyncedCacheAndCheckpoint() throws {
        let context = try makeContext()
        context.insert(CachedMeasurement(recordedOn: .now, weightG: 80_000, waistMM: nil, note: "synced", serverID: "old", syncState: "synced"))
        context.insert(SyncCheckpoint(measurementCursor: "account-a-cursor"))
        try context.save()
        try AppModel().authenticate(session(owner: "account-b"), context: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<CachedMeasurement>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SyncCheckpoint>()), 0)
        XCTAssertEqual(SessionIdentity.owner(of: TokenStore().session()!.accessToken), "account-b")
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: CachedMeasurement.self, PendingMutation.self, SyncConflict.self, SyncCheckpoint.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    private func session(owner: String) -> APIClient.SessionResponse {
        let payload = Data("{\"sub\":\"\(owner)\"}".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return APIClient.SessionResponse(accessToken: "e30.\(payload).test-signature", refreshToken: "refresh-\(owner)")
    }
}
