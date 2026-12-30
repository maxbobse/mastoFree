import SwiftUI

struct ProfileView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case posts = "Posts", replies = "Replies", media = "Media"
        var id: String { rawValue }
    }

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate

    private let accountID: String
    @State private var account: Account?
    @State private var relationship: Relationship?
    @State private var tab: Tab = .posts
    @State private var posts: PagedListModel<Status>
    @State private var replies: PagedListModel<Status>
    @State private var media: PagedListModel<Status>
    @State private var pinned: [Status] = []
    @State private var showEdit = false
    @State private var showReport = false
    @State private var errorMessage: String?
    @State private var loadError: String?

    init(account: Account) {
        self.init(accountID: account.id, account: account)
    }

    init(accountID: String) {
        self.init(accountID: accountID, account: nil)
    }

    private init(accountID: String, account: Account?) {
        self.accountID = accountID
        _account = State(initialValue: account)
        _posts = State(initialValue: PagedListModel { try await $0.accountStatuses(id: accountID, excludeReplies: true) })
        _replies = State(initialValue: PagedListModel { try await $0.accountStatuses(id: accountID) })
        _media = State(initialValue: PagedListModel { try await $0.accountStatuses(id: accountID, onlyMedia: true) })
    }

    private var isSelf: Bool { accountID == app.me?.id }

    private var currentModel: PagedListModel<Status> {
        switch tab {
        case .posts: posts
        case .replies: replies
        case .media: media
        }
    }

    var body: some View {
        Group {
            if let account {
                StatusListView(model: currentModel) {
                    VStack(spacing: 0) {
                        profileHeader(account)
                        if tab == .posts, !pinned.isEmpty {
                            ForEach(pinned) { status in
                                StatusRow(status: status, onChange: { updated in
                                    if let index = pinned.firstIndex(where: { $0.id == updated.id }) { pinned[index] = updated }
                                })
                                .overlay(alignment: .topTrailing) {
                                    Label("Pinned", systemImage: "pin.fill")
                                        .font(theme.captionFont)
                                        .foregroundStyle(theme.secondaryText)
                                        .padding(.trailing, theme.rowPadding)
                                        .padding(.top, 2)
                                }
                                Divider().overlay(theme.separator)
                            }
                        }
                    }
                }
                // A distinct identity per tab gives each list its own view, so switching
                // tabs always shows (and loads) the selected model.
                .id(tab)
            } else if let loadError {
                ContentUnavailableView("Couldn't Load Profile", systemImage: "person.crop.circle.badge.exclamationmark", description: Text(loadError))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(account?.name ?? "Profile")
        .navigationBarTitleDisplayModeInline()
        .toolbar { toolbarContent }
        .sheet(isPresented: $showEdit) {
            if let account {
                EditProfileView(account: account) { updated in
                    self.account = updated
                    app.me = updated
                }
            }
        }
        .sheet(isPresented: $showReport) {
            if let account { ReportView(account: account) }
        }
        .alert("MastoFree", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task { await load() }
    }

    // MARK: Header

    private func profileHeader(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: theme.contentSpacing * 2) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: URL(string: account.header)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(theme.accent.opacity(0.25))
                    }
                }
                .frame(height: 130)
                .frame(maxWidth: .infinity)
                .clipped()

                AvatarView(url: account.avatar, size: 80)
                    .overlay {
                        if theme.avatarShape == .circle {
                            Circle().strokeBorder(theme.background ?? Color(.systemBackground), lineWidth: 4)
                        }
                    }
                    .padding(.leading, theme.rowPadding)
                    .offset(y: 40)
            }
            .padding(.bottom, 40)

            VStack(alignment: .leading, spacing: theme.contentSpacing) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.name).font(theme.titleFont)
                        Text(account.handle).font(theme.secondaryFont).foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                    relationshipButton
                }

                HStack(spacing: 6) {
                    if account.locked { Label("Locked", systemImage: "lock.fill") }
                    if account.bot == true { Label("Bot", systemImage: "gearshape.2") }
                    if relationship?.followedBy == true { Text("Follows you") }
                    if relationship?.muting == true { Label("Muted", systemImage: "speaker.slash") }
                    if relationship?.blocking == true { Label("Blocked", systemImage: "hand.raised") }
                }
                .font(theme.captionFont)
                .foregroundStyle(theme.secondaryText)

                if !account.note.isEmpty {
                    Text(HTMLText.attributed(account.note))
                        .font(theme.bodyFont)
                        .environment(\.openURL, OpenURLAction(handler: { url in
                            if url.pathComponents.count >= 3, url.pathComponents[url.pathComponents.count - 2] == "tags" {
                                navigate(.hashtag(url.lastPathComponent))
                                return .handled
                            }
                            return .systemAction
                        }))
                }

                ForEach(Array((account.fields ?? []).enumerated()), id: \.offset) { _, field in
                    HStack(alignment: .firstTextBaseline) {
                        Text(field.name)
                            .font(theme.secondaryFont.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 90, alignment: .leading)
                        Text(HTMLText.attributed(field.value)).font(theme.secondaryFont)
                        if field.verifiedAt != nil {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(theme.boostColor)
                                .accessibilityLabel("Verified")
                        }
                    }
                }

                HStack(spacing: 20) {
                    statButton("\(account.statusesCount)", "Posts") {}
                    statButton("\(account.followingCount)", "Following") { navigate(.accounts(.following(account.id))) }
                    statButton("\(account.followersCount)", "Followers") { navigate(.accounts(.followers(account.id))) }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, theme.rowPadding)

            Picker("Content", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, theme.rowPadding)
            .padding(.bottom, 8)
        }
    }

    private func statButton(_ value: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(value).fontWeight(.semibold)
                Text(title).foregroundStyle(theme.secondaryText)
            }
            .font(theme.secondaryFont)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var relationshipButton: some View {
        if isSelf {
            Button("Edit Profile") { showEdit = true }
                .buttonStyle(.bordered)
        } else if let relationship {
            if relationship.blocking {
                Button("Unblock") { update { try await app.api.unblock(accountID) } }
                    .buttonStyle(.bordered)
            } else if relationship.following {
                Button("Following") { update { try await app.api.unfollow(accountID) } }
                    .buttonStyle(.bordered)
            } else if relationship.requested {
                Button("Requested") { update { try await app.api.unfollow(accountID) } }
                    .buttonStyle(.bordered)
            } else {
                Button("Follow") { update { try await app.api.follow(accountID) } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                if isSelf {
                    Button("Edit Profile", systemImage: "pencil") { showEdit = true }
                    Divider()
                    Button("Bookmarks", systemImage: "bookmark") { navigate(.bookmarks) }
                    Button("Favourites", systemImage: "star") { navigate(.favourites) }
                    Button("Lists", systemImage: "list.bullet") { navigate(.lists) }
                    Button("Direct Messages", systemImage: "envelope") { navigate(.conversations) }
                    Button("Follow Requests", systemImage: "person.badge.plus") { navigate(.accounts(.followRequests)) }
                    Button("Suggested People", systemImage: "person.2") { navigate(.accounts(.suggestions)) }
                    Button("Muted Accounts", systemImage: "speaker.slash") { navigate(.accounts(.mutes)) }
                    Button("Blocked Accounts", systemImage: "hand.raised") { navigate(.accounts(.blocks)) }
                    Divider()
                    Button("Appearance", systemImage: "paintpalette") { navigate(.appearance) }
                    Button("Settings", systemImage: "gearshape") { navigate(.settings) }
                } else if let account {
                    if let url = URL(string: account.url) {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                        Link(destination: url) { Label("Open in Browser", systemImage: "safari") }
                    }
                    if let relationship {
                        if relationship.following {
                            Button(relationship.notifying == true ? "Turn Off Notifications" : "Notify on New Posts",
                                   systemImage: relationship.notifying == true ? "bell.slash" : "bell") {
                                update { try await app.api.follow(accountID, reblogs: relationship.showingReblogs ?? true, notify: !(relationship.notifying ?? false)) }
                            }
                            Button(relationship.showingReblogs == false ? "Show Boosts" : "Hide Boosts", systemImage: "arrow.2.squarepath") {
                                update { try await app.api.follow(accountID, reblogs: !(relationship.showingReblogs ?? true), notify: relationship.notifying ?? false) }
                            }
                        }
                        Button(relationship.muting ? "Unmute" : "Mute", systemImage: "speaker.slash") {
                            update { relationship.muting ? try await app.api.unmute(accountID) : try await app.api.mute(accountID) }
                        }
                        Button(relationship.blocking ? "Unblock" : "Block", systemImage: "hand.raised", role: .destructive) {
                            update { relationship.blocking ? try await app.api.unblock(accountID) : try await app.api.block(accountID) }
                        }
                    }
                    Button("Report", systemImage: "flag", role: .destructive) { showReport = true }
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
        if isSelf { ComposeToolbarButton() }
    }

    // MARK: Data

    private func load() async {
        do {
            // For your own profile use verify_credentials: it includes the editable source and fresh counts.
            let fresh = isSelf ? try await app.api.verifyCredentials() : try await app.api.account(accountID)
            account = fresh
            if isSelf { app.me = fresh }
        } catch {
            if account == nil { loadError = error.localizedDescription }
        }
        if !isSelf {
            relationship = try? await app.api.relationships(ids: [accountID]).first
        }
        pinned = (try? await app.api.pinnedStatuses(id: accountID)) ?? []
    }

    private func update(_ work: @escaping () async throws -> Relationship) {
        Task {
            do { relationship = try await work() } catch { errorMessage = error.localizedDescription }
        }
    }
}
