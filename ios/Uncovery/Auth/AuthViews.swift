import SwiftUI
import Supabase

struct LoginView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            AuthScaffold(title: "Welcome back", subtitle: "Sign in to your account") {
                if let error { AuthMessage(text: error) }
                AuthField(label: "Email", text: $email, content: .emailAddress, keyboard: .emailAddress)
                AuthField(label: "Password", text: $password, secure: true, content: .password)
                HStack {
                    Spacer()
                    NavigationLink("Forgot password?") { ForgotPasswordView() }
                        .font(.caption)
                        .foregroundStyle(Palette.light.steel)
                }
                PrimaryButton(title: "Sign in", busy: busy) { Task { await signIn() } }
                OrDivider()
                SocialSignIn(error: $error)
                HStack(spacing: 4) {
                    Text("Don\u{2019}t have an account?").foregroundStyle(Palette.light.muted)
                    NavigationLink("Sign up") { SignupView() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Palette.light.steel)
                }
                .font(.subheadline)
                .padding(.top, 4)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func signIn() async {
        error = nil
        busy = true
        defer { busy = false }
        do {
            try await supabase.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        } catch {
            self.error = friendlyAuthError(error)
        }
    }
}

struct SignupView: View {
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var error: String?
    @State private var notice: String?
    @State private var busy = false

    var body: some View {
        AuthScaffold(title: "Create your account", subtitle: "Start your daily devotion") {
            if let error { AuthMessage(text: error) }
            if let notice { AuthMessage(text: notice, isError: false) }
            HStack(spacing: 10) {
                AuthField(label: "First name", text: $firstName, content: .givenName)
                AuthField(label: "Last name", text: $lastName, content: .familyName)
            }
            AuthField(label: "Email", text: $email, content: .emailAddress, keyboard: .emailAddress)
            AuthField(label: "Password", text: $password, secure: true, content: .newPassword)
            AuthField(label: "Confirm password", text: $confirm, secure: true, content: .newPassword)
            PrimaryButton(title: "Create account", busy: busy) { Task { await signUp() } }
            OrDivider()
            SocialSignIn(error: $error)
            Text("By creating an account you agree to the [Terms](https://uncoverydevotional.com/terms) and [Privacy Policy](https://uncoverydevotional.com/privacy).")
                .font(.caption)
                .foregroundStyle(Palette.light.muted)
                .tint(Palette.light.steel)
                .multilineTextAlignment(.center)
        }
    }

    private func signUp() async {
        error = nil
        notice = nil
        guard password.count >= 8 else { error = "Password must be at least 8 characters."; return }
        guard password == confirm else { error = "Passwords do not match."; return }
        busy = true
        defer { busy = false }
        let name = "\(firstName.trimmingCharacters(in: .whitespaces)) \(lastName.trimmingCharacters(in: .whitespaces))"
            .trimmingCharacters(in: .whitespaces)
        do {
            let res = try await supabase.auth.signUp(
                email: email.trimmingCharacters(in: .whitespaces),
                password: password,
                data: ["display_name": .string(name)]
            )
            _ = try? await supabase.from("profiles")
                .upsert(["id": res.user.id.uuidString.lowercased(), "display_name": name], onConflict: "id")
                .execute()
            if res.session == nil {
                notice = "Check your email for a confirmation link, then sign in."
            }
        } catch {
            self.error = friendlyAuthError(error)
        }
    }
}

struct ForgotPasswordView: View {
    @State private var email = ""
    @State private var error: String?
    @State private var sent = false
    @State private var busy = false

    var body: some View {
        AuthScaffold(title: "Reset password", subtitle: "We\u{2019}ll email you a link") {
            if let error { AuthMessage(text: error) }
            if sent {
                AuthMessage(text: "If an account exists for that email, a reset link is on its way.", isError: false)
            } else {
                AuthField(label: "Email", text: $email, content: .emailAddress, keyboard: .emailAddress)
                PrimaryButton(title: "Send reset link", busy: busy) { Task { await send() } }
            }
        }
    }

    private func send() async {
        error = nil
        busy = true
        defer { busy = false }
        do {
            // The reset form lives on the website, same as the web app.
            try await supabase.auth.resetPasswordForEmail(
                email.trimmingCharacters(in: .whitespaces),
                redirectTo: Backend.webBase.appending(path: "reset-password")
            )
            sent = true
        } catch {
            self.error = friendlyAuthError(error)
        }
    }
}
