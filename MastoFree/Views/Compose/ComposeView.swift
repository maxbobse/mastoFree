import SwiftUI
import PhotosUI

struct DraftAttachment: Identifiable {
    enum UploadState { case uploading, done, failed(String) }

    let id = UUID()
    var data: Data?
    var remoteURL: String?
    var mediaID: String?
    var description = ""
    var state: UploadState = .uploading
}

struct ComposeView: View {
    let context: ComposeContext

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var useContentWarning = false
    @State private var contentWarning = ""
    @State private var visibility: StatusVisibility = .public
    @State private var sensitive = false
    @State private var attachments: [DraftAttachment] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var pollEnabled = false
    @State private var pollOptions = ["", ""]
    @State private var pollExpiry = 86_400
    @State private var pollMultiple = false
    @State private var isPosting = false
    @State private var errorMessage: String?
    @State private var didSetup = false
    @State private var altTextTarget: UUID?
    @State private var altTextDraft = ""
    @State private var tagSuggestions: [Hashtag] = []
    @FocusState private var editorFocused: Bool

    private let expiryChoices: [(String, Int)] = [
        ("5 minutes", 300), ("30 minutes", 1_800), ("1 hour", 3_600),
        ("6 hours", 21_600), ("1 day", 86_400), ("3 days", 259_200), ("7 days", 604_800),
    ]

    private var maxCharacters: Int { app.instance?.maxCharacters ?? 500 }
    private var maxMedia: Int { app.instance?.maxMedia ?? 4 }
    private var remaining: Int { maxCharacters - text.count - (useContentWarning ? contentWarning.count : 0) }
    private var isUploading: Bool {
        attachments.contains { if case .uploading = $0.state { true } else { false } }
    }
    private var canPost: Bool {
        let hasContent = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
        return hasContent && remaining >= 0 && !isPosting && !isUploading
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let reply = context.replyTo { replyBanner(reply) }

                    if useContentWarning {
                        TextField("Content warning", text: $contentWarning)
                            .textFieldStyle(.roundedBorder)
                    }

                    TextEditor(text: $text)
                        .font(theme.bodyFont)
                        .frame(minHeight: 140)
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text(context.replyTo == nil ? "What's on your mind?" : "Write your reply")
                                    .foregroundStyle(theme.secondaryText)
                                    .padding(.top, 8).padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }

                    if !attachments.isEmpty { attachmentList }
                    if pollEnabled { pollEditor }

