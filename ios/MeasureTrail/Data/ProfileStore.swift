import Foundation
import Observation

@Observable
@MainActor
final class ProfileStore {
    static let shared = ProfileStore()
    private static let key = "cachedAccountProfile"
    private(set) var profile: APIClient.ProfileResponse?
    private(set) var lastError: String?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            profile = try? JSONDecoder().decode(APIClient.ProfileResponse.self, from: data)
        }
    }

    func apply(_ profile: APIClient.ProfileResponse) {
        lastError = nil
        self.profile = profile
        WeightUnit.save(profile.preferredUnit)
        if let data = try? JSONEncoder().encode(profile) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    func clear() {
        profile = nil
        lastError = nil
        UserDefaults.standard.removeObject(forKey: Self.key)
        UserDefaults.standard.removeObject(forKey: "preferredWeightUnit")
    }

    func refresh() async {
        guard let session = TokenStore().session() else { return }
        let owner = UserDefaults.standard.string(forKey: "cachedAccountOwner")
        do {
            let profile = try await APIClient().profile(accessToken: session.accessToken)
            guard TokenStore().hasSession, UserDefaults.standard.string(forKey: "cachedAccountOwner") == owner else { return }
            apply(profile)
        } catch { lastError = error.localizedDescription }
    }
}
