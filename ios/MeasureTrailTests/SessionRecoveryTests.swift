import Foundation
import XCTest
@testable import MeasureTrail

@MainActor
final class SessionRecoveryTests: XCTestCase {
    private var client: APIClient!
    private let expired = SessionFixture.expiredToken

    override func setUp() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionURLProtocol.self]
        client = APIClient(baseURL: URL(string: "https://session-test.invalid"), session: URLSession(configuration: configuration))
        try TokenStore().save(accessToken: expired, refreshToken: "refresh-token")
    }

    override func tearDown() async throws {
        client.session.invalidateAndCancel()
        TokenStore().clear()
    }

    func testConcurrent401ResponsesShareOneRefresh() async throws {
        SessionURLProtocol.fixture.reset(mode: .success)
        let api = try XCTUnwrap(client)
        let token = expired
        async let first = api.profile(accessToken: token)
        async let second = api.profile(accessToken: token)
        let profiles = try await [first, second]
        XCTAssertEqual(profiles.map(\.heightMM), [1_750, 1_750])
        XCTAssertEqual(SessionURLProtocol.fixture.refreshCount, 1)
        XCTAssertEqual(TokenStore().session()?.accessToken, SessionFixture.renewedToken)
    }

    func testRevokedRefreshClearsSessionAndRequestsLogin() async throws {
        SessionURLProtocol.fixture.reset(mode: .revoked)
        let notice = expectation(forNotification: .sessionExpired, object: nil)
        do {
            _ = try await client.profile(accessToken: expired)
            XCTFail("认证失败必须要求重新登录")
        } catch APIClient.APIError.unauthorized {} catch { XCTFail("认证错误类型错误") }
        await fulfillment(of: [notice], timeout: 2)
        XCTAssertFalse(TokenStore().hasSession)
    }

    func testRefreshedTokenRejectedByServerAlsoClearsSession() async throws {
        SessionURLProtocol.fixture.reset(mode: .retryUnauthorized)
        do {
            _ = try await client.profile(accessToken: expired)
            XCTFail("重试仍为 401 时必须退出会话")
        } catch APIClient.APIError.unauthorized {} catch { XCTFail("认证错误类型错误") }
        XCTAssertFalse(TokenStore().hasSession)
    }

    func testOfflineRefreshKeepsSessionForRetry() async throws {
        SessionURLProtocol.fixture.reset(mode: .offline)
        do {
            _ = try await client.profile(accessToken: expired)
            XCTFail("应报告网络不可用")
        } catch is URLError {} catch { XCTFail("网络错误被错误转换为认证失败") }
        XCTAssertEqual(TokenStore().session()?.refreshToken, "refresh-token")
    }

    func testIncorrectCurrentPasswordDoesNotInvalidateSession() async throws {
        SessionURLProtocol.fixture.reset(mode: .passwordRejected)
        do {
            try await client.updateAccountCredentials(currentPassword: "wrong-password", username: "new-name", password: nil, accessToken: expired)
            XCTFail("应报告当前密码不正确")
        } catch APIClient.APIError.rejected(let message) {
            XCTAssertEqual(message, "当前密码不正确")
        } catch { XCTFail("密码错误不能当作 token 失效") }
        XCTAssertTrue(TokenStore().hasSession)
        XCTAssertEqual(SessionURLProtocol.fixture.refreshCount, 0)
    }
}

private final class SessionURLProtocol: URLProtocol, @unchecked Sendable {
    static let fixture = SessionFixture()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "session-test.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, body) = try Self.fixture.respond(to: request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

private final class SessionFixture: @unchecked Sendable {
    static let expiredToken = "e30.eyJzdWIiOiJ0ZXN0LXVzZXIifQ.expired"
    static let renewedToken = "e30.eyJzdWIiOiJ0ZXN0LXVzZXIifQ.renewed"
    enum Mode { case success, revoked, retryUnauthorized, offline, passwordRejected }
    private let lock = NSLock()
    private var mode: Mode = .success
    private var count = 0
    var refreshCount: Int { lock.withLock { count } }
    func reset(mode: Mode) { lock.withLock { self.mode = mode; count = 0 } }
    func respond(to request: URLRequest) throws -> (Int, String) {
        let mode = lock.withLock { self.mode }
        if mode == .passwordRejected, request.url?.path == "/api/v1/account/credentials" {
            return (401, #"{"detail":"当前密码不正确"}"#)
        }
        if request.url?.path == "/api/v1/auth/refresh" {
            lock.withLock { count += 1 }
            if mode == .offline { throw URLError(.notConnectedToInternet) }
            if mode == .revoked { return (401, #"{"detail":"invalid refresh token"}"#) }
            return (200, "{\"accessToken\":\"\(Self.renewedToken)\",\"refreshToken\":\"rotated-refresh\"}")
        }
        if mode == .retryUnauthorized || request.value(forHTTPHeaderField: "Authorization") != "Bearer \(Self.renewedToken)" {
            return (401, #"{"detail":"token expired"}"#)
        }
        return (200, #"{"heightMm":1750,"targetWeightG":70000,"preferredUnit":"kg","timezone":"Asia/Shanghai"}"#)
    }
}
