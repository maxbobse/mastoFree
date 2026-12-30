import SwiftUI

struct SearchView: View {
    private enum Scope: String, CaseIterable, Identifiable {
        case all = "All", accounts = "People", statuses = "Posts", hashtags = "Hashtags"
        var id: String { rawValue }
        var apiType: String? {
            switch self {
            case .all: nil
            case .accounts: "accounts"
            case .statuses: "statuses"
            case .hashtags: "hashtags"
            }
        }
    }

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate

    @State private var query = ""
    @State private var scope: Scope = .all
    @State private var results: SearchResults?
    @State private var isSearching = false
    @State private var searchGeneration = 0
    @State private var discoverError: String?
    @State private var errorMessage: String?
    @State private var trendingTags: [Hashtag] = []
    @State private var suggestions: [Suggestion] = []
    @State private var followedTags: [Hashtag] = []

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if trimmedQuery.isEmpty {
                    discover
                } else {
                    if isSearching && results != nil {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                    searchResults
                }
            }
        }
        .id(scope) // each scope starts at the top
        .themedBackground()
        .navigationTitle("Search")
        .navigationBarTitleDisplayModeInline()
        .searchable(text: $query, prompt: "People, posts, hashtags")
        .searchScopes($scope) {
            ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
        }
        .task(id: "\(trimmedQuery)|\(scope.rawValue)") { await search() }
        .task { await loadDiscover() }
    }

    // MARK: Discover

    @ViewBuilder
    private var discover: some View {
        if let discoverError {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(discoverError)
            } actions: {
                Button("Try Again") { Task { await loadDiscover() } }
            }
            .padding(.top, 40)
        }
        if !followedTags.isEmpty {
            sectionHeader("Followed Hashtags")
            ForEach(sectioned(followedTags, "followed")) { tagRow($0.tag) }
        }
        if !trendingTags.isEmpty {
            sectionHeader("Trending Hashtags")
            ForEach(sectioned(trendingTags, "trending")) { tagRow($0.tag) }
        }
        if !suggestions.isEmpty {
            sectionHeader("Suggested People")
            ForEach(suggestions.prefix(8)) { suggestion in
                AccountRow(account: suggestion.account).padding(theme.rowPadding)
                Divider().overlay(theme.separator)
            }
            Button("See All Suggestions") { navigate(.accounts(.suggestions)) }
                .padding(theme.rowPadding)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if isSearching && results == nil {
            ProgressView().frame(maxWidth: .infinity).padding(40)
        } else if let errorMessage {
            ContentUnavailableView("Search Failed", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
        } else if let results {
            if !results.accounts.isEmpty, scope == .all || scope == .accounts {
                if scope == .all { sectionHeader("People") }
                ForEach(results.accounts) { account in
                    AccountRow(account: account).padding(theme.rowPadding)
                    Divider().overlay(theme.separator)
                }
            }
            if !results.hashtags.isEmpty, scope == .all || scope == .hashtags {
                if scope == .all { sectionHeader("Hashtags") }
                ForEach(sectioned(results.hashtags, "result")) { tagRow($0.tag) }
            }
            if !results.statuses.isEmpty, scope == .all || scope == .statuses {
                if scope == .all { sectionHeader("Posts") }
                ForEach(results.statuses) { status in
                    StatusRow(status: status, onChange: { updated in
                        if let index = self.results?.statuses.firstIndex(where: { $0.id == updated.id }) {
                            var statuses = self.results?.statuses ?? []
                            statuses[index] = updated
                            self.results = SearchResults(accounts: self.results?.accounts ?? [], statuses: statuses, hashtags: self.results?.hashtags ?? [])
                        }
                    })
                    Divider().overlay(theme.separator)
                }
            }
            if results.accounts.isEmpty && results.hashtags.isEmpty && results.statuses.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
            }
        }
    }

    /// A tag can appear in several sections (e.g. followed and trending); give each row a section-unique ID.
    private struct SectionedTag: Identifiable {
        let id: String
        let tag: Hashtag
    }

    private func sectioned(_ tags: [Hashtag], _ section: String) -> [SectionedTag] {
        tags.map { SectionedTag(id: "\(section)-\($0.name)", tag: $0) }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(theme.titleFont)
            .padding(.horizontal, theme.rowPadding)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private func tagRow(_ tag: Hashtag) -> some View {
        Button { navigate(.hashtag(tag.name)) } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text("#\(tag.name)").font(theme.bodyFont.weight(.semibold))
                    if tag.history != nil {
                        Text("\(tag.recentUses) posts in the last 2 days")
                            .font(theme.captionFont)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(theme.secondaryText)
            }
            .padding(theme.rowPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Data

    private func loadDiscover() async {
        discoverError = nil
        async let tags = Result { try await app.api.trendingTags() }
        async let people = Result { try await app.api.suggestions() }
        async let followed = Result { try await app.api.followedTags().items }
        let (tagsResult, peopleResult, followedResult) = await (tags, people, followed)
        trendingTags = (try? tagsResult.get()) ?? []
        suggestions = (try? peopleResult.get()) ?? []
        followedTags = (try? followedResult.get()) ?? []
        // Only report an error if nothing at all could be shown.
        if trendingTags.isEmpty, suggestions.isEmpty, followedTags.isEmpty {
            if case .failure(let error) = tagsResult { discoverError = error.localizedDescription }
        }
    }

    private func search() async {
        guard !trimmedQuery.isEmpty else {
            results = nil
            errorMessage = nil
            return
        }
        // Show progress straight away; only the newest search may clear it.
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        defer { if generation == searchGeneration { isSearching = false } }
        // Debounce typing; the task is cancelled when the query changes.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            results = try await app.api.search(trimmedQuery, type: scope.apiType)
            errorMessage = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
