import SwiftUI

struct AccountRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate
    let account: Account

    var body: some View {
        Button { navigate(.account(account)) } label: {
            HStack(spacing: 12) {
                AvatarView(url: account.avatar)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name).font(theme.bodyFont.weight(.semibold)).lineLimit(1)
                    Text(account.handle).font(theme.secondaryFont).foregroundStyle(theme.secondaryText).lineLimit(1)
                    if !account.note.isEmpty {
                        Text(HTMLText.plain(account.note)).font(theme.captionFont).foregroundStyle(theme.secondaryText).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A paginated list of accounts (followers, blocks, follow requests, …).
struct AccountListView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let kind: AccountListKind
    @State private var model: PagedListModel<Account>
    @State private var errorMessage: String?
    @State private var relationships: [String: Relationship] = [:]
    @State private var pendingFollow: Set<String> = []

    init(kind: AccountListKind) {
        self.kind = kind
        _model = State(initialValue: PagedListModel { api in
            switch kind {
            case .followers(let id): try await api.followers(of: id)
            case .following(let id): try await api.following(of: id)
            case .blocks: try await api.blockedAccounts()
            case .mutes: try await api.mutedAccounts()
            case .followRequests: try await api.followRequests()
            case .favouritedBy(let id): try await api.favouritedBy(id)
            case .rebloggedBy(let id): try await api.rebloggedBy(id)
            case .suggestions: Page(items: try await api.suggestions().map(\.account), next: nil)
            }
        })
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.items) { account in
                    HStack {
                        AccountRow(account: account)
                        trailing(for: account)
                    }
                    .padding(theme.rowPadding)
                    .onAppear {
                        if account.id == model.items.last?.id { Task { await model.loadMore(app.api) } }
                    }
                    if theme.showsRowDividers { Divider().overlay(theme.separator) }
                }
                ListFooter(
                    model: model,
                    emptyTitle: "No Accounts",
                    emptySystemImage: "person.2",
                    emptyDescription: hidesListsOnRemoteServers
                        ? "This list may be empty or hidden by the account's server."
                        : nil
                )
            }
        }
        .themedBackground()
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayModeInline()
        .refreshable { await model.refresh(app.api) }
        .task { if !model.hasLoaded { await model.refresh(app.api) } }
        .task(id: model.items.count) { await loadRelationships() }
        .alert("MastoFree", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var hidesListsOnRemoteServers: Bool {
        switch kind {
        case .followers, .following: true
        default: false
        }
    }

    @ViewBuilder
    private func trailing(for account: Account) -> some View {
        switch kind {
        case .followRequests:
            HStack {
                Button("Accept") { act(account) { try await app.api.authorizeFollowRequest(account.id) } }
                    .buttonStyle(.borderedProminent)
                Button("Reject") { act(account) { try await app.api.rejectFollowRequest(account.id) } }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        case .blocks:
            Button("Unblock") { act(account) { _ = try await app.api.unblock(account.id) } }
                .buttonStyle(.bordered).controlSize(.small)
        case .mutes:
            Button("Unmute") { act(account) { _ = try await app.api.unmute(account.id) } }
                .buttonStyle(.bordered).controlSize(.small)
        case .suggestions:
            followButton(for: account)
        default:
            EmptyView()
        }
    }

    /// Follow / Following / Requested button that reflects the server's state and shows progress.
    @ViewBuilder
    private func followButton(for account: Account) -> some View {
        let relationship = relationships[account.id]
        let isBusy = pendingFollow.contains(account.id)
        let isFollowing = relationship?.following == true
        let isRequested = relationship?.requested == true
        Button {
            toggleFollow(account, currently: isFollowing || isRequested)
        } label: {
            HStack(spacing: 4) {
                if isBusy { ProgressView().controlSize(.mini) }
                Text(isFollowing ? "Following" : (isRequested ? "Requested" : "Follow"))
            }
            .frame(minWidth: 70)
        }
        .buttonStyle(.bordered)
        .tint(isFollowing || isRequested ? nil : theme.accent)
        .controlSize(.small)
        .disabled(isBusy)
        .sensoryFeedback(.success, trigger: isFollowing)
        .accessibilityLabel(isFollowing ? "Following \(account.name). Tap to unfollow." : "Follow \(account.name)")
    }

    private func toggleFollow(_ account: Account, currently following: Bool) {
        pendingFollow.insert(account.id)
        Task {
            defer { pendingFollow.remove(account.id) }
            do {
                relationships[account.id] = following
                    ? try await app.api.unfollow(account.id)
                    : try await app.api.follow(account.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func loadRelationships() async {
        guard case .suggestions = kind else { return }
        let missing = model.items.map(\.id).filter { relationships[$0] == nil }
        guard !missing.isEmpty,
              let loaded = try? await app.api.relationships(ids: missing) else { return }
        for relationship in loaded { relationships[relationship.id] = relationship }
    }

    private func act(_ account: Account, remove: Bool = true, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                if remove { model.remove(id: account.id) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
