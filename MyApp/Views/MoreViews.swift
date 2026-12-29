import SwiftUI

// MARK: - Direct messages

struct ConversationsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate
    @Environment(\.compose) private var compose

    @State private var model = PagedListModel<Conversation> { try await $0.conversations() }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.items) { conversation in
                    row(conversation)
                        .onAppear {
                            if conversation.id == model.items.last?.id { Task { await model.loadMore(app.api) } }
                        }
                    if theme.showsRowDividers { Divider().overlay(theme.separator) }
                }
                ListFooter(model: model, emptyTitle: "No Direct Messages", emptySystemImage: "envelope")
            }
        }
        .themedBackground()
        .navigationTitle("Direct Messages")
        .navigationBarTitleDisplayModeInline()
        .refreshable { await model.refresh(app.api) }
        .task { if !model.hasLoaded { await model.refresh(app.api) } }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Message", systemImage: "square.and.pencil") {
                    compose(ComposeContext(prefill: ""))
                }
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        Button {
            if let status = conversation.lastStatus {
                navigate(.status(status))
                if conversation.unread {
                    var read = conversation
                    read.unread = false
                    model.replace(read)
                    Task { try? await app.api.markConversationRead(conversation.id) }
                }
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(url: conversation.accounts.first?.avatar ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.accounts.map(\.name).joined(separator: ", "))
                        .font(theme.bodyFont.weight(conversation.unread ? .bold : .semibold))
                        .lineLimit(1)
                    if let last = conversation.lastStatus {
                        Text(HTMLText.plain(last.content))
                            .font(theme.secondaryFont)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if conversation.unread {
                    Circle().fill(theme.accent).frame(width: 10, height: 10)
                        .accessibilityLabel("Unread")
                }
            }
            .padding(theme.rowPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) {
                model.remove(id: conversation.id)
                Task { try? await app.api.deleteConversation(conversation.id) }
            }
        }
    }
}

// MARK: - Lists

