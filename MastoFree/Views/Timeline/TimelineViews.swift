import SwiftUI

/// A scrolling, paginated list of statuses with pull-to-refresh and optional header content.
struct StatusListView<Header: View>: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let model: PagedListModel<Status>
    /// Changing this value scrolls the list back to the top.
    var scrollToTopTrigger = 0
    @ViewBuilder var header: Header

    var body: some View {
        ScrollViewReader { proxy in
            list
                .onChange(of: scrollToTopTrigger) {
                    withAnimation { proxy.scrollTo("list-top", anchor: .top) }
                }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 0).id("list-top")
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
            // Load on first show, and retry if the last attempt failed.
            if !model.hasLoaded || (model.errorMessage != nil && model.items.isEmpty) {
                await model.refresh(app.api)
            }
        }
        .onChange(of: app.lastStatusUpdate) { _, update in
            if let update { model.apply(update) }
        }
    }
}

extension StatusListView where Header == EmptyView {
    init(model: PagedListModel<Status>, scrollToTopTrigger: Int = 0) {
        self.init(model: model, scrollToTopTrigger: scrollToTopTrigger) { EmptyView() }
    }
}

/// Loading, error, and empty states shown beneath a paged list.
struct ListFooter<Item: Identifiable & Decodable>: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let model: PagedListModel<Item>
    var emptyTitle: String
    var emptySystemImage: String
    var emptyDescription: String?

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
            ContentUnavailableView {
                Label(emptyTitle, systemImage: emptySystemImage)
            } description: {
                if let emptyDescription { Text(emptyDescription) }
            }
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
    @State private var scrollTrigger = 0

    var body: some View {
        StatusListView(model: model, scrollToTopTrigger: scrollTrigger)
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
                // Show a freshly published post: reload, then jump to the top.
                Task {
                    await model.refresh(app.api)
                    scrollTrigger += 1
                }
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
