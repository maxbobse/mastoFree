import Foundation

/// Everything needed to create or edit a status.
struct StatusDraft {
    var text: String
    var spoilerText: String = ""
    var visibility: StatusVisibility = .public
    var sensitive = false
    var mediaIDs: [String] = []
    var poll: PollDraft?
    var inReplyToID: String?
    var language: String?
}

struct PollDraft {
    var options: [String]
    var expiresIn: Int
    var multiple: Bool
}

enum TimelineFilter {
    case all, mentions
}

extension APIClient {
    // MARK: Instance

    func instance() async throws -> Instance {
        do {
            return try await get("/api/v2/instance")
        } catch {
            return try await get("/api/v1/instance")
        }
    }

    // MARK: Accounts

    func verifyCredentials() async throws -> Account { try await get("/api/v1/accounts/verify_credentials") }
    func account(_ id: String) async throws -> Account { try await get("/api/v1/accounts/\(id)") }

    func lookup(acct: String) async throws -> Account {
        try await get("/api/v1/accounts/lookup", [URLQueryItem(name: "acct", value: acct)])
    }

    func relationships(ids: [String]) async throws -> [Relationship] {
        try await get("/api/v1/accounts/relationships", ids.map { URLQueryItem(name: "id[]", value: $0) })
    }

    func follow(_ id: String, reblogs: Bool = true, notify: Bool = false) async throws -> Relationship {
        try await send("POST", "/api/v1/accounts/\(id)/follow", body: .json(["reblogs": reblogs, "notify": notify]))
    }

    func unfollow(_ id: String) async throws -> Relationship { try await send("POST", "/api/v1/accounts/\(id)/unfollow") }
    func block(_ id: String) async throws -> Relationship { try await send("POST", "/api/v1/accounts/\(id)/block") }
    func unblock(_ id: String) async throws -> Relationship { try await send("POST", "/api/v1/accounts/\(id)/unblock") }

    func mute(_ id: String, notifications: Bool = true) async throws -> Relationship {
        try await send("POST", "/api/v1/accounts/\(id)/mute", body: .json(["notifications": notifications]))
    }

    func unmute(_ id: String) async throws -> Relationship { try await send("POST", "/api/v1/accounts/\(id)/unmute") }

    func accountStatuses(id: String, excludeReplies: Bool = false, onlyMedia: Bool = false) async throws -> Page<Status> {
        try await page("/api/v1/accounts/\(id)/statuses", [
            URLQueryItem(name: "limit", value: "30"),
            queryItem("exclude_replies", excludeReplies),
            queryItem("only_media", onlyMedia),
        ])
    }

    func pinnedStatuses(id: String) async throws -> [Status] {
        try await get("/api/v1/accounts/\(id)/statuses", [queryItem("pinned", true)])
    }

    func followers(of id: String) async throws -> Page<Account> { try await page("/api/v1/accounts/\(id)/followers", [URLQueryItem(name: "limit", value: "40")]) }
    func following(of id: String) async throws -> Page<Account> { try await page("/api/v1/accounts/\(id)/following", [URLQueryItem(name: "limit", value: "40")]) }

    func updateCredentials(_ parts: [MultipartPart]) async throws -> Account {
        try await send("PATCH", "/api/v1/accounts/update_credentials", body: .multipart(parts))
    }

    func blockedAccounts() async throws -> Page<Account> { try await page("/api/v1/blocks") }
    func mutedAccounts() async throws -> Page<Account> { try await page("/api/v1/mutes") }
    func followRequests() async throws -> Page<Account> { try await page("/api/v1/follow_requests") }

    func authorizeFollowRequest(_ id: String) async throws {
        try await sendVoid("POST", "/api/v1/follow_requests/\(id)/authorize")
    }

    func rejectFollowRequest(_ id: String) async throws {
        try await sendVoid("POST", "/api/v1/follow_requests/\(id)/reject")
    }

    func suggestions() async throws -> [Suggestion] { try await get("/api/v2/suggestions", [URLQueryItem(name: "limit", value: "20")]) }

    // MARK: Timelines

    func homeTimeline() async throws -> Page<Status> { try await page("/api/v1/timelines/home", [URLQueryItem(name: "limit", value: "40")]) }

