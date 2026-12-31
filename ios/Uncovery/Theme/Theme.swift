import SwiftUI
import UIKit
import Observation

/// Same palettes as app/globals.css: light = the "morning" boards, dark = the "night" boards.
struct Palette {
    let isDark: Bool
    let ground, paper, card, nav, ink, muted, steel, navy, sunrise, gold, accent, link: Color
    let line, lineStrong, highlight, verseRule, progress, bodyText: Color
    /// A backdrop picture shows behind screens (and cards let a little of it through).
    var photo = false
    /// Which picture: an asset name from `Backdrop.imageName`.
    var photoName = "AuthHero"

    /// This palette over a backdrop picture: same colors, cards slightly see-through.
    func overPhoto(_ name: String = "AuthHero") -> Palette {
        // Secondary text gets more contrast over the photo: measured >= 4.5:1 at the photo's worst spot.
        var p = Palette(isDark: isDark, ground: ground, paper: paper, card: card.opacity(isDark ? 0.9 : 0.95), nav: nav,
                        ink: ink, muted: isDark ? Color(hex: 0xB4C3D4) : Color(hex: 0x4A453F), steel: steel, navy: navy, sunrise: sunrise, gold: gold, accent: accent, link: link,
                        line: line, lineStrong: lineStrong, highlight: highlight, verseRule: verseRule, progress: progress,
                        bodyText: bodyText)
        p.photo = true
        p.photoName = name
        return p
    }

    static let light = Palette(
        isDark: false,
        ground: Color(hex: 0xF6F2EC), paper: Color(hex: 0xFBF8F3), card: .white, nav: Color(hex: 0xFBF9F5),
        // muted and link meet 4.5:1 on ground, paper and white cards.
        ink: Color(hex: 0x2B2A28), muted: Color(hex: 0x6A645B), steel: Color(hex: 0x5F7F96), navy: Color(hex: 0x1E3A52),
        sunrise: Color(hex: 0xD4755A), gold: Color(hex: 0xE0B35A), accent: Color(hex: 0x5F7F96), link: Color(hex: 0x4D6A80),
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

/// What sits behind every screen: the plain ground color, the Sunrise road photo from sign-in,
/// or one of the illustrated scenes.
enum Backdrop: String, CaseIterable, Identifiable {
    case plain, sunrise, water, mountains, field, forest, sea, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .plain: "Plain"
        case .sunrise: "Sunrise road"
        case .water: "Still water"
        case .mountains: "Mountain dawn"
        case .field: "Golden field"
        case .forest: "Forest light"
        case .sea: "Open sea"
        case .night: "Night sky"
        }
    }
    /// The picture behind screens; nil for plain.
    var imageName: String? {
        switch self {
        case .plain: nil
        case .sunrise: "AuthHero"
        case .water: "BackdropWater"
        case .mountains: "BackdropMountains"
        case .field: "BackdropField"
        case .forest: "BackdropForest"
        case .sea: "BackdropSea"
        case .night: "BackdropNight"
        }
    }
}

/// Mode = clock | light | dark, mirrored to profiles.theme_mode like the web app.
/// Clock mode: light 5:00–18:59 local, dark otherwise; the phone's dark mode wins while in clock mode.
@Observable
final class ThemeStore {
    private static let modeKey = "uncovery_theme_mode"
    private static let sizeKey = "uncovery_text_size"
    private static let backdropKey = "uncovery_backdrop"

    var mode: ThemeMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey); refresh() }
    }
    /// Plain or the Sunrise road photo, on this device.
    var backdrop: Backdrop {
        didSet { UserDefaults.standard.set(backdrop.rawValue, forKey: Self.backdropKey) }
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
        backdrop = Backdrop(rawValue: UserDefaults.standard.string(forKey: Self.backdropKey) ?? "") ?? .plain
        refresh()
    }

    var palette: Palette {
        let base: Palette = isDark ? .dark : .light
        return backdrop.imageName.map { base.overPhoto($0) } ?? base
    }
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

    /// The phone's own Light/Dark setting. Read from the screen: the app's dark override (preferredColorScheme)
    /// also reaches the scene's traits, so reading the scene kept clock mode stuck dark after Dark was chosen.
    private static var systemIsDark: Bool {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        return scene?.screen.traitCollection.userInterfaceStyle == .dark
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
    /// Loose text that sits straight on the background gets a frosted backing when the photo is on.
    func readableOnPhoto() -> some View { modifier(ReadableOnPhoto()) }
}

