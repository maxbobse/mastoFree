import SwiftUI
import PhotosUI

struct EditProfileView: View {
    let account: Account
    var onSaved: (Account) -> Void

    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var displayName: String
    @State private var bio: String
    @State private var locked: Bool
    @State private var bot: Bool
    @State private var discoverable: Bool
    @State private var fieldNames: [String]
    @State private var fieldValues: [String]
    @State private var avatarItem: PhotosPickerItem?
    @State private var headerItem: PhotosPickerItem?
    @State private var avatarData: Data?
    @State private var headerData: Data?
    @State private var isSaving = false
    @State private var errorMessage: String?

    private static let maxFields = 4

    init(account: Account, onSaved: @escaping (Account) -> Void) {
        self.account = account
        self.onSaved = onSaved
        _displayName = State(initialValue: account.displayName)
        _bio = State(initialValue: account.source?.note ?? HTMLText.plain(account.note))
        _locked = State(initialValue: account.locked)
        _bot = State(initialValue: account.bot ?? false)
        _discoverable = State(initialValue: account.discoverable ?? true)
        let fields = account.source?.fields ?? account.fields ?? []
        var names = fields.map(\.name)
        var values = fields.map { HTMLText.plain($0.value) }
        while names.count < Self.maxFields { names.append(""); values.append("") }
        _fieldNames = State(initialValue: Array(names.prefix(Self.maxFields)))
        _fieldValues = State(initialValue: Array(values.prefix(Self.maxFields)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Images") {
                    HStack(spacing: 16) {
                        imagePicker(title: "Avatar", item: $avatarItem, data: avatarData, url: account.avatar, size: 80, circle: true)
                        imagePicker(title: "Header", item: $headerItem, data: headerData, url: account.header, size: 80, circle: false)
                    }
                }

                Section("Display Name") {
                    TextField("Display name", text: $displayName)
                }

                Section("Bio") {
                    TextEditor(text: $bio).frame(minHeight: 100)
                }

                Section("Profile Fields") {
                    ForEach(0..<Self.maxFields, id: \.self) { index in
                        VStack(alignment: .leading) {
                            TextField("Label", text: $fieldNames[index])
                            TextField("Content", text: $fieldValues[index])
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                }

                Section("Privacy") {
                    Toggle("Require follow requests", isOn: $locked)
                    Toggle("This is a bot account", isOn: $bot)
                    Toggle("Suggest account to others", isOn: $discoverable)
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(theme.destructive) }
                }
            }
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save").bold() }
                    }
                    .disabled(isSaving)
                }
            }
            .onChange(of: avatarItem) { _, item in load(item) { avatarData = $0 } }
            .onChange(of: headerItem) { _, item in load(item) { headerData = $0 } }
        }
    }

    private func imagePicker(title: String, item: Binding<PhotosPickerItem?>, data: Data?, url: String, size: CGFloat, circle: Bool) -> some View {
        PhotosPicker(selection: item, matching: .images) {
            VStack {
                Group {
                    if let data {
                        DataImageView(data: data)
                    } else {
                        AsyncImage(url: URL(string: url)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                    }
                }
                .frame(width: circle ? size : size * 1.6, height: size)
                .clipShape(RoundedRectangle(cornerRadius: circle ? size / 2 : theme.cornerRadius))
                Text("Change \(title)").font(theme.captionFont)
            }
        }
        .buttonStyle(.plain)
    }

    private func load(_ item: PhotosPickerItem?, assign: @escaping (Data) -> Void) {
        guard let item else { return }
        Task {
            if let raw = try? await item.loadTransferable(type: Data.self) {
                let type = item.supportedContentTypes.first
                assign(MediaPreparer.prepare(raw, mimeType: type?.preferredMIMEType, fileExtension: type?.preferredFilenameExtension).data)
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var parts: [MultipartPart] = [
            .text("display_name", displayName),
            .text("note", bio),
            .text("locked", locked ? "true" : "false"),
            .text("bot", bot ? "true" : "false"),
            .text("discoverable", discoverable ? "true" : "false"),
        ]
        for index in 0..<Self.maxFields {
            parts.append(.text("fields_attributes[\(index)][name]", fieldNames[index]))
            parts.append(.text("fields_attributes[\(index)][value]", fieldValues[index]))
        }
        if let avatarData { parts.append(.file("avatar", filename: "avatar.jpg", mimeType: "image/jpeg", data: avatarData)) }
        if let headerData { parts.append(.file("header", filename: "header.jpg", mimeType: "image/jpeg", data: headerData)) }
        do {
            let updated = try await app.api.updateCredentials(parts)
            onSaved(updated)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