    func publicTimeline(local: Bool) async throws -> Page<Status> {
        try await page("/api/v1/timelines/public", [URLQueryItem(name: "limit", value: "40"), queryItem("local", local)])
    }

    func hashtagTimeline(_ tag: String) async throws -> Page<Status> {
        let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return try await page("/api/v1/timelines/tag/\(encoded)", [URLQueryItem(name: "limit", value: "40")])
    }

    func listTimeline(_ id: String) async throws -> Page<Status> {
        try await page("/api/v1/timelines/list/\(id)", [URLQueryItem(name: "limit", value: "40")])
    }

    func bookmarks() async throws -> Page<Status> { try await page("/api/v1/bookmarks") }
    func favourites() async throws -> Page<Status> { try await page("/api/v1/favourites") }

    func trendingStatuses() async throws -> Page<Status> { try await page("/api/v1/trends/statuses", [URLQueryItem(name: "limit", value: "20")]) }
    func trendingTags() async throws -> [Hashtag] { try await get("/api/v1/trends/tags", [URLQueryItem(name: "limit", value: "20")]) }

    // MARK: Statuses

    func status(_ id: String) async throws -> Status { try await get("/api/v1/statuses/\(id)") }
    func context(of id: String) async throws -> StatusContext { try await get("/api/v1/statuses/\(id)/context") }
    func source(of id: String) async throws -> StatusSource { try await get("/api/v1/statuses/\(id)/source") }

    private func body(for draft: StatusDraft) -> [String: Any] {
        var body: [String: Any] = [
            "status": draft.text,
            "visibility": draft.visibility.rawValue,
            "sensitive": draft.sensitive,
        ]
        if !draft.spoilerText.isEmpty { body["spoiler_text"] = draft.spoilerText }
        if !draft.mediaIDs.isEmpty { body["media_ids"] = draft.mediaIDs }
        if let poll = draft.poll {
            body["poll"] = ["options": poll.options, "expires_in": poll.expiresIn, "multiple": poll.multiple] as [String: Any]
        }
        if let reply = draft.inReplyToID { body["in_reply_to_id"] = reply }
        if let language = draft.language { body["language"] = language }
        return body
    }

    func post(_ draft: StatusDraft) async throws -> Status {
        // The idempotency key prevents duplicate posts if the request is retried.
        try await send("POST", "/api/v1/statuses", body: .json(body(for: draft)), headers: ["Idempotency-Key": UUID().uuidString])
    }

    func edit(_ id: String, with draft: StatusDraft) async throws -> Status {
        try await send("PUT", "/api/v1/statuses/\(id)", body: .json(body(for: draft)))
    }

    func deleteStatus(_ id: String) async throws { try await sendVoid("DELETE", "/api/v1/statuses/\(id)") }

