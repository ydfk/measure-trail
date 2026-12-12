import Foundation
import Security

struct TokenStore {
    private let service = "com.ydfk.MeasureTrail"
    private let account = "session"

    var hasSession: Bool { session() != nil }

    func session() -> (accessToken: String, refreshToken: String)? {
        guard let data = load(), let value = String(data: data, encoding: .utf8) else { return nil }
        let values = value.split(separator: "\n", maxSplits: 1).map(String.init)
        guard values.count == 2 else { return nil }
        return (values[0], values[1])
    }

    func save(accessToken: String, refreshToken: String) throws {
        let payload = "\(accessToken)\n\(refreshToken)"
        let data = Data(payload.utf8)
        let query = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] as CFDictionary
        var status = SecItemUpdate(query, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account, kSecValueData: data] as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw TokenStoreError.unexpectedStatus(status) }
    }

    func clear() { SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] as CFDictionary) }

    private func load() -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account, kSecReturnData: true] as CFDictionary, &result)
        return status == errSecSuccess ? result as? Data : nil
    }
}

enum TokenStoreError: Error { case unexpectedStatus(OSStatus) }

actor SessionRefresher {
    static let shared = SessionRefresher()
    private var refreshTask: Task<String, Error>?
    private var refreshingToken: String?
    private var refreshID: UUID?

    func accessToken(replacing expiredToken: String, client: APIClient = APIClient()) async throws -> String {
        let store = TokenStore()
        guard let session = store.session() else {
            await invalidate(accessToken: expiredToken)
            throw APIClient.APIError.unauthorized
        }
        if session.accessToken != expiredToken {
            guard let owner = SessionIdentity.owner(of: expiredToken), SessionIdentity.owner(of: session.accessToken) == owner else { throw APIClient.APIError.unauthorized }
            return session.accessToken
        }
        if let refreshTask, refreshingToken == session.refreshToken { return try await refreshTask.value }
        // 多个请求共用一次刷新，避免轮换 refresh token 时互相撤销会话。
        let task = Task<String, Error> {
            let refreshed = try await client.refresh(refreshToken: session.refreshToken)
            try await MainActor.run {
                guard store.session()?.refreshToken == session.refreshToken else { throw APIClient.APIError.unauthorized }
                try store.save(accessToken: refreshed.accessToken, refreshToken: refreshed.refreshToken)
            }
            return refreshed.accessToken
        }
        refreshTask = task
        refreshingToken = session.refreshToken
        let taskID = UUID()
        refreshID = taskID
        defer {
            if refreshID == taskID { refreshTask = nil; refreshingToken = nil; refreshID = nil }
        }
        do { return try await task.value }
        catch APIClient.APIError.unauthorized {
            await invalidate(accessToken: expiredToken)
            throw APIClient.APIError.unauthorized
        }
    }

    func invalidate(accessToken: String) async {
        await MainActor.run {
            let store = TokenStore()
            guard store.session() == nil || store.session()?.accessToken == accessToken else { return }
            store.clear()
            NotificationCenter.default.post(name: .sessionExpired, object: nil)
        }
    }
}

extension Notification.Name {
    static let sessionExpired = Notification.Name("MeasureTrail.sessionExpired")
}
