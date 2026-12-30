import Foundation
import Observation

nonisolated struct StoredAccount: Codable, Identifiable, Hashable {
    let id: String // "<accountID>@<host>"
    let host: String
    var username: String
    var displayName: String
    var avatar: String
    var handle: String { "@\(username)@\(host)" }
}

struct PendingLogin {
    let host: String
    let client: ClientApp
    let authorizeURL: URL
}

/// App-wide state: signed-in accounts, the active API client, and the current user.
@Observable
final class AppState {
    static let callbackScheme = "mastofree"
    static let redirectURI = "mastofree://oauth"
    private static let scopes = "read write follow push"

    private(set) var accounts: [StoredAccount] = []
    private(set) var currentID: String?
    private(set) var client: APIClient?

    var me: Account?
    var instance: Instance?
    /// Incremented after a post is published so timelines can refresh.
    var postCounter = 0
    /// The most recently changed status (favourite, boost, …), so every visible list can show it.
    var lastStatusUpdate: Status?

    var isLoggedIn: Bool { client != nil }

    /// The active client. Only call from views shown while logged in.
    var api: APIClient {
        client ?? APIClient(baseURL: URL(string: "https://invalid.example")!)
    }

    private enum Keys {
        static let accounts = "accounts"
        static let current = "currentAccount"
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Keys.accounts),
           let stored = try? JSONDecoder().decode([StoredAccount].self, from: data) {
            accounts = stored
        }
        let saved = UserDefaults.standard.string(forKey: Keys.current)
        activate(accounts.first { $0.id == saved } ?? accounts.first)
    }

    // MARK: Session

    private func activate(_ account: StoredAccount?) {
        me = nil
        instance = nil
        guard let account,
              let token = Keychain.get("token.\(account.id)"),
              let url = URL(string: "https://\(account.host)") else {
            client = nil
            currentID = nil
            return
        }
        currentID = account.id
        client = APIClient(baseURL: url, token: token)
        UserDefaults.standard.set(account.id, forKey: Keys.current)
    }

    /// Loads the current user and instance info. Signs out if the token is no longer valid.
    func restoreSession() async {
        guard let client, let id = currentID else { return }
        do {
            let account = try await client.verifyCredentials()
            guard id == currentID else { return }
            me = account
            if let index = accounts.firstIndex(where: { $0.id == id }) {
                accounts[index].username = account.username
                accounts[index].displayName = account.name
                accounts[index].avatar = account.avatar
                saveAccounts()
            }
        } catch let error as APIError where error.status == 401 {
            removeAccount(id)
            return
        } catch {
            // Offline or transient failure: keep the session and retry later.
        }
        if id == currentID { instance = try? await client.instance() }
    }

    func switchTo(_ id: String) {
        activate(accounts.first { $0.id == id })
    }

    func signOut(_ id: String) async {
        if let account = accounts.first(where: { $0.id == id }),
           let token = Keychain.get("token.\(id)"),
           let app = Self.storedClient(for: account.host),
           let url = URL(string: "https://\(account.host)") {
            // Best effort: revoke the token on the server.
            try? await APIClient(baseURL: url).sendVoid("POST", "/oauth/revoke", body: .json([
                "client_id": app.clientId,
                "client_secret": app.clientSecret,
                "token": token,
            ]))
        }
        removeAccount(id)
    }

    private func removeAccount(_ id: String) {
        Keychain.delete("token.\(id)")
        accounts.removeAll { $0.id == id }
        saveAccounts()
        if currentID == id || currentID == nil {
            activate(accounts.first)
        }
    }

    private func saveAccounts() {
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: Keys.accounts)
        }
    }

    // MARK: OAuth

    /// Normalizes user input such as "https://mastodon.social/" or "@me@mastodon.social" to a bare host.
    static func normalizeHost(_ input: String) -> String? {
        var host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = host.range(of: "://") { host = String(host[range.upperBound...]) }
        if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        host = String(host.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
        guard host.contains("."), !host.contains(" ") else { return nil }
        return host
    }

    private static func storedClient(for host: String) -> ClientApp? {
        // Keychain first; UserDefaults is a fallback so a failed Keychain write can't cause
        // a fresh app registration (which servers rate-limit strictly) on every sign-in attempt.
        let json = Keychain.get("client.\(host)") ?? UserDefaults.standard.string(forKey: "client.\(host)")
        guard let json else { return nil }
        return try? JSONDecoder.mastodon.decode(ClientApp.self, from: Data(json.utf8))
    }

    /// Registers the app with the instance (once per host) and builds the authorization URL.
    func beginLogin(instance input: String) async throws -> PendingLogin {
        guard let host = Self.normalizeHost(input), let base = URL(string: "https://\(host)") else {
            throw APIError(message: "Enter a valid server address, e.g. mastodon.social")
        }
        let clientApp: ClientApp
        if let existing = Self.storedClient(for: host) {
            clientApp = existing
        } else {
            clientApp = try await APIClient(baseURL: base).send("POST", "/api/v1/apps", body: .json([
                "client_name": "MastoFree",
                "redirect_uris": Self.redirectURI,
                "scopes": Self.scopes,
                "website": "https://github.com/maxbobse/mastoFree",
            ]))
            if let data = try? JSONEncoder().encode(clientApp), let json = String(data: data, encoding: .utf8) {
                Keychain.set(json, for: "client.\(host)")
                UserDefaults.standard.set(json, forKey: "client.\(host)")
            }
        }
        var components = URLComponents(url: base.appending(path: "oauth/authorize"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientApp.clientId),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
        ]
        guard let url = components?.url else { throw APIError(message: "Could not build the sign-in URL.") }
        return PendingLogin(host: host, client: clientApp, authorizeURL: url)
    }

    /// Exchanges the authorization code from the callback URL for an access token and signs in.
    func completeLogin(callback: URL, pending: PendingLogin) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error_description" })?.value {
            throw APIError(message: error)
        }
        guard let code = items.first(where: { $0.name == "code" })?.value,
              let base = URL(string: "https://\(pending.host)") else {
            throw APIError(message: "Sign-in was not completed.")
        }
        let token: OAuthToken = try await APIClient(baseURL: base).send("POST", "/oauth/token", body: .json([
            "grant_type": "authorization_code",
            "code": code,
            "client_id": pending.client.clientId,
            "client_secret": pending.client.clientSecret,
            "redirect_uri": Self.redirectURI,
            "scope": Self.scopes,
        ]))
        let account = try await APIClient(baseURL: base, token: token.accessToken).verifyCredentials()
        let stored = StoredAccount(
            id: "\(account.id)@\(pending.host)",
            host: pending.host,
            username: account.username,
            displayName: account.name,
            avatar: account.avatar
        )
        Keychain.set(token.accessToken, for: "token.\(stored.id)")
        accounts.removeAll { $0.id == stored.id }
        accounts.append(stored)
        saveAccounts()
        activate(stored)
        me = account
    }
}
