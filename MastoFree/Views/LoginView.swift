import SwiftUI
import AuthenticationServices

struct LoginView: View {
    @Environment(AppState.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    private let suggestions = ["mastodon.social", "mastodon.online", "fosstodon.org", "hachyderm.io"]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(theme.accent)
                    .padding(.top, 48)
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    Text("MastoFree").font(theme.titleFont)
                    Text("Sign in to your Mastodon server")
                        .font(theme.secondaryFont)
                        .foregroundStyle(theme.secondaryText)
                }

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Server, e.g. mastodon.social", text: $server)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit { Task { await signIn() } }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(suggestions, id: \.self) { host in
                                Button(host) { server = host }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }

                    Button {
                        Task { await signIn() }
                    } label: {
                        Group {
                            if isLoading { ProgressView() } else { Text("Sign In").fontWeight(.semibold) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isLoading || server.trimmingCharacters(in: .whitespaces).isEmpty)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(theme.captionFont)
                            .foregroundStyle(theme.destructive)
                    }
                }
                .frame(maxWidth: 440)

                Text("You'll be taken to your server's website to approve access. Your password is never shared with this app.")
                    .font(theme.captionFont)
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .themedBackground()
    }

    private func signIn() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let pending = try await app.beginLogin(instance: server)
            let callback = try await webAuthenticationSession.authenticate(
                using: pending.authorizeURL,
                callbackURLScheme: AppState.callbackScheme
            )
            try await app.completeLogin(callback: callback, pending: pending)
            dismiss()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // The user closed the sign-in sheet; nothing to report.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