struct ListsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    @State private var lists: [MastoList] = []
    @State private var isLoading = true
    @State private var newTitle = ""
    @State private var showCreate = false
    @State private var renaming: MastoList?
    @State private var renameTitle = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            ForEach(lists) { list in
                NavigationLink(value: Route.list(list)) {
                    Label(list.title, systemImage: "list.bullet")
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { delete(list) }
                    Button("Rename") { renaming = list; renameTitle = list.title }.tint(theme.accent)
                }
                .contextMenu {
                    NavigationLink(value: Route.listMembers(list)) { Label("Manage Members", systemImage: "person.2") }
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(theme.destructive)
            }
        }
        .overlay {
            if !isLoading && lists.isEmpty {
                ContentUnavailableView("No Lists", systemImage: "list.bullet", description: Text("Create a list to follow a group of people in its own timeline."))
            }
        }
        .scrollContentBackground(theme.background == nil ? .automatic : .hidden)
        .themedBackground()
        .navigationTitle("Lists")
        .navigationBarTitleDisplayModeInline()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New List", systemImage: "plus") { newTitle = ""; showCreate = true }
            }
        }
        .alert("New List", isPresented: $showCreate) {
            TextField("Title", text: $newTitle)
            Button("Create") { create() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename List", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $renameTitle)
            Button("Save") { rename() }
            Button("Cancel", role: .cancel) {}
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        defer { isLoading = false }
        do { lists = try await app.api.lists() } catch { errorMessage = error.localizedDescription }
    }

    private func create() {
        let title = newTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        Task {
            do { lists.append(try await app.api.createList(title: title)) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func rename() {
        guard let list = renaming else { return }
        let title = renameTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        Task {
            do {
                let updated = try await app.api.updateList(list.id, title: title)
                if let index = lists.firstIndex(where: { $0.id == list.id }) { lists[index] = updated }
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func delete(_ list: MastoList) {
        lists.removeAll { $0.id == list.id }
        Task { try? await app.api.deleteList(list.id) }
    }
}

struct ListMembersView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let list: MastoList

    @State private var members: [Account] = []
    @State private var query = ""
    @State private var candidates: [Account] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if !query.isEmpty {
                Section("Add from people you follow") {
                    ForEach(candidates.filter { c in !members.contains { $0.id == c.id } }) { account in
                        HStack {
                            AccountRow(account: account)
                            Button("Add") { add(account) }.buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }
            Section("Members") {
                ForEach(members) { account in
                    AccountRow(account: account)
                        .swipeActions {
                            Button("Remove", role: .destructive) { remove(account) }
                        }
                }
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(theme.destructive) }
        }
        .scrollContentBackground(theme.background == nil ? .automatic : .hidden)
        .themedBackground()
        .navigationTitle(list.title)
        .navigationBarTitleDisplayModeInline()
        .searchable(text: $query, prompt: "Search people you follow")
        .task(id: query) { await searchCandidates() }
        .task { members = (try? await app.api.listAccounts(list.id).items) ?? [] }
    }

    private func searchCandidates() async {
        guard !query.isEmpty else { candidates = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        candidates = (try? await app.api.searchFollowing(query)) ?? []
    }

    private func add(_ account: Account) {
        Task {
            do {
                try await app.api.addToList(list.id, accountIDs: [account.id])
                members.append(account)
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func remove(_ account: Account) {
        members.removeAll { $0.id == account.id }
        Task { try? await app.api.removeFromList(list.id, accountIDs: [account.id]) }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    @State private var showAddAccount = false
    @State private var confirmSignOut: StoredAccount?

    var body: some View {
        List {
            Section("Accounts") {
                ForEach(app.accounts) { account in
                    Button {
                        if account.id != app.currentID { app.switchTo(account.id) }
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: account.avatar, size: 36)
                            VStack(alignment: .leading) {
                                Text(account.displayName).font(theme.bodyFont)
                                Text(account.handle).font(theme.captionFont).foregroundStyle(theme.secondaryText)
                            }
                            Spacer()
                            if account.id == app.currentID {
                                Image(systemName: "checkmark").foregroundStyle(theme.accent)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Sign Out", role: .destructive) { confirmSignOut = account }
                    }
                }
                Button("Add Account", systemImage: "plus") { showAddAccount = true }
            }

            Section("Appearance") {
                NavigationLink(value: Route.appearance) {
                    Label("Theme & Appearance", systemImage: "paintpalette")
                }
            }

            if let instance = app.instance {
                Section("Server") {
                    LabeledContent("Name", value: instance.title)
                    LabeledContent("Version", value: instance.version)
                    LabeledContent("Character limit", value: "\(instance.maxCharacters)")
                }
            }

            Section("About") {
                LabeledContent("App", value: "MastoFree")
                Link("Source Code", destination: URL(string: "https://github.com/maxbobse/mastoFree")!)
            }
        }
        .scrollContentBackground(theme.background == nil ? .automatic : .hidden)
        .themedBackground()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayModeInline()
        .sheet(isPresented: $showAddAccount) { LoginView() }
        .confirmationDialog(
            "Sign out of \(confirmSignOut?.handle ?? "")?",
            isPresented: Binding(get: { confirmSignOut != nil }, set: { if !$0 { confirmSignOut = nil } }),
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                if let account = confirmSignOut { Task { await app.signOut(account.id) } }
            }
        }
    }
}

struct AppearanceView: View {
    @Environment(ThemeStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var store = store
        Form {
            Section("Theme") {
                Picker("Preset", selection: $store.presetName) {
                    ForEach(Theme.presets, id: \.name) { Text($0.name).tag($0.name) }
                }
                Picker("Appearance", selection: $store.appearance) {
                    ForEach(ThemeStore.Appearance.allCases) { Text($0.title).tag($0) }
                }
            }

            Section("Customize") {
                ColorPicker("Accent color", selection: Binding(
                    get: { store.customAccent ?? store.theme.accent },
                    set: { store.customAccent = $0 }
                ))
                Picker("Avatar shape", selection: Binding(
                    get: { store.avatarShape ?? store.theme.avatarShape },
                    set: { store.avatarShape = $0 }
                )) {
                    ForEach(Theme.AvatarShape.allCases) { Text($0.title).tag($0) }
                }
                Button("Reset Customizations", role: .destructive) { store.resetOverrides() }
            }

            Section("Preview") {
                HStack(spacing: 12) {
                    AvatarView(url: "")
                    VStack(alignment: .leading) {
                        Text("Display Name").font(theme.bodyFont.weight(.semibold))
                        Text("@name@example.social").font(theme.secondaryFont).foregroundStyle(theme.secondaryText)
                        Text("This is how posts will look.").font(theme.bodyFont)
                    }
                }
                Button("Accent Button") {}.buttonStyle(.borderedProminent)
            }
        }
        .scrollContentBackground(theme.background == nil ? .automatic : .hidden)
        .themedBackground()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayModeInline()
    }
}
