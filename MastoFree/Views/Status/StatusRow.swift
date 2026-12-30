import SwiftUI

/// A single post in a timeline or conversation, including its actions.
struct StatusRow: View {
    enum Style { case timeline, detail }

    /// The status as delivered by the API; may be a boost wrapper.
    let status: Status
    var style: Style = .timeline
    var onChange: (Status) -> Void = { _ in }
    var onDelete: () -> Void = {}

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate
    @Environment(\.compose) private var compose

    @State private var revealed = false
    @State private var confirmDelete = false
    @State private var confirmBlock = false
    @State private var showReport = false
    @State private var alertMessage: String?

    private var shown: Status { status.displayStatus }
    private var isMine: Bool { shown.account.id == app.me?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.contentSpacing) {
            if status.reblog != nil { boostHeader }
            if shown.inReplyToId != nil, style == .timeline { replyHeader }

            HStack(alignment: .top, spacing: 10) {
                Button { navigate(.account(shown.account)) } label: {
                    AvatarView(url: shown.account.avatar)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: theme.contentSpacing) {
                    header
                    contentBlock
                    if style == .detail { detailMetadata }
                    actionBar
                }
            }
        }
        .padding(theme.rowPadding)
        .contentShape(Rectangle())
        .onTapGesture {
            if style == .timeline { navigate(.status(shown)) }
        }
        .accessibilityElement(children: .contain)
        .confirmationDialog("Delete this post?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        }
        .confirmationDialog("Block \(shown.account.name)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                perform("blocked") { _ = try await app.api.block(shown.account.id) }
            }
        }
        .sheet(isPresented: $showReport) {
            ReportView(account: shown.account, status: shown)
        }
        .alert("MastoFree", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: Pieces

    private var boostHeader: some View {
        Button { navigate(.account(status.account)) } label: {
            Label("\(status.account.name) boosted", systemImage: "arrow.2.squarepath")
                .font(theme.captionFont)
                .foregroundStyle(theme.secondaryText)
        }
        .buttonStyle(.plain)
    }

    private var replyHeader: some View {
        Label("Reply", systemImage: "arrowshape.turn.up.left")
            .font(theme.captionFont)
            .foregroundStyle(theme.secondaryText)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                EmojiText(shown.account.rawName, emojis: shown.account.emojis ?? [])
                    .font(theme.bodyFont.weight(.semibold))
                    .lineLimit(1)
                Text(shown.account.handle)
                    .font(theme.secondaryFont)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if style == .timeline {
                // Clamp to now: a server clock slightly ahead would read "in 0 sec".
                Text(min(shown.createdAt, .now).formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                    .font(theme.secondaryFont)
                    .foregroundStyle(theme.secondaryText)
            }
            Image(systemName: shown.visibility.systemImage)
                .font(theme.captionFont)
                .foregroundStyle(theme.secondaryText)
                .accessibilityLabel(shown.visibility.title)
        }
    }

    @ViewBuilder
    private var contentBlock: some View {
        if !shown.spoilerText.isEmpty {
            Text(shown.spoilerText).font(theme.bodyFont.weight(.semibold))
            Button(revealed ? "Show Less" : "Show More") {
                withAnimation { revealed.toggle() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        if shown.spoilerText.isEmpty || revealed {
            if !shown.content.isEmpty {
                EmojiText(HTMLText.attributed(shown.content), emojis: shown.emojis ?? [])
                    .font(style == .detail ? theme.detailBodyFont : theme.bodyFont)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.openURL, OpenURLAction(handler: handleLink))
                    .textSelection(.enabled)
            }
            if !shown.mediaAttachments.isEmpty {
                MediaGridView(attachments: shown.mediaAttachments, sensitive: shown.sensitive)
            }
            if let poll = shown.poll {
                PollView(poll: poll) { updated in
                    onChange(status.updatingDisplay { $0.poll = updated })
                }
            }
            if let card = shown.card, shown.mediaAttachments.isEmpty, shown.poll == nil {
                LinkCardView(card: card)
            }
        }
    }

    private var detailMetadata: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(shown.createdAt.formatted(date: .long, time: .shortened)
                 + (shown.editedAt != nil ? " · Edited" : ""))
                .font(theme.captionFont)
                .foregroundStyle(theme.secondaryText)
            HStack(spacing: 16) {
                Button("^[\(shown.reblogsCount) boost](inflect: true)") { navigate(.accounts(.rebloggedBy(shown.id))) }
                Button("^[\(shown.favouritesCount) favourite](inflect: true)") { navigate(.accounts(.favouritedBy(shown.id))) }
            }
            .font(theme.captionFont)
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryText)
        }
    }

    private var actionBar: some View {
        HStack {
            actionButton("bubble.left", count: shown.repliesCount, label: "Reply") {
                compose(ComposeContext(replyTo: shown))
            }
            Spacer()
            actionButton(
                "arrow.2.squarepath", count: shown.reblogsCount, label: shown.reblogged == true ? "Undo Boost" : "Boost",
                active: shown.reblogged == true, color: theme.boostColor
            ) { toggleBoost() }
            .disabled(!canBoost)
            Spacer()
            actionButton(
                shown.favourited == true ? "star.fill" : "star", count: shown.favouritesCount,
                label: shown.favourited == true ? "Remove Favourite" : "Favourite",
                active: shown.favourited == true, color: theme.favouriteColor
            ) { toggleFavourite() }
            Spacer()
            actionButton(
                shown.bookmarked == true ? "bookmark.fill" : "bookmark", count: nil,
                label: shown.bookmarked == true ? "Remove Bookmark" : "Bookmark",
                active: shown.bookmarked == true, color: theme.bookmarkColor
            ) { toggleBookmark() }
            Spacer()
            moreMenu
        }
        .font(theme.secondaryFont)
        .padding(.top, 2)
    }

