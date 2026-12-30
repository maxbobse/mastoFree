import SwiftUI

/// All visual styling decisions live here. Views read a `Theme` from the environment
/// (`@Environment(\.theme)`) instead of hard-coding colors, fonts, or metrics, so the whole
/// app can be restyled by editing a preset or adding a new one.
struct Theme: Equatable {
    var name: String

    // MARK: Colors (nil = use the system default)
    var accent: Color
    var background: Color?
    var secondaryBackground: Color?
    var primaryText: Color?
    var secondaryText: Color
    var separator: Color?

    // Semantic action colors
    var boostColor: Color
    var favouriteColor: Color
    var bookmarkColor: Color
    var destructive: Color

    // MARK: Typography
    var fontDesign: Font.Design?
    var bodyFont: Font
    var secondaryFont: Font
    var captionFont: Font
    var titleFont: Font
    var detailBodyFont: Font

    // MARK: Metrics
    var rowPadding: CGFloat
    var contentSpacing: CGFloat
    var cornerRadius: CGFloat
    var avatarSize: CGFloat
    var avatarShape: AvatarShape
    var showsRowDividers: Bool

    enum AvatarShape: String, CaseIterable, Identifiable {
        case circle, roundedSquare
        var id: String { rawValue }
        var title: String { self == .circle ? "Circle" : "Rounded square" }
    }

    static let standard = Theme(
        name: "Default",
        accent: .accentColor,
        background: nil,
        secondaryBackground: nil,
        primaryText: nil,
        secondaryText: .secondary,
        separator: nil,
        boostColor: .green,
        favouriteColor: .yellow,
        bookmarkColor: .orange,
        destructive: .red,
        fontDesign: nil,
        bodyFont: .body,
        secondaryFont: .subheadline,
        captionFont: .caption,
        titleFont: .title2.bold(),
        detailBodyFont: .title3,
        rowPadding: 12,
        contentSpacing: 6,
        cornerRadius: 12,
        avatarSize: 44,
        avatarShape: .circle,
        showsRowDividers: true
    )

    static let ocean: Theme = {
        var theme = standard
        theme.name = "Ocean"
        theme.accent = Color(red: 0.0, green: 0.55, blue: 0.75)
        theme.boostColor = Color(red: 0.1, green: 0.7, blue: 0.5)
        theme.fontDesign = .rounded
        theme.cornerRadius = 16
        theme.avatarShape = .roundedSquare
        return theme
    }()

    static let sunset: Theme = {
        var theme = standard
        theme.name = "Sunset"
        theme.accent = Color(red: 0.95, green: 0.4, blue: 0.2)
        theme.favouriteColor = Color(red: 0.95, green: 0.7, blue: 0.1)
        theme.fontDesign = .serif
        theme.cornerRadius = 8
        return theme
    }()

    static let midnight: Theme = {
        var theme = standard
        theme.name = "Midnight"
        theme.accent = Color(red: 0.55, green: 0.5, blue: 1.0)
        theme.background = Color(red: 0.05, green: 0.05, blue: 0.1)
        theme.secondaryBackground = Color(red: 0.1, green: 0.1, blue: 0.18)
        theme.primaryText = .white
        theme.secondaryText = Color.white.opacity(0.6)
        theme.separator = Color.white.opacity(0.12)
        theme.fontDesign = .monospaced
        return theme
    }()

    static let presets: [Theme] = [.standard, .ocean, .sunset, .midnight]
}

// MARK: - Environment

extension EnvironmentValues {
    @Entry var theme: Theme = .standard
}

// MARK: - Store

/// Holds the user's theme choice and persists it.
@Observable
final class ThemeStore {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    var presetName: String { didSet { save() } }
    var appearance: Appearance { didSet { save() } }
    var customAccent: Color? { didSet { save() } }
    var avatarShape: Theme.AvatarShape? { didSet { save() } }

    /// The effective theme: the chosen preset with the user's overrides applied.
    var theme: Theme {
        var theme = Theme.presets.first { $0.name == presetName } ?? .standard
        if let customAccent { theme.accent = customAccent }
        if let avatarShape { theme.avatarShape = avatarShape }
        return theme
    }

    private enum Keys {
        static let preset = "theme.preset"
        static let appearance = "theme.appearance"
        static let accent = "theme.accent"
        static let avatarShape = "theme.avatarShape"
    }

    init() {
        let defaults = UserDefaults.standard
        presetName = defaults.string(forKey: Keys.preset) ?? Theme.standard.name
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        if let components = defaults.array(forKey: Keys.accent) as? [Double], components.count == 3 {
            customAccent = Color(red: components[0], green: components[1], blue: components[2])
        }
        avatarShape = Theme.AvatarShape(rawValue: defaults.string(forKey: Keys.avatarShape) ?? "")
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(presetName, forKey: Keys.preset)
        defaults.set(appearance.rawValue, forKey: Keys.appearance)
        defaults.set(avatarShape?.rawValue, forKey: Keys.avatarShape)
        if let customAccent {
            let resolved = customAccent.resolve(in: EnvironmentValues())
            defaults.set([Double(resolved.red), Double(resolved.green), Double(resolved.blue)], forKey: Keys.accent)
        } else {
            defaults.removeObject(forKey: Keys.accent)
        }
    }

    func resetOverrides() {
        customAccent = nil
        avatarShape = nil
    }
}

// MARK: - View helpers

extension View {
    /// Applies the app-wide theme: tint, font design, text color, and color scheme.
    func applyTheme(_ store: ThemeStore) -> some View {
        modifier(ThemeModifier(store: store))
    }

    /// Fills the view's background with the theme's background color, if it defines one.
    func themedBackground() -> some View {
        modifier(ThemedBackground(secondary: false))
    }

    /// Fills the view's background with the theme's secondary (card) background, if defined.
    func themedCardBackground() -> some View {
        modifier(ThemedBackground(secondary: true))
    }
}

private struct ThemeModifier: ViewModifier {
    let store: ThemeStore

    func body(content: Content) -> some View {
        let theme = store.theme
        content
            .environment(\.theme, theme)
            .tint(theme.accent)
            .fontDesign(theme.fontDesign)
            .foregroundStyle(theme.primaryText ?? Color.primary)
            .preferredColorScheme(theme.background != nil && store.appearance == .system ? .dark : store.appearance.colorScheme)
    }
}

private struct ThemedBackground: ViewModifier {
    @Environment(\.theme) private var theme
    let secondary: Bool

    func body(content: Content) -> some View {
        // Always apply a background (clear when the theme has none) so the content's identity
        // doesn't change when the theme does, which would reset navigation state.
        let color = (secondary ? theme.secondaryBackground : theme.background) ?? Color.clear
        content.background(color, ignoresSafeAreaEdges: .all)
    }
}

/// Shared avatar rendering so the shape and size follow the theme.
struct AvatarView: View {
    @Environment(\.theme) private var theme
    let url: String
    var size: CGFloat?

    var body: some View {
        let side = size ?? theme.avatarSize
        AsyncImage(url: URL(string: url)) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill()
            default: Rectangle().fill(theme.secondaryText.opacity(0.2))
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape(side))
        .accessibilityHidden(true)
    }

    private func shape(_ side: CGFloat) -> AnyShape {
        switch theme.avatarShape {
        case .circle: AnyShape(Circle())
        case .roundedSquare: AnyShape(RoundedRectangle(cornerRadius: side * 0.22))
        }
    }
}
