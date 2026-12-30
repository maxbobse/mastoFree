import SwiftUI

struct NotificationsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme

    @State private var filter: TimelineFilter = .all
    @State private var all = PagedListModel<MastoNotification> { try await $0.notifications(filter: .all) }
    @State private var mentions = PagedListModel<MastoNotification> { try await $0.notifications(filter: .mentions) }
    @State private var confirmClear = false

    private var model: PagedListModel<MastoNotification> { filter == .all ? all : mentions }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Filter", selection: $filter) {
                Text("All").tag(TimelineFilter.all)
                Text("Mentions").tag(TimelineFilter.mentions)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.items) { notification in
                        NotificationRow(
                            notification: notification,
                            onChange: { model.replace($0) },
                            onDismiss: { dismiss(notification) }
                        )
                        .onAppear {
                            if notification.id == model.items.last?.id { Task { await model.loadMore(app.api) } }
                        }
                        if theme.showsRowDividers { Divider().overlay(theme.separator) }
                    }
                    ListFooter(model: model, emptyTitle: "No Notifications", emptySystemImage: "bell")
                }
            }
            .refreshable { await model.refresh(app.api) }
            .task(id: filter) {
                // Load on first show, and retry if the last attempt failed.
                if !model.hasLoaded || (model.errorMessage != nil && model.items.isEmpty) {
                    await model.refresh(app.api)
                }
            }
        }
        .themedBackground()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayModeInline()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear All", systemImage: "trash") { confirmClear = true }
                    .disabled(model.items.isEmpty)
            }
        }
        .confirmationDialog("Clear all notifications?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear All", role: .destructive) {
                Task {
                    try? await app.api.clearNotifications()
                    all.items = []
                    mentions.items = []
                }
            }
        }
    }

    private func dismiss(_ notification: MastoNotification) {
        all.remove(id: notification.id)
        mentions.remove(id: notification.id)
        Task { try? await app.api.dismissNotification(notification.id) }
    }
}

struct NotificationRow: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.navigate) private var navigate

    let notification: MastoNotification
    var onChange: (MastoNotification) -> Void
    var onDismiss: () -> Void

    @State private var requestHandled = false

    var body: some View {
        Group {
            if notification.type == "mention", let status = notification.status {
                StatusRow(status: status, onChange: { updated in
                    var copy = notification
                    copy.status = updated
                    onChange(copy)
                })
            } else {
                summary
            }
        }
        .contextMenu {
            Button("Dismiss", systemImage: "xmark", role: .destructive, action: onDismiss)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon.name)
                    .foregroundStyle(icon.color)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Button { navigate(.account(notification.account)) } label: {
                        AvatarView(url: notification.account.avatar, size: 32)
                    }
                    .buttonStyle(.plain)

                    Text("\(Text(notification.account.name).bold()) \(actionText)")
                        .font(theme.bodyFont)

                    if let status = notification.status {
                        Text(HTMLText.plain(status.displayStatus.content))
                            .font(theme.secondaryFont)
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(3)
                    }
                    if notification.type == "follow_request", !requestHandled {
                        HStack {
                            Button("Accept") { respond(accept: true) }.buttonStyle(.borderedProminent)
                            Button("Reject") { respond(accept: false) }.buttonStyle(.bordered)
                        }
                        .controlSize(.small)
                    }
                }
                Spacer(minLength: 0)
                Text(min(notification.createdAt, .now).formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
                    .font(theme.captionFont)
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(theme.rowPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if let status = notification.status {
                navigate(.status(status.displayStatus))
            } else {
                navigate(.account(notification.account))
            }
        }
    }

    private var actionText: String {
        switch notification.type {
        case "favourite": "favourited your post"
        case "reblog": "boosted your post"
        case "follow": "followed you"
        case "follow_request": "requested to follow you"
        case "poll": "— a poll you voted in has ended"
        case "update": "edited a post you interacted with"
        case "status": "posted"
        case "mention": "mentioned you"
        default: notification.type.replacingOccurrences(of: "_", with: " ")
        }
    }

    private var icon: (name: String, color: Color) {
        switch notification.type {
        case "favourite": ("star.fill", theme.favouriteColor)
        case "reblog": ("arrow.2.squarepath", theme.boostColor)
        case "follow", "follow_request": ("person.fill.badge.plus", theme.accent)
        case "poll": ("chart.bar.fill", theme.accent)
        case "update": ("pencil", theme.accent)
        default: ("bell.fill", theme.accent)
        }
    }

    private func respond(accept: Bool) {
        Task {
            do {
                if accept { try await app.api.authorizeFollowRequest(notification.account.id) }
                else { try await app.api.rejectFollowRequest(notification.account.id) }
                requestHandled = true
            } catch {}
        }
    }
}
