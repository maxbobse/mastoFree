import Foundation

// MARK: - Accounts

nonisolated struct Account: Decodable, Identifiable, Hashable {
    let id: String
    let username: String
    let acct: String
    var displayName: String
    let url: String
    var note: String
    let avatar: String
    let header: String
    var locked: Bool
    var bot: Bool?
    var discoverable: Bool?
    let createdAt: Date?
    var followersCount: Int
    var followingCount: Int
    var statusesCount: Int
    var fields: [ProfileField]?
    var emojis: [CustomEmoji]?
    var source: AccountSource?

    /// Display name with custom emoji shortcodes removed; falls back to the username.
    var name: String {
        var result = displayName
        for emoji in emojis ?? [] {
            result = result.replacingOccurrences(of: ":\(emoji.shortcode):", with: "")
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? username : result
    }

    /// Display name (or username) with custom emoji shortcodes left in place for `EmojiText`.
    var rawName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? username : trimmed
    }

    var handle: String { "@\(acct)" }
}

nonisolated struct ProfileField: Decodable, Hashable {
    var name: String
    var value: String
    var verifiedAt: Date?
}

nonisolated struct AccountSource: Decodable, Hashable {
    var note: String?
    var fields: [ProfileField]?
    var privacy: String?
    var sensitive: Bool?
    var language: String?
}

nonisolated struct CustomEmoji: Decodable, Hashable {
    let shortcode: String
    let url: String
    let staticUrl: String?
}

nonisolated struct Relationship: Decodable, Identifiable, Hashable {
    let id: String
    var following: Bool
    var showingReblogs: Bool?
    var notifying: Bool?
    var followedBy: Bool
    var blocking: Bool
    var blockedBy: Bool?
    var muting: Bool
    var mutingNotifications: Bool?
    var requested: Bool
    var domainBlocking: Bool?
    var endorsed: Bool?
    var note: String?
}

// MARK: - Statuses

nonisolated enum StatusVisibility: String, Decodable, CaseIterable, Identifiable, Hashable {
    case `public`
    case unlisted
    case `private`
    case direct

    var id: String { rawValue }

    var title: String {
        switch self {
        case .public: "Public"
        case .unlisted: "Quiet public"
        case .private: "Followers only"
        case .direct: "Mentioned people only"
        }
    }

    var systemImage: String {
        switch self {
        case .public: "globe"
        case .unlisted: "moon"
        case .private: "lock"
        case .direct: "envelope"
        }
    }
}

/// Boxes a value so a struct can (indirectly) contain itself, e.g. `Status.reblog`.
nonisolated final class Indirect<T: Decodable & Hashable>: Decodable, Hashable {
    let value: T
    init(_ value: T) { self.value = value }
    required init(from decoder: Decoder) throws { value = try T(from: decoder) }
    static func == (lhs: Indirect<T>, rhs: Indirect<T>) -> Bool { lhs.value == rhs.value }
    func hash(into hasher: inout Hasher) { hasher.combine(value) }
}

nonisolated struct Status: Decodable, Identifiable, Hashable {
    let id: String
    let uri: String?
    let createdAt: Date
    var editedAt: Date?
    var account: Account
    var content: String
    var visibility: StatusVisibility
    var sensitive: Bool
    var spoilerText: String
    var mediaAttachments: [MediaAttachment]
    var mentions: [Mention]
    var tags: [StatusTag]
    var emojis: [CustomEmoji]?
    var reblogsCount: Int
    var favouritesCount: Int
    var repliesCount: Int
    let url: String?
    let inReplyToId: String?
    let inReplyToAccountId: String?
    var reblog: Indirect<Status>?
    var poll: Poll?
    var card: Card?
    var language: String?
    var favourited: Bool?
    var reblogged: Bool?
    var muted: Bool?
    var bookmarked: Bool?
    var pinned: Bool?

    /// The status that should be shown: the boosted status if this is a boost, otherwise itself.
    var displayStatus: Status { reblog?.value ?? self }

    /// Applies a change to the displayed status, keeping a boost wrapper intact.
    func updatingDisplay(_ change: (inout Status) -> Void) -> Status {
        var copy = self
        if let inner = reblog?.value {
            var updated = inner
            change(&updated)
            copy.reblog = Indirect(updated)
        } else {
            change(&copy)
        }
        return copy
    }
}

nonisolated struct Mention: Decodable, Hashable {
    let id: String
    let username: String
    let url: String
    let acct: String
}

nonisolated struct StatusTag: Decodable, Hashable {
    let name: String
    let url: String
}