                    if let errorMessage {
                        Text(errorMessage).font(theme.captionFont).foregroundStyle(theme.destructive)
                    }
                }
                .padding()
                .padding(.bottom, 120) // keep the last fields reachable above the keyboard and controls
            }
            .scrollDismissesKeyboard(.interactively)
            .themedBackground()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !tagSuggestions.isEmpty { hashtagBar }
                    controls
                }
            }
            .task(id: hashtagQuery) { await loadTagSuggestions() }
            .navigationTitle(context.editing != nil ? "Edit Post" : (context.replyTo != nil ? "Reply" : "New Post"))
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isPosting {
                            ProgressView()
                        } else {
                            // Explicit colors so the disabled state is obvious on glass toolbar buttons.
                            Text(context.editing != nil ? "Save" : "Post")
                                .bold()
                                .foregroundStyle(canPost ? Color.white : theme.secondaryText.opacity(0.5))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canPost)
                }
            }
            .task { await setup() }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task { await handlePicked(items) }
            }
            .alert("Alt Text", isPresented: Binding(get: { altTextTarget != nil }, set: { if !$0 { altTextTarget = nil } })) {
                TextField("Describe this media", text: $altTextDraft, axis: .vertical)
                Button("Save") { saveAltText() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Help people who can't see the media understand it.")
            }
        }
        .interactiveDismissDisabled(!text.isEmpty && !isPosting)
    }

    // MARK: Pieces

    private func replyBanner(_ reply: Status) -> some View {
        HStack(spacing: 8) {
            AvatarView(url: reply.account.avatar, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("Replying to \(reply.account.name)").font(theme.captionFont.weight(.semibold))
                Text(HTMLText.plain(reply.content)).font(theme.captionFont).lineLimit(2).foregroundStyle(theme.secondaryText)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.secondaryBackground ?? theme.secondaryText.opacity(0.1), in: RoundedRectangle(cornerRadius: theme.cornerRadius))
    }

    private var attachmentList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(attachments) { attachment in
                    VStack(spacing: 4) {
                        ZStack(alignment: .topTrailing) {
                            preview(attachment)
                                .frame(width: 110, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .overlay {
                                    if case .uploading = attachment.state {
                                        ProgressView().padding(8).background(.ultraThinMaterial, in: Circle())
                                    }
                                }
                            Button {
                                attachments.removeAll { $0.id == attachment.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.6))
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)
                            .padding(4)
                            .accessibilityLabel("Remove attachment")
                        }
                        if case .failed(let message) = attachment.state {
                            Text(message).font(theme.captionFont).foregroundStyle(theme.destructive).lineLimit(1)
                        } else {
                            Button(attachment.description.isEmpty ? "Add Alt Text" : "Edit Alt Text") {
                                altTextDraft = attachment.description
                                altTextTarget = attachment.id
                            }
                            .font(theme.captionFont)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func preview(_ attachment: DraftAttachment) -> some View {
        if let data = attachment.data {
            DataImageView(data: data)
        } else if let remote = attachment.remoteURL {
            AsyncImage(url: URL(string: remote)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
        } else {
            Color.gray.opacity(0.2)
        }
    }

    private var pollEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(pollOptions.indices, id: \.self) { index in
                HStack {
                    TextField("Choice \(index + 1)", text: $pollOptions[index])
                        .textFieldStyle(.roundedBorder)
                    if pollOptions.count > 2 {
                        Button { pollOptions.remove(at: index) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove choice")
                    }
                }
            }
            if pollOptions.count < (app.instance?.maxPollOptions ?? 4) {
                Button("Add Choice", systemImage: "plus.circle") { pollOptions.append("") }
            }
            Picker("Duration", selection: $pollExpiry) {
                ForEach(expiryChoices, id: \.1) { Text($0.0).tag($0.1) }
            }
            Toggle("Allow multiple choices", isOn: $pollMultiple)
        }
        .padding()
        .background(theme.secondaryBackground ?? theme.secondaryText.opacity(0.08), in: RoundedRectangle(cornerRadius: theme.cornerRadius))
    }

    private var controls: some View {
        HStack(spacing: 18) {
            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: max(1, maxMedia - attachments.count),
                matching: .any(of: [.images, .videos])
            ) {
                controlIcon("photo.on.rectangle", active: !attachments.isEmpty)
            }
            .disabled(pollEnabled || attachments.count >= maxMedia)
            .accessibilityLabel("Add Media")

            Button { pollEnabled.toggle() } label: {
                controlIcon("chart.bar.horizontal.page", active: pollEnabled)
            }
            .disabled(!attachments.isEmpty)
            .accessibilityLabel("Poll")
            .accessibilityAddTraits(pollEnabled ? .isSelected : [])

            Button { useContentWarning.toggle() } label: {
                controlLabel(active: useContentWarning) { Text("CW").font(.footnote.bold()) }
            }
            .accessibilityLabel("Content Warning")
            .accessibilityAddTraits(useContentWarning ? .isSelected : [])

            Menu {
                Picker("Visibility", selection: $visibility) {
                    ForEach(StatusVisibility.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                }
            } label: {
                controlIcon(visibility.systemImage, active: visibility != .public)
            }
            .accessibilityLabel("Visibility: \(visibility.title)")

            if !attachments.isEmpty {
                Button { sensitive.toggle() } label: {
                    controlIcon("eye.slash", active: sensitive)
                }
                .accessibilityLabel("Mark media as sensitive")
                .accessibilityAddTraits(sensitive ? .isSelected : [])
            }

            Spacer()
            Text("\(remaining)")
                .monospacedDigit()
                .foregroundStyle(remaining < 0 ? theme.destructive : theme.secondaryText)
        }
        .font(.title3)
        .padding()
        .background(.bar)
    }

    // MARK: Control styling

    /// Toolbar controls share one look: muted when off, accent color on a tinted capsule when on.
    private func controlLabel<Content: View>(active: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(active ? theme.accent : theme.secondaryText)
            .frame(minWidth: 32, minHeight: 32)
            .background(active ? theme.accent.opacity(0.18) : Color.clear, in: Capsule())
    }

    private func controlIcon(_ systemImage: String, active: Bool) -> some View {
        controlLabel(active: active) { Image(systemName: systemImage) }
    }

    // MARK: Hashtag suggestions

    /// The hashtag being typed at the end of the text (without the `#`), or nil if none.
    private var hashtagQuery: String? {
        guard let last = text.split(whereSeparator: \.isWhitespace).last,
              !(text.last?.isWhitespace ?? true),
              last.hasPrefix("#") else { return nil }
        let name = last.dropFirst()
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        return String(name)
    }

    private var hashtagBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tagSuggestions) { tag in
                    Button { insert(tag) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("#\(tag.name)").font(theme.secondaryFont.weight(.semibold))
                            if tag.history != nil {
                                Text("\(tag.recentUses) recent posts")
                                    .font(theme.captionFont)
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(.bar)
        .accessibilityLabel("Hashtag suggestions")
    }

    private func loadTagSuggestions() async {
        guard let query = hashtagQuery else {
            tagSuggestions = []
            return
        }
        // Debounce while typing; cancelled automatically when the query changes.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let tags = (try? await app.api.hashtagSuggestions(prefix: query)) ?? []
        guard !Task.isCancelled, query == hashtagQuery else { return }
        // Hide the bar once the user has typed a tag exactly.
        tagSuggestions = tags.filter { $0.name.caseInsensitiveCompare(query) != .orderedSame || tags.count > 1 }.prefix(10).map { $0 }
    }

    private func insert(_ tag: Hashtag) {
        guard let query = hashtagQuery else { return }
        text.removeLast(query.count + 1) // the partial "#query"
        text += "#\(tag.name) "
        tagSuggestions = []
    }

    // MARK: Logic

    private func setup() async {
        guard !didSetup else { return }
        didSetup = true
        visibility = StatusVisibility(rawValue: app.me?.source?.privacy ?? "") ?? .public
        sensitive = app.me?.source?.sensitive ?? false
        text = context.prefill

        if let reply = context.replyTo {
            var handles: [String] = ["@\(reply.account.acct)"]
            for mention in reply.mentions where mention.acct != app.me?.acct && !handles.contains("@\(mention.acct)") {
                handles.append("@\(mention.acct)")
            }
            text = handles.joined(separator: " ") + " "
            visibility = reply.visibility == .public ? visibility : reply.visibility
            if !reply.spoilerText.isEmpty {
                useContentWarning = true
                contentWarning = reply.spoilerText
            }
        }

        if let editing = context.editing {
            visibility = editing.visibility
            sensitive = editing.sensitive
            useContentWarning = !editing.spoilerText.isEmpty
            contentWarning = editing.spoilerText
            if let source = try? await app.api.source(of: editing.id) {
                text = source.text
                contentWarning = source.spoilerText
                useContentWarning = !source.spoilerText.isEmpty
            }
            attachments = editing.mediaAttachments.map {
                var attachment = DraftAttachment(remoteURL: $0.previewUrl ?? $0.url, mediaID: $0.id, description: $0.description ?? "")
                attachment.state = .done
                return attachment
            }
            if let poll = editing.poll {
                pollEnabled = true
                pollOptions = poll.options.map(\.title)
                pollMultiple = poll.multiple
            }
        }
        editorFocused = true
    }

    private func handlePicked(_ items: [PhotosPickerItem]) async {
        pickerItems = []
        for item in items where attachments.count < maxMedia {
            let type = item.supportedContentTypes.first
            guard let raw = try? await item.loadTransferable(type: Data.self) else { continue }
            let prepared = MediaPreparer.prepare(raw, mimeType: type?.preferredMIMEType, fileExtension: type?.preferredFilenameExtension)
            let attachment = DraftAttachment(data: prepared.data)
            attachments.append(attachment)
            let id = attachment.id
            Task {
                do {
                    let uploaded = try await app.api.uploadMedia(data: prepared.data, filename: "upload.\(prepared.fileExtension)", mimeType: prepared.mimeType)
                    update(id) { $0.mediaID = uploaded.id; $0.state = .done }
                } catch {
                    update(id) { $0.state = .failed(error.localizedDescription) }
                }
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout DraftAttachment) -> Void) {
        if let index = attachments.firstIndex(where: { $0.id == id }) { change(&attachments[index]) }
    }

    private func saveAltText() {
        guard let id = altTextTarget else { return }
        update(id) { $0.description = altTextDraft }
    }

    private func submit() async {
        isPosting = true
        errorMessage = nil
        defer { isPosting = false }
        do {
            // Alt text for freshly uploaded media must be set before the post is created.
            for attachment in attachments where attachment.data != nil && !attachment.description.isEmpty {
                if let id = attachment.mediaID { _ = try await app.api.updateMedia(id, description: attachment.description) }
            }
            let poll: PollDraft? = pollEnabled
                ? PollDraft(options: pollOptions.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, expiresIn: pollExpiry, multiple: pollMultiple)
                : nil
            let draft = StatusDraft(
                text: text,
                spoilerText: useContentWarning ? contentWarning : "",
                visibility: visibility,
                sensitive: sensitive,
                mediaIDs: attachments.compactMap(\.mediaID),
                poll: (poll?.options.count ?? 0) >= 2 ? poll : nil,
                inReplyToID: context.replyTo?.id
            )
            if let editing = context.editing {
                _ = try await app.api.edit(editing.id, with: draft)
            } else {
                _ = try await app.api.post(draft)
            }
            app.postCounter += 1
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Image helpers

/// Converts picked media into formats Mastodon accepts (e.g. HEIC → JPEG).
enum MediaPreparer {
    struct Prepared { let data: Data; let mimeType: String; let fileExtension: String }

    static func prepare(_ data: Data, mimeType: String?, fileExtension: String?) -> Prepared {
        let mime = mimeType ?? "image/jpeg"
        let accepted = ["image/jpeg", "image/png", "image/gif", "image/webp", "video/mp4", "video/quicktime", "video/webm"]
        if accepted.contains(mime) {
            return Prepared(data: data, mimeType: mime, fileExtension: fileExtension ?? "jpg")
        }
        #if canImport(UIKit)
        if mime.hasPrefix("image/"), let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.9) {
            return Prepared(data: jpeg, mimeType: "image/jpeg", fileExtension: "jpg")
        }
        #endif
        return Prepared(data: data, mimeType: mime, fileExtension: fileExtension ?? "bin")
    }
}

struct DataImageView: View {
    let data: Data

    var body: some View {
        #if canImport(UIKit)
        if let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: "film").frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray.opacity(0.2))
        }
        #else
        Color.gray.opacity(0.2)
        #endif
    }
}

#if canImport(UIKit)
import UIKit
#endif
