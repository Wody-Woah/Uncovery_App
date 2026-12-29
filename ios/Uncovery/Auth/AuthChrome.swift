import SwiftUI
import AuthenticationServices
import CryptoKit
import Supabase

/// Auth screens keep the hero photo and the light palette, like the web auth pages.
struct AuthScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // The app's name and mark, so every auth screen says what this is.
                VStack(spacing: 10) {
                    Image("BrandMark")
                        .resizable()
                        .frame(width: 72, height: 72)
                        .clipShape(.rect(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        .accessibilityHidden(true)
                    VStack(spacing: 2) {
                        Text("The Uncovery")
                            .font(.serif(34))
                            .foregroundStyle(.white)
                        Text("DEVOTIONAL")
                            .font(.system(size: 12, weight: .semibold))
                            .tracking(3)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                .shadow(color: .black.opacity(0.4), radius: 8, y: 2)
                .padding(.top, 36)

                VStack(spacing: 6) {
                    Text(title)
                        .font(.serif(24))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .shadow(color: .black.opacity(0.4), radius: 8, y: 2)

                VStack(spacing: 14) { content }
                    .padding(22)
                    .glassEffect(.regular.tint(.white.opacity(0.55)), in: .rect(cornerRadius: 26))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            Image("AuthHero")
                .resizable()
                .scaledToFill()
                .overlay(Color.black.opacity(0.35))
                .ignoresSafeArea()
        }
        .environment(\.palette, .light)
        .environment(\.colorScheme, .light)
    }
}

struct AuthField: View {
    let label: String
    @Binding var text: String
    var secure = false
    var content: UITextContentType?
    var keyboard: UIKeyboardType = .default
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: label, color: Palette.light.steel)
            HStack(spacing: 8) {
                Group {
                    if secure && !revealed { SecureField("", text: $text) } else { TextField("", text: $text) }
                }
                .textContentType(content)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .emailAddress || secure ? .never : .words)
                .autocorrectionDisabled(keyboard == .emailAddress || secure)
                if secure {
                    // Lets people check what they typed.
                    Button { revealed.toggle() } label: {
                        Image(systemName: revealed ? "eye.slash" : "eye")
                            .foregroundStyle(Palette.light.steel)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(revealed ? "Hide password" : "Show password")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(Palette.light.paper, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.light.lineStrong))
            .foregroundStyle(Palette.light.ink)
        }
    }
}

struct AuthMessage: View {
    let text: String
    var isError = true
    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(isError ? Color(hex: 0xB42318) : Palette.light.navy)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background((isError ? Color(hex: 0xFEF3F2) : Color(hex: 0xEEF4F8)), in: .rect(cornerRadius: 12))
    }
}

struct PrimaryButton: View {
    let title: String
    var busy = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if busy { ProgressView().tint(.white) } else { Text(title).fontWeight(.semibold) }
            }
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.light.steel)
        .controlSize(.large)
        .disabled(busy)
    }
}

struct OrDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Palette.light.line).frame(height: 1)
            Text("or").font(.caption).foregroundStyle(Palette.light.muted)
            Rectangle().fill(Palette.light.line).frame(height: 1)
        }
    }
}

/// Apple (native sheet → Supabase id token) above Google (Supabase OAuth in a web auth session).
struct SocialSignIn: View {
    @Binding var error: String?
    @State private var nonce = ""
    @State private var googleBusy = false

    var body: some View {
        VStack(spacing: 10) {
            SignInWithAppleButton(.continue) { request in
                nonce = Self.randomNonce()
                request.requestedScopes = [.fullName, .email]
                request.nonce = Self.sha256(nonce)
            } onCompletion: { result in
                Task { await handleApple(result) }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 48)
            .clipShape(.rect(cornerRadius: 12))

            // Google's light-theme button: white, a 1 pt #747775 outline, the official G, #1F1F1F text.
            Button {
                Task { await google() }
            } label: {
                HStack(spacing: 10) {
                    if googleBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image("GoogleG").resizable().frame(width: 20, height: 20)
                    }
                    Text(googleBusy ? "Opening Google\u{2026}" : "Continue with Google")
                        .font(.system(size: 17, weight: .medium))
                }
                .foregroundStyle(Color(hex: 0x1F1F1F))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.white, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x747775), lineWidth: 1))
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(googleBusy)
        }
    }

    private func google() async {
        googleBusy = true
        defer { googleBusy = false }
        do {
            try await supabase.auth.signInWithOAuth(provider: .google, redirectTo: Backend.authCallback)
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
                self.error = "Google sign-in did not finish. Please try again."
            }
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let err):
            if (err as? ASAuthorizationError)?.code != .canceled {
                error = "Apple sign-in did not finish. Please try again."
            }
        case .success(let auth):
            guard
                let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let token = String(data: tokenData, encoding: .utf8)
            else {
                error = "Apple sign-in did not return a token."
                return
            }
            do {
                let session = try await supabase.auth.signInWithIdToken(
                    credentials: .init(provider: .apple, idToken: token, nonce: nonce)
                )
                // Apple only shares the name on the first sign-in: keep it.
                let name = [credential.fullName?.givenName, credential.fullName?.familyName]
                    .compactMap { $0 }.joined(separator: " ")
                if !name.isEmpty {
                    _ = try? await supabase.auth.update(user: UserAttributes(data: ["display_name": .string(name)]))
                    _ = try? await supabase.from("profiles")
                        .update(["display_name": name])
                        .eq("id", value: session.user.id)
                        .execute()
                }
            } catch {
                self.error = "Apple sign-in didn\u{2019}t finish. Please try again."
            }
        }
    }

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars.randomElement(using: &rng)! })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

func friendlyAuthError(_ error: Error) -> String {
    let msg = error.localizedDescription.lowercased()
    if msg.contains("invalid login") { return "Incorrect email or password." }
    if msg.contains("email not confirmed") { return "Please confirm your email before signing in." }
    if msg.contains("already registered") { return "An account with this email already exists. Try signing in." }
    return error.localizedDescription
}
