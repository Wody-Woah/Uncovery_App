import Foundation
import Supabase

/// One client for the app, same Supabase project as the web app (values come from Config/Secrets.xcconfig).
nonisolated enum Backend {
    static let authCallback = URL(string: "uncovery://auth-callback")!
    static let webBase = URL(string: "https://uncoverydevotional.com")!

    static let client: SupabaseClient = {
        let info = Bundle.main.infoDictionary ?? [:]
        guard
            let urlString = info["SUPABASE_URL"] as? String,
            let url = URL(string: urlString),
            let key = info["SUPABASE_ANON_KEY"] as? String,
            !key.isEmpty
        else {
            fatalError("Missing SUPABASE_URL / SUPABASE_ANON_KEY. Copy ios/Config/Secrets.example.xcconfig to Secrets.xcconfig.")
        }
        return SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: .init(auth: .init(redirectToURL: authCallback, emitLocalSessionAsInitialSession: true))
        )
    }()
}

let supabase = Backend.client
