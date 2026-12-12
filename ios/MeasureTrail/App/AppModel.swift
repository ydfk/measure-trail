import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class AppModel {
    enum State { case loading, onboarding, signedOut, signedIn }

    private static let completedOnboardingKey = "completedOnboarding"

    private(set) var state: State = .loading
    private(set) var authenticationMessage: String?
    private static let accountKey = "cachedAccountOwner"

    init() {
        if UserDefaults.standard.string(forKey: Self.accountKey) == nil,
           let token = TokenStore().session()?.accessToken, let owner = SessionIdentity.owner(of: token) {
            UserDefaults.standard.set(owner, forKey: Self.accountKey)
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestingResetOnboarding") {
            UserDefaults.standard.removeObject(forKey: Self.completedOnboardingKey)
            TokenStore().clear()
        }
        if !UserDefaults.standard.bool(forKey: Self.completedOnboardingKey) {
            state = .onboarding
        } else {
            state = TokenStore().hasSession ? .signedIn : .signedOut
        }
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.completedOnboardingKey)
        state = TokenStore().hasSession ? .signedIn : .signedOut
    }

    func authenticate(_ session: APIClient.SessionResponse, context: ModelContext) throws {
        guard let owner = SessionIdentity.owner(of: session.accessToken) else { throw APIClient.APIError.rejected("登录响应无效，请重试。") }
        if let previousOwner = UserDefaults.standard.string(forKey: Self.accountKey), previousOwner != owner {
            guard try context.fetchCount(FetchDescriptor<PendingMutation>()) == 0 else {
                throw APIClient.APIError.rejected("本机还有待上传记录，请先登录原账号完成同步，再退出并切换账号。")
            }
            try LocalDataCleaner.clear(context: context)
        }
        try TokenStore().save(accessToken: session.accessToken, refreshToken: session.refreshToken)
        UserDefaults.standard.set(owner, forKey: Self.accountKey)
        authenticationMessage = nil
        state = .signedIn
    }

    func expireSession() {
        authenticationMessage = "登录已失效，请重新登录。待上传记录会在登录原账号后继续同步。"
        state = .signedOut
    }

    func signOut() {
        TokenStore().clear()
        authenticationMessage = nil
        state = .signedOut
    }

}

enum SessionIdentity {
    static func owner(of token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["sub"] as? String
    }
}
