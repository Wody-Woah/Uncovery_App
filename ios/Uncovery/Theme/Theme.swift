import SwiftUI
import UIKit
import Observation

/// Same palettes as app/globals.css: light = the "morning" boards, dark = the "night" boards.
struct Palette {
    let isDark: Bool
    let ground, paper, card, nav, ink, muted, steel, navy, sunrise, gold, accent, link: Color
    let line, lineStrong, highlight, verseRule, progress, bodyText: Color

    static let light = Palette(
        isDark: false,
        ground: Color(hex: 0xF6F2EC), paper: Color(hex: 0xFBF8F3), card: .white, nav: Color(hex: 0xFBF9F5),
        ink: Color(hex: 0x2B2A28), muted: Color(hex: 0x8A857D), steel: Color(hex: 0x5F7F96), navy: Color(hex: 0x1E3A52),
        sunrise: Color(hex: 0xD4755A), gold: Color(hex: 0xE0B35A), accent: Color(hex: 0x5F7F96), link: Color(hex: 0x5F7F96),
        line: Color(hex: 0x5F7F96).opacity(0.18), lineStrong: Color(hex: 0x5F7F96).opacity(0.25),
        highlight: Color(hex: 0xFBE9A8), verseRule: Color(hex: 0xD4755A), progress: Color(hex: 0x5F7F96),
        bodyText: Color(hex: 0x2B2A28)
    )

    static let dark = Palette(
        isDark: true,
        ground: Color(hex: 0x101C30), paper: Color(hex: 0x101C30), card: Color(hex: 0x182A44), nav: Color(hex: 0x0C1626),
        ink: Color(hex: 0xF2EEE8), muted: Color(hex: 0x8FA3BA), steel: Color(hex: 0x5F7F96), navy: Color(hex: 0x2A4A6A),
        sunrise: Color(hex: 0xE79A7F), gold: Color(hex: 0xE0B35A), accent: Color(hex: 0xE0B35A), link: Color(hex: 0xA9C4D8),
        line: .white.opacity(0.08), lineStrong: .white.opacity(0.14),
        highlight: Color(hex: 0xE0B35A).opacity(0.35), verseRule: Color(hex: 0xE0B35A), progress: Color(hex: 0xE0B35A),
        bodyText: Color(hex: 0xE4DDD0)
    )
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

enum ThemeMode: String, CaseIterable, Identifiable {
    case clock, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .clock: "Follow the clock"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// Mode = clock | light | dark, mirrored to profiles.theme_mode like the web app.
/// Clock mode: light 5:00–18:59 local, dark otherwise; the phone's dark mode wins while in clock mode.
@Observable
final class ThemeStore {
    private static let modeKey = "uncovery_theme_mode"
    private static let sizeKey = "uncovery_text_size"

    var mode: ThemeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey); refresh() }
    }
    /// Reading text size step 0/1/2 (the Aa control).
    var textSize: Int {
        didSet { UserDefaults.standard.set(textSize, forKey: Self.sizeKey) }
    }
    private(set) var isDark = false
    private var userId: String?

    init() {
        mode = ThemeMode(rawValue: UserDefaults.standard.string(forKey: Self.modeKey) ?? "") ?? .clock
        let stored = UserDefaults.standard.object(forKey: Self.sizeKey) as? Int
        textSize = (0...2).contains(stored ?? 1) ? (stored ?? 1) : 1
        refresh()
    }

    var palette: Palette { isDark ? .dark : .light }
    var colorScheme: ColorScheme { isDark ? .dark : .light }
    var readingSize: CGFloat { [15.5, 17.5, 20][textSize] }

    func refresh(now: Date = .now) {
        let next: Bool
        switch mode {
        case .light: next = false
        case .dark: next = true
        case .clock:
            let hour = Calendar.current.component(.hour, from: now)
            next = Self.systemIsDark || hour < 5 || hour >= 19
        }
        if next != isDark { isDark = next }
    }

    /// The scene's trait collection is the phone's setting; the window's override does not change it.
    private static var systemIsDark: Bool {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.traitCollection.userInterfaceStyle == .dark
    }

    func adopt(profile: Profile) {
        userId = profile.id
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uncovery_theme_mode") { return }
        #endif
        if let saved = profile.themeMode.flatMap(ThemeMode.init(rawValue:)), saved != mode { mode = saved }
    }

    func choose(_ next: ThemeMode) {
        mode = next
        guard let userId else { return }
        Task {
            // Column arrives with migration 0001; ignore the error until then.
            _ = try? await supabase.from("profiles")
                .update(["theme_mode": next.rawValue])
                .eq("id", value: userId)
                .execute()
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.light
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Font {
    /// Lora on the web; New York (the system serif) on iOS.
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

/// The uppercase tracked label used across the boards.
struct Eyebrow: View {
    let text: String
    var color: Color
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.3)
            .foregroundStyle(color)
    }
}

/// Light: white cards lifted by a soft warm shadow. Dark: raised navy cards with a hairline.
struct CardSurface: ViewModifier {
    @Environment(\.palette) private var palette
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background(palette.card, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(palette.isDark ? palette.line : Color.white.opacity(0.9)))
            .shadow(color: palette.isDark ? .clear : Color(hex: 0x6B4A2E).opacity(0.07), radius: 14, y: 6)
            .shadow(color: palette.isDark ? .clear : Color(hex: 0x6B4A2E).opacity(0.05), radius: 2, y: 1)
    }
}

extension View {
    func cardSurface(radius: CGFloat = 18) -> some View { modifier(CardSurface(radius: radius)) }
}

/// The top of the home screen: first light in the morning palette, a low moon glow at night.
struct DawnBackdrop: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack(alignment: .topTrailing) {
            palette.ground
            LinearGradient(
                stops: palette.isDark
                    ? [.init(color: Color(hex: 0x1C3658), location: 0), .init(color: palette.ground, location: 1)]
                    : [.init(color: Color(hex: 0xF7D9C4), location: 0),
                       .init(color: Color(hex: 0xFAEADB), location: 0.45),
                       .init(color: palette.ground, location: 1)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: 460)
            .frame(maxHeight: .infinity, alignment: .top)
            Circle()
                .fill(palette.isDark ? palette.gold.opacity(0.10) : palette.sunrise.opacity(0.22))
                .frame(width: 320, height: 320)
                .blur(radius: 70)
                .offset(x: 110, y: -120)
        }
        .ignoresSafeArea()
    }
}
