import SwiftUI

/// A scrolling, paginated list of statuses with pull-to-refresh and optional header content.
struct StatusListView<Header: View>: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let model: PagedListModel<Status>
    @ViewBuilder var header: Header

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                header
                ForEach(model.items) { status in
                    StatusRow(
                        status: status,
                        onChange: { model.replace($0) },
                        onDelete: { model.remove(id: status.id) }
                    )
                    .onAppear {
                        if status.id == model.items.last?.id {
                            Task { await model.loadMore(app.api) }
                        }
                    }
                    if theme.showsRowDividers { Divider().overlay(theme.separator) }
                }
                ListFooter(model: model, emptyTitle: "No Posts", emptySystemImage: "text.bubble")
            }
        }
        .themedBackground()
        .refreshable { await model.refresh(app.api) }
        .task(id: ObjectIdentifier(model)) {
            if !model.hasLoaded { await model.refresh(app.api) }
        }
    }
}

extension StatusListView where Header == EmptyView {
    init(model: PagedListModel<Status>) {
        self.init(model: model) { EmptyView() }
    }
}

/// Loading, error, and empty states shown beneath a paged list.
struct ListFooter<Item: Identifiable & Decodable>: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let model: PagedListModel<Item>
    var emptyTitle: String
    var emptySystemImage: String

    var body: some View {
        if model.isLoading && model.items.isEmpty {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else if let message = model.errorMessage, model.items.isEmpty {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await model.refresh(app.api) } }
            }
        } else if model.hasLoaded && model.items.isEmpty {
            ContentUnavailableView(emptyTitle, systemImage: emptySystemImage)
                .padding(.top, 40)
        } else if model.isLoading {
            ProgressView().frame(maxWidth: .infinity).padding()
        }
    }
}

struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var model = PagedListModel<Status> { try await $0.homeTimeline() }

    var body: some View {
        StatusListView(model: model)
            .navigationTitle("Home")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Menu {
                        Button("Lists", systemImage: "list.bullet") { navigate(.lists) }
                        Button("Direct Messages", systemImage: "envelope") { navigate(.conversations) }
                        Button("Bookmarks", systemImage: "bookmark") { navigate(.bookmarks) }
                        Button("Favourites", systemImage: "star") { navigate(.favourites) }
                    } label: {
                        Label("More", systemImage: "line.3.horizontal")
                    }
                }
                ComposeToolbarButton()
            }
            .onChange(of: app.postCounter) {
                Task { await model.refresh(app.api) }
            }
    }
}

struct ExploreView: View {
    private enum Feed: String, CaseIterable, Identifiable {
        case local = "Local", federated = "Federated", trending = "Trending"
        var id: String { rawValue }
    }

    @State private var feed: Feed = .local
    @State private var local = PagedListModel<Status> { try await $0.publicTimeline(local: true) }
    @State private var federated = PagedListModel<Status> { try await $0.publicTimeline(local: false) }
    @State private var trending = PagedListModel<Status> { try await $0.trendingStatuses() }

    private var current: PagedListModel<Status> {
        switch feed {
        case .local: local
        case .federated: federated
        case .trending: trending
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Feed", selection: $feed) {
                ForEach(Feed.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            StatusListView(model: current)
        }
        .themedBackground()
        .navigationTitle("Explore")
        .navigationBarTitleDisplayModeInline()
        .toolbar { ComposeToolbarButton() }
    }
}

/// A generic list of statuses driven by any list endpoint (bookmarks, favourites, list timelines).
struct StatusCollectionView: View {
    let title: String
    @State private var model: PagedListModel<Status>

    init(title: String, loader: @escaping PagedListModel<Status>.Loader) {
        self.title = title
        _model = State(initialValue: PagedListModel(loader: loader))
    }

    var body: some View {
        StatusListView(model: model)
            .navigationTitle(title)
            .navigationBarTitleDisplayModeInline()
    }
}

struct HashtagTimelineView: View {
    @Environment(AppState.self) private var app
    let tag: String
    @State private var model: PagedListModel<Status>
    @State private var info: Hashtag?

    init(tag: String) {
        self.tag = tag
        _model = State(initialValue: PagedListModel { try await $0.hashtagTimeline(tag) })
    }

    var body: some View {
        StatusListView(model: model)
            .navigationTitle("#\(tag)")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(info?.following == true ? "Unfollow" : "Follow") {
                        Task { await toggleFollow() }
                    }
                    .disabled(info == nil)
                }
            }
            .task { info = try? await app.api.tag(tag) }
    }

    private func toggleFollow() async {
        guard let info else { return }
        self.info = try? await (info.following == true ? app.api.unfollowTag(tag) : app.api.followTag(tag))
    }
}

extension View {
    /// Inline navigation title on platforms that support it.
    func navigationBarTitleDisplayModeInline() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}