    func favourite(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/favourite") }
    func unfavourite(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/unfavourite") }
    func reblog(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/reblog") }
    func unreblog(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/unreblog") }
    func bookmark(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/bookmark") }
    func unbookmark(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/unbookmark") }
    func pin(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/pin") }
    func unpin(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/unpin") }
    func muteConversation(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/mute") }
    func unmuteConversation(_ id: String) async throws -> Status { try await send("POST", "/api/v1/statuses/\(id)/unmute") }

    func favouritedBy(_ id: String) async throws -> Page<Account> { try await page("/api/v1/statuses/\(id)/favourited_by") }
    func rebloggedBy(_ id: String) async throws -> Page<Account> { try await page("/api/v1/statuses/\(id)/reblogged_by") }

    // MARK: Media & polls

    func uploadMedia(data: Data, filename: String, mimeType: String) async throws -> MediaAttachment {
        try await send("POST", "/api/v2/media", body: .multipart([.file("file", filename: filename, mimeType: mimeType, data: data)]))
    }

    func updateMedia(_ id: String, description: String) async throws -> MediaAttachment {
        try await send("PUT", "/api/v1/media/\(id)", body: .json(["description": description]))
    }

    func vote(pollID: String, choices: [Int]) async throws -> Poll {
        try await send("POST", "/api/v1/polls/\(pollID)/votes", body: .json(["choices": choices]))
    }

    func poll(_ id: String) async throws -> Poll { try await get("/api/v1/polls/\(id)") }

    // MARK: Notifications

    func notifications(filter: TimelineFilter) async throws -> Page<MastoNotification> {
        var query = [URLQueryItem(name: "limit", value: "30")]
        if filter == .mentions { query.append(URLQueryItem(name: "types[]", value: "mention")) }
        return try await page("/api/v1/notifications", query)
    }

    func clearNotifications() async throws { try await sendVoid("POST", "/api/v1/notifications/clear") }
    func dismissNotification(_ id: String) async throws { try await sendVoid("POST", "/api/v1/notifications/\(id)/dismiss") }

    // MARK: Search

    func search(_ query: String, type: String? = nil) async throws -> SearchResults {
        try await get("/api/v2/search", [
            URLQueryItem(name: "q", value: query),
            queryItem("type", type),
            queryItem("resolve", true),
            URLQueryItem(name: "limit", value: "20"),
        ].compactMap { $0 })
    }

    /// Hashtags matching a prefix; an empty prefix returns currently trending tags.
    func hashtagSuggestions(prefix: String) async throws -> [Hashtag] {
        let tags: [Hashtag]
        if prefix.isEmpty {
            tags = try await trendingTags()
        } else {
            let results: SearchResults = try await get("/api/v2/search", [
                URLQueryItem(name: "q", value: prefix),
                URLQueryItem(name: "type", value: "hashtags"),
                URLQueryItem(name: "limit", value: "12"),
            ])
            tags = results.hashtags
        }
        // Most popular (recent uses) first.
        return tags.sorted { $0.recentUses > $1.recentUses }
    }

    func searchFollowing(_ query: String) async throws -> [Account] {
        try await get("/api/v1/accounts/search", [
            URLQueryItem(name: "q", value: query),
            queryItem("following", true),
            URLQueryItem(name: "limit", value: "20"),
        ])
    }

    // MARK: Hashtags

    func tag(_ name: String) async throws -> Hashtag {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await get("/api/v1/tags/\(encoded)")
    }

    func followTag(_ name: String) async throws -> Hashtag {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await send("POST", "/api/v1/tags/\(encoded)/follow")
    }

    func unfollowTag(_ name: String) async throws -> Hashtag {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return try await send("POST", "/api/v1/tags/\(encoded)/unfollow")
    }

    func followedTags() async throws -> Page<Hashtag> { try await page("/api/v1/followed_tags") }

    // MARK: Lists

    func lists() async throws -> [MastoList] { try await get("/api/v1/lists") }

    func createList(title: String) async throws -> MastoList {
        try await send("POST", "/api/v1/lists", body: .json(["title": title]))
    }

    func updateList(_ id: String, title: String) async throws -> MastoList {
        try await send("PUT", "/api/v1/lists/\(id)", body: .json(["title": title]))
    }

    func deleteList(_ id: String) async throws { try await sendVoid("DELETE", "/api/v1/lists/\(id)") }

    func listAccounts(_ id: String) async throws -> Page<Account> {
        try await page("/api/v1/lists/\(id)/accounts", [URLQueryItem(name: "limit", value: "0")])
    }

    func addToList(_ id: String, accountIDs: [String]) async throws {
        try await sendVoid("POST", "/api/v1/lists/\(id)/accounts", body: .json(["account_ids": accountIDs]))
    }

    func removeFromList(_ id: String, accountIDs: [String]) async throws {
        try await sendVoid("DELETE", "/api/v1/lists/\(id)/accounts", body: .json(["account_ids": accountIDs]))
    }

    // MARK: Conversations (direct messages)

    func conversations() async throws -> Page<Conversation> { try await page("/api/v1/conversations") }
    func markConversationRead(_ id: String) async throws { try await sendVoid("POST", "/api/v1/conversations/\(id)/read") }
    func deleteConversation(_ id: String) async throws { try await sendVoid("DELETE", "/api/v1/conversations/\(id)") }

    // MARK: Reports

    func report(accountID: String, statusIDs: [String], comment: String, forward: Bool) async throws {
        try await sendVoid("POST", "/api/v1/reports", body: .json([
            "account_id": accountID,
            "status_ids": statusIDs,
            "comment": comment,
            "forward": forward,
        ]))
    }
}