    private var canBoost: Bool {
        shown.visibility == .public || shown.visibility == .unlisted || isMine
    }

    private func actionButton(
        _ systemImage: String,
        count: Int?,
        label: String,
        active: Bool = false,
        color: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                if let count, count > 0, style == .timeline {
                    Text(count.formatted(.number.notation(.compactName)))
                        .font(theme.captionFont)
                }
            }
            .foregroundStyle(active ? (color ?? theme.accent) : theme.secondaryText)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var moreMenu: some View {
        Menu {
            if let url = URL(string: shown.url ?? "") {
                ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                Button("Copy Link", systemImage: "link") { copyToPasteboard(url.absoluteString) }
                Link(destination: url) { Label("Open in Browser", systemImage: "safari") }
            }
            Divider()
            Button(shown.muted == true ? "Unmute Conversation" : "Mute Conversation", systemImage: "bell.slash") {
                toggleMuteConversation()
            }
            if isMine {
                Button("Edit", systemImage: "pencil") { compose(ComposeContext(editing: shown)) }
                Button(shown.pinned == true ? "Unpin from Profile" : "Pin to Profile", systemImage: "pin") { togglePin() }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } else {
                Button("Mute @\(shown.account.acct)", systemImage: "speaker.slash") {
                    perform("muted") { _ = try await app.api.mute(shown.account.id) }
                }
                Button("Block @\(shown.account.acct)", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                Button("Report", systemImage: "flag", role: .destructive) { showReport = true }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(theme.secondaryText)
                .frame(minWidth: 28, minHeight: 28)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }

    // MARK: Links

    private func handleLink(_ url: URL) -> OpenURLAction.Result {
        let absolute = url.absoluteString
        if let mention = shown.mentions.first(where: { $0.url == absolute }) {
            navigate(.accountID(mention.id))
            return .handled
        }
        if let tag = shown.tags.first(where: { $0.url == absolute }) {
            navigate(.hashtag(tag.name))
            return .handled
        }
        if url.pathComponents.count >= 3, url.pathComponents[url.pathComponents.count - 2] == "tags" {
            navigate(.hashtag(url.lastPathComponent))
            return .handled
        }
        return .systemAction
    }

    // MARK: Actions

    private func copyToPasteboard(_ string: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = string
        #endif
    }

    /// Optimistically applies a change, then reconciles with the server (or reverts on failure).
    private func mutate(
        optimistic: @escaping (inout Status) -> Void,
        request: @escaping () async throws -> Status
    ) {
        let original = status
        let optimisticStatus = original.updatingDisplay(optimistic)
        publish(optimisticStatus)
        Task {
            do {
                var result = try await request().displayStatus
                // Remote servers can return stale counters right after an action; keep ours.
                result.favouritesCount = optimisticStatus.displayStatus.favouritesCount
                result.reblogsCount = optimisticStatus.displayStatus.reblogsCount
                publish(original.updatingDisplay { $0 = result })
            } catch {
                publish(original)
                alertMessage = error.localizedDescription
            }
        }
    }

    /// Updates this row's list and tells every other visible list about the change.
    private func publish(_ updated: Status) {
        onChange(updated)
        app.lastStatusUpdate = updated.displayStatus
    }

    private func toggleFavourite() {
        let id = shown.id
        let was = shown.favourited == true
        mutate(optimistic: {
            $0.favourited = !was
            $0.favouritesCount = max(0, $0.favouritesCount + (was ? -1 : 1))
        }, request: { was ? try await app.api.unfavourite(id) : try await app.api.favourite(id) })
    }

    private func toggleBoost() {
        let id = shown.id
        let was = shown.reblogged == true
        mutate(optimistic: {
            $0.reblogged = !was
            $0.reblogsCount = max(0, $0.reblogsCount + (was ? -1 : 1))
        }, request: { was ? try await app.api.unreblog(id) : try await app.api.reblog(id) })
    }

    private func toggleBookmark() {
        let id = shown.id
        let was = shown.bookmarked == true
        mutate(optimistic: { $0.bookmarked = !was },
               request: { was ? try await app.api.unbookmark(id) : try await app.api.bookmark(id) })
    }

    private func togglePin() {
        let id = shown.id
        let was = shown.pinned == true
        mutate(optimistic: { $0.pinned = !was },
               request: { was ? try await app.api.unpin(id) : try await app.api.pin(id) })
    }

    private func toggleMuteConversation() {
        let id = shown.id
        let was = shown.muted == true
        mutate(optimistic: { $0.muted = !was },
               request: { was ? try await app.api.unmuteConversation(id) : try await app.api.muteConversation(id) })
    }

    private func delete() {
        let id = shown.id
        Task {
            do {
                try await app.api.deleteStatus(id)
                onDelete()
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func perform(_ done: String, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                alertMessage = "Account \(done)."
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }
}

#if canImport(UIKit)
import UIKit
#endif
