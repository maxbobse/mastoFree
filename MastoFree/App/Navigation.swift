import SwiftUI

enum AccountListKind: Hashable {
    case followers(String)
    case following(String)
    case blocks
    case mutes
    case followRequests
    case favouritedBy(String)
    case rebloggedBy(String)
    case suggestions

    var title: String {
        switch self {
        case .followers: "Followers"
        case .following: "Following"
        case .blocks: "Blocked Accounts"
        case .mutes: "Muted Accounts"
        case .followRequests: "Follow Requests"
        case .favouritedBy: "Favourited By"
        case .rebloggedBy: "Boosted By"
        case .suggestions: "Suggested People"
        }
    }
}

enum Route: Hashable {
    case account(Account)
    case accountID(String)
    case status(Status)
    case hashtag(String)
    case accounts(AccountListKind)
    case list(MastoList)
    case listMembers(MastoList)
    case bookmarks
    case favourites
    case conversations
    case lists
    case settings
    case appearance
}

struct ComposeContext: Identifiable {
    let id = UUID()
    var replyTo: Status?
    var editing: Status?
    var prefill = ""
}

extension EnvironmentValues {
    /// Pushes a route onto the current tab's navigation stack.
    @Entry var navigate: (Route) -> Void = { _ in }
    /// Presents the compose sheet.
    @Entry var compose: (ComposeContext) -> Void = { _ in }
}

struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { route in
            switch route {
            case .account(let account): ProfileView(account: account)
            case .accountID(let id): ProfileView(accountID: id)
            case .status(let status): StatusDetailView(status: status)
            case .hashtag(let tag): HashtagTimelineView(tag: tag)
            case .accounts(let kind): AccountListView(kind: kind)
            case .list(let list): StatusCollectionView(title: list.title) { try await $0.listTimeline(list.id) }
            case .listMembers(let list): ListMembersView(list: list)
            case .bookmarks: StatusCollectionView(title: "Bookmarks") { try await $0.bookmarks() }
            case .favourites: StatusCollectionView(title: "Favourites") { try await $0.favourites() }
            case .conversations: ConversationsView()
            case .lists: ListsView()
            case .settings: SettingsView()
            case .appearance: AppearanceView()
            }
        }
    }
}

/// A navigation stack that owns its path and exposes `navigate` to its content.
struct TabStack<Content: View>: View {
    @State private var path = NavigationPath()
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack(path: $path) {
            content
                .modifier(RouteDestinations())
        }
        .environment(\.navigate, { path.append($0) })
    }
}
