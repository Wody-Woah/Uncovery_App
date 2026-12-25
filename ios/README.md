# Uncovery for iOS

Native SwiftUI app (iOS 26+, Liquid Glass) on the same Supabase project as the web app.

## Run it
1. `cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig` and fill in the same URL and publishable key as the web `.env.local`.
2. `xcodegen generate` (only after adding/removing files; `project.yml` is the source of truth).
3. Open `Uncovery.xcodeproj`, pick your team under Signing, run.

## One-time Supabase / Apple setup
- **Google:** add `uncovery://auth-callback` to Supabase → Authentication → URL Configuration → Redirect URLs.
- **Apple:** in Supabase → Auth → Providers → Apple, enable it and add the bundle ID `com.uncoverydevotional.app` to Client IDs (native sign-in uses the ID token, no secret needed for iOS). Enable the Sign in with Apple capability on the App ID in the Apple Developer portal.
- Run the redesign migrations (`supabase/migrations/0001..0003`) before the theme sync, grace days and later phases work; phase 1 degrades quietly without them.

## Phases
1. Auth (email, Google, Apple), five-tab shell, theme (clock/light/dark), Today home, reader. ← done
2. Groups and live chat with report, block, filter; in-app account deletion.
3. Journey, journal, reflect, check-in, support, milestones, profile/settings.
4. APNs push, privacy manifest, App Store assets, TestFlight.