struct ReadableOnPhoto: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        if palette.photo {
            content
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background((palette.isDark ? Palette.dark.ground : Palette.light.paper).opacity(0.92), in: .capsule)
        } else {
            content
        }
    }
}

/// Behind every screen: the plain ground, or the Sunrise road photo.
/// Tints were measured against the photo (WCAG contrast at its brightest and darkest spots):
/// - card screens: dark keeps all text >= 4.5:1; light keeps the photo natural below a wash behind the titles,
///   and any loose text there uses `readableOnPhoto()`.
/// - settings-style screens (`forText`): the photo shows at the top and fades into the solid ground where the
///   text is, the way Apple Music and the App Store treat header art.
struct AppBackground: View {
    @Environment(\.palette) private var palette
    var forText = false

    var body: some View {
        if palette.photo {
            Image(palette.photoName)
                .resizable()
                .scaledToFill()
                .overlay { LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            palette.ground.ignoresSafeArea()
        }
    }

    private var stops: [Gradient.Stop] {
        let c = palette.isDark ? (forText ? Palette.dark.ground : Color(hex: 0x0C1626)) : (forText ? Palette.light.ground : Palette.light.paper)
        let s: [(Double, Double)] = switch (forText, palette.isDark) {
        case (true, true): [(0, 0.74), (0.14, 0.78), (0.34, 1), (1, 1)]
        case (true, false): [(0, 0.7), (0.14, 0.78), (0.34, 1), (1, 1)]
        case (false, true): [(0, 0.76), (0.3, 0.76), (1, 0.84)]
        case (false, false): [(0, 0.7), (0.14, 0.6), (0.22, 0), (1, 0)]
        }
        return s.map { .init(color: c.opacity($0.1), location: $0.0) }
    }
}

/// Settings-style list screens: clear list background, the right backdrop, and the app's own text colors
/// for section headers and footers (the system gray is under 4.5:1 on these backgrounds).
struct FormScreen: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { AppBackground(forText: true) }
            .foregroundStyle(palette.ink, palette.muted)
    }
}

extension View {
    func formScreen() -> some View { modifier(FormScreen()) }
}

/// The backdrops as small previews, three to a row (More → Appearance and onboarding).
struct BackdropChoice: View {
    @Environment(ThemeStore.self) private var theme
    @Environment(\.palette) private var palette

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
            ForEach(Backdrop.allCases) { b in
                Button { withAnimation(.easeInOut(duration: 0.3)) { theme.backdrop = b } } label: {
                    VStack(spacing: 6) {
                        Group {
                            if let name = b.imageName {
                                Image(name).resizable().scaledToFill()
                            } else {
                                (palette.isDark ? Palette.dark.ground : Palette.light.ground)
                            }
                        }
                        .frame(height: 96)
                        .frame(maxWidth: .infinity)
                        .clipShape(.rect(cornerRadius: 12))
                        // Drawn inside the tile so the screen edge never trims it.
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(theme.backdrop == b ? palette.accent : palette.lineStrong, lineWidth: theme.backdrop == b ? 2.5 : 1))
                        Text(b.label).lineLimit(1).minimumScaleFactor(0.8)
                            .font(.caption.weight(theme.backdrop == b ? .semibold : .regular))
                            .foregroundStyle(theme.backdrop == b ? palette.ink : palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(b.label) background")
                .accessibilityAddTraits(theme.backdrop == b ? .isSelected : [])
            }
        }
    }
}

/// The top of the home screen: first light in the morning palette, a low moon glow at night.
struct DawnBackdrop: View {
    @Environment(\.palette) private var palette

    var body: some View {
        if palette.photo {
            AppBackground()
        } else {
            dawn
        }
    }

    private var dawn: some View {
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