nonisolated struct MediaAttachment: Decodable, Identifiable, Hashable {
    let id: String
    let type: String
    let url: String?
    let previewUrl: String?
    let remoteUrl: String?
    let description: String?
    let blurhash: String?
    let meta: MediaMeta?

    /// Width / height of the original media, when the server provides it.
    var aspectRatio: CGFloat? {
        guard let size = meta?.original ?? meta?.small else { return nil }
        if let aspect = size.aspect, aspect > 0 { return CGFloat(aspect) }
        if let width = size.width, let height = size.height, width > 0, height > 0 {
            return CGFloat(width) / CGFloat(height)
        }
        return nil
    }

    var isVideo: Bool { type == "video" || type == "gifv" }
    var displayURL: URL? { URL(string: previewUrl ?? url ?? remoteUrl ?? "") }
    var fullURL: URL? { URL(string: url ?? remoteUrl ?? "") }
}

nonisolated struct MediaMeta: Decodable, Hashable {
    var original: MediaSize?
    var small: MediaSize?
}

nonisolated struct MediaSize: Decodable, Hashable {
    var width: Int?
    var height: Int?
    var aspect: Double?
}

nonisolated struct Poll: Decodable, Identifiable, Hashable {
    let id: String
    let expiresAt: Date?
    var expired: Bool
    let multiple: Bool
    var votesCount: Int
    var votersCount: Int?
    var voted: Bool?
    var ownVotes: [Int]?
    var options: [PollOption]
}

nonisolated struct PollOption: Decodable, Hashable {
    let title: String
    let votesCount: Int?
}

nonisolated struct Card: Decodable, Hashable {
    let url: String
    let title: String
    let description: String
    let type: String?
    let image: String?
    let providerName: String?
    let authorName: String?
}

nonisolated struct StatusContext: Decodable {
    let ancestors: [Status]
    let descendants: [Status]
}

nonisolated struct StatusSource: Decodable {
    let id: String
    let text: String
    let spoilerText: String
}

// MARK: - Misc

nonisolated struct Hashtag: Decodable, Identifiable, Hashable {
    let name: String
    let url: String
    let history: [TagHistory]?
    let following: Bool?
    var id: String { name }

    /// Number of uses over the last two days, for trending display.
    var recentUses: Int {
        (history ?? []).prefix(2).reduce(0) { $0 + (Int($1.uses) ?? 0) }
    }
}

nonisolated struct TagHistory: Decodable, Hashable {
    let day: String
    let uses: String
    let accounts: String
}

nonisolated struct MastoNotification: Decodable, Identifiable, Hashable {
    let id: String
    let type: String
    let createdAt: Date
    let account: Account
    var status: Status?
}

nonisolated struct MastoList: Decodable, Identifiable, Hashable {
    let id: String
    var title: String
    var repliesPolicy: String?
    var exclusive: Bool?
}

nonisolated struct Conversation: Decodable, Identifiable, Hashable {
    let id: String
    var unread: Bool
    let accounts: [Account]
    var lastStatus: Status?
}

nonisolated struct SearchResults: Decodable {
    let accounts: [Account]
    let statuses: [Status]
    let hashtags: [Hashtag]
}

nonisolated struct Suggestion: Decodable, Identifiable, Hashable {
    let source: String?
    let account: Account
    var id: String { account.id }
}

// MARK: - Instance

nonisolated struct Instance: Decodable, Hashable {
    let domain: String?
    let title: String
    let version: String
    let description: String?
    let configuration: InstanceConfiguration?

    var maxCharacters: Int { configuration?.statuses?.maxCharacters ?? 500 }
    var maxMedia: Int { configuration?.statuses?.maxMediaAttachments ?? 4 }
    var maxPollOptions: Int { configuration?.polls?.maxOptions ?? 4 }
}

nonisolated struct InstanceConfiguration: Decodable, Hashable {
    let statuses: StatusesConfiguration?
    let polls: PollsConfiguration?
}

nonisolated struct StatusesConfiguration: Decodable, Hashable {
    let maxCharacters: Int?
    let maxMediaAttachments: Int?
}

nonisolated struct PollsConfiguration: Decodable, Hashable {
    let maxOptions: Int?
    let maxCharactersPerOption: Int?
    let minExpiration: Int?
    let maxExpiration: Int?
}

// MARK: - OAuth

nonisolated struct ClientApp: Codable {
    let clientId: String
    let clientSecret: String
}

nonisolated struct OAuthToken: Decodable {
    let accessToken: String
    let tokenType: String
    let scope: String?
}

// MARK: - Decoding

extension JSONDecoder {
    /// Decoder configured for the Mastodon API (snake_case keys, ISO 8601 dates).
    static let mastodon: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle()) {
                return date
            }
            if let date = try? Date(string, strategy: Date.ISO8601FormatStyle().year().month().day()) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognized date: \(string)")
        }
        return decoder
    }()
}
