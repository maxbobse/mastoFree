import SwiftUI

struct StatusDetailView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State var status: Status
    @State private var ancestors: [Status] = []
    @State private var descendants: [Status] = []
    @State private var isLoading = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(ancestors) { row($0, binding: .ancestor) }

                    StatusRow(
                        status: status,
                        style: .detail,
                        onChange: { status = $0 },
                        onDelete: { dismiss() }
                    )
                    .id("main")
                    Divider().overlay(theme.separator)

                    ForEach(descendants) { row($0, binding: .descendant) }

                    if isLoading { ProgressView().padding() }
                }
            }
            .themedBackground()
            .navigationTitle("Post")
            .navigationBarTitleDisplayModeInline()
            .refreshable { await load() }
            .onChange(of: app.lastStatusUpdate) { _, update in
                guard let update else { return }
                // Keep this screen in sync with changes made elsewhere.
                if status.displayStatus.id == update.id { status = status.updatingDisplay { $0 = update } }
                for index in ancestors.indices where ancestors[index].displayStatus.id == update.id {
                    ancestors[index] = ancestors[index].updatingDisplay { $0 = update }
                }
                for index in descendants.indices where descendants[index].displayStatus.id == update.id {
                    descendants[index] = descendants[index].updatingDisplay { $0 = update }
                }
            }
            .task {
                await load()
                proxy.scrollTo("main", anchor: .top)
            }
        }
    }

    private enum Section { case ancestor, descendant }

    @ViewBuilder
    private func row(_ item: Status, binding section: Section) -> some View {
        StatusRow(
            status: item,
            onChange: { update($0, in: section) },
            onDelete: {
                ancestors.removeAll { $0.id == item.id }
                descendants.removeAll { $0.id == item.id }
            }
        )
        if theme.showsRowDividers { Divider().overlay(theme.separator) }
    }

    private func update(_ updated: Status, in section: Section) {
        switch section {
        case .ancestor:
            if let index = ancestors.firstIndex(where: { $0.id == updated.id }) { ancestors[index] = updated }
        case .descendant:
            if let index = descendants.firstIndex(where: { $0.id == updated.id }) { descendants[index] = updated }
        }
    }

    private func load() async {
        defer { isLoading = false }
        if let fresh = try? await app.api.status(status.id) { status = fresh }
        if let context = try? await app.api.context(of: status.id) {
            ancestors = context.ancestors
            descendants = context.descendants
        }
    }
}

/// Lets the user report a post or account to the server moderators.
struct ReportView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let account: Account
    var status: Status?

    @State private var comment = ""
    @State private var forward = true
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Reporting \(account.handle)") {
                    TextField("Additional comments", text: $comment, axis: .vertical)
                        .lineLimit(3...8)
                }
                if account.acct.contains("@") {
                    Section {
                        Toggle("Forward to remote server", isOn: $forward)
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Report")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { Task { await send() } }.disabled(isSending)
                }
            }
        }
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            try await app.api.report(accountID: account.id, statusIDs: status.map { [$0.id] } ?? [], comment: comment, forward: forward)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
