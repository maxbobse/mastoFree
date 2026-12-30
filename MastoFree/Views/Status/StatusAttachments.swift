import SwiftUI
import AVKit

// MARK: - Media

struct MediaGridView: View {
    @Environment(\.theme) private var theme
    let attachments: [MediaAttachment]
    @State private var hidden: Bool
    @State private var viewing: MediaAttachment?

    init(attachments: [MediaAttachment], sensitive: Bool) {
        self.attachments = attachments
        _hidden = State(initialValue: sensitive)
    }

    private var columns: [GridItem] {
        attachments.count == 1 ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(attachments) { attachment in
                sizedCell(attachment)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
        }
        .overlay {
            if hidden {
                Button {
                    withAnimation { hidden = false }
                } label: {
                    Label("Sensitive content", systemImage: "eye.slash")
                        .padding(8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .fullScreenCover(item: $viewing) { MediaViewer(attachment: $0) }
    }

    /// Gives the cell a size that depends only on the available width, never on the image's pixel size.
    @ViewBuilder
    private func sizedCell(_ attachment: MediaAttachment) -> some View {
        if attachments.count == 1 {
            // A single attachment keeps its own aspect ratio, within sensible limits.
            let ratio = min(max(attachment.aspectRatio ?? 16.0 / 9.0, 0.75), 2.5)
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { cell(attachment) }
        } else {
            Color.clear
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .overlay { cell(attachment) }
        }
    }

    private func placeholderIcon(for attachment: MediaAttachment) -> String {
        switch attachment.type {
        case "audio": "waveform"
        case "video", "gifv": "video"
        default: "photo"
        }
    }

    /// The media content, filling (and clipped to) whatever space `sizedCell` provides.
    private func cell(_ attachment: MediaAttachment) -> some View {
        Rectangle()
            .fill(theme.secondaryText.opacity(0.15))
            .overlay {
                AsyncImage(url: attachment.displayURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if phase.error != nil || attachment.displayURL == nil {
                        // No usable preview: show a clear placeholder instead of a blank box.
                        VStack(spacing: 4) {
                            Image(systemName: placeholderIcon(for: attachment)).font(.largeTitle)
                            Text("Preview unavailable").font(theme.captionFont)
                        }
                        .foregroundStyle(theme.secondaryText)
                    }
                }
                .blur(radius: hidden ? 40 : 0)
            }
            .overlay {
                if attachment.isVideo && !hidden {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 4)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let description = attachment.description, !description.isEmpty, !hidden {
                    Text("ALT")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .padding(6)
                }
            }
            .clipped()
            .contentShape(Rectangle())
        .onTapGesture { if !hidden { viewing = attachment } }
        .accessibilityLabel(attachment.description ?? "Attachment")
        .accessibilityAddTraits(.isButton)
    }
}

struct MediaViewer: View {
    @Environment(\.dismiss) private var dismiss
    let attachment: MediaAttachment

    var body: some View {
        NavigationStack {
            VStack {
                if attachment.isVideo, let url = attachment.fullURL {
                    LoopingVideoPlayer(url: url, loops: attachment.type == "gifv")
                } else {
                    AsyncImage(url: attachment.fullURL ?? attachment.displayURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            ProgressView()
                        }
                    }
                }
                if let description = attachment.description, !description.isEmpty {
                    ScrollView {
                        Text(description).padding()
                    }
                    .frame(maxHeight: 120)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .foregroundStyle(.white)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct LoopingVideoPlayer: View {
    let url: URL
    let loops: Bool
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                let player = AVPlayer(url: url)
                if loops {
                    player.isMuted = true
                    NotificationCenter.default.addObserver(
                        forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main
                    ) { _ in
                        player.seek(to: .zero)
                        player.play()
                    }
                }
                self.player = player
                player.play()
            }
            .onDisappear { player?.pause() }
    }
}

// MARK: - Polls

struct PollView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    let poll: Poll
    var onUpdate: (Poll) -> Void

    @State private var selection: Set<Int> = []
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var canVote: Bool { !(poll.voted ?? false) && !poll.expired }
    private var total: Int { max(poll.votesCount, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                if canVote {
                    Button { toggle(index) } label: {
                        HStack {
                            Image(systemName: icon(for: index))
                            Text(option.title)
                            Spacer()
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .strokeBorder(selection.contains(index) ? theme.accent : theme.secondaryText.opacity(0.4))
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    resultRow(index: index, option: option)
                }
            }

            HStack {
                if canVote {
                    Button("Vote") { Task { await submit() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(selection.isEmpty || isSubmitting)
                }
                Text(footer)
                    .font(theme.captionFont)
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await refresh() } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.secondaryText)
            }
            if let errorMessage {
                Text(errorMessage).font(theme.captionFont).foregroundStyle(theme.destructive)
            }
        }
    }

    private var footer: String {
        var parts = ["\(poll.votersCount ?? poll.votesCount) votes"]
        if poll.expired {
            parts.append("Closed")
        } else if let expires = poll.expiresAt {
            parts.append("Ends \(expires.formatted(.relative(presentation: .named)))")
        }
        return parts.joined(separator: " · ")
    }

    private func icon(for index: Int) -> String {
        let selected = selection.contains(index)
        if poll.multiple { return selected ? "checkmark.square.fill" : "square" }
        return selected ? "largecircle.fill.circle" : "circle"
    }

    private func resultRow(index: Int, option: PollOption) -> some View {
        let votes = option.votesCount ?? 0
        let fraction = Double(votes) / Double(total)
        let mine = poll.ownVotes?.contains(index) == true
        return HStack {
            if mine { Image(systemName: "checkmark.circle.fill") }
            Text(option.title)
            Spacer()
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .foregroundStyle(theme.secondaryText)
        }
        .padding(10)
        .background(alignment: .leading) {
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .fill(theme.accent.opacity(mine ? 0.35 : 0.2))
                    .frame(width: proxy.size.width * fraction)
            }
        }
        .background(RoundedRectangle(cornerRadius: theme.cornerRadius).fill(theme.secondaryText.opacity(0.08)))
    }

    private func toggle(_ index: Int) {
        if poll.multiple {
            if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
        } else {
            selection = [index]
        }
    }

    private func submit() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            onUpdate(try await app.api.vote(pollID: poll.id, choices: selection.sorted()))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refresh() async {
        if let updated = try? await app.api.poll(poll.id) { onUpdate(updated) }
    }
}

// MARK: - Link preview

struct LinkCardView: View {
    @Environment(\.theme) private var theme
    let card: Card

    var body: some View {
        if let url = URL(string: card.url) {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 0) {
                    if let image = card.image, let imageURL = URL(string: image) {
                        AsyncImage(url: imageURL) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                Rectangle().fill(theme.secondaryText.opacity(0.15))
                            }
                        }
                        .frame(height: 140)
                        .clipped()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if let provider = card.providerName, !provider.isEmpty {
                            Text(provider).font(theme.captionFont).foregroundStyle(theme.secondaryText)
                        }
                        Text(card.title).font(theme.secondaryFont.weight(.semibold)).lineLimit(2)
                        if !card.description.isEmpty {
                            Text(card.description).font(theme.captionFont).foregroundStyle(theme.secondaryText).lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(theme.secondaryBackground ?? theme.secondaryText.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(theme.secondaryText.opacity(0.2)))
            }
            .buttonStyle(.plain)
        }
    }
}
