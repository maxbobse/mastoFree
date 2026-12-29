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
                    searchResults
                }
            }
        }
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
        if !followedTags.isEmpty {
            sectionHeader("Followed Hashtags")
            ForEach(followedTags) { tagRow($0) }
        }
        if !trendingTags.isEmpty {
            sectionHeader("Trending Hashtags")
            ForEach(trendingTags) { tagRow($0) }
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
                ForEach(results.hashtags) { tagRow($0) }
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
        async let tags = try? app.api.trendingTags()
        async let people = try? app.api.suggestions()
        async let followed: Page<Hashtag>? = try? app.api.followedTags()
        trendingTags = await tags ?? []
        suggestions = await people ?? []
        followedTags = await followed?.items ?? []
    }

    private func search() async {
        guard !trimmedQuery.isEmpty else {
            results = nil
            errorMessage = nil
            return
        }
        // Debounce typing; the task is cancelled when the query changes.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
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
