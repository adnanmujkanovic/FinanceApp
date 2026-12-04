import SwiftUI
import Observation

extension CategoryGroup {
    var color: Color {
        switch self {
        case .needs: .blue
        case .wants: .orange
        case .savings: .green
        }
    }
}

/// Rounded grouped-background card used across screens.
struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Palette.card))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// Keeps content readable on wide screens (iPad, split view): centered, at most ~640pt.
    func readableWidth(_ max: CGFloat = 640) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}

/// The "day timeline" look: warm sand background, cream cards, forest green, terracotta for what needs you.
enum Palette {
    static let sand = dynamic(0xEFE6D2, 0x16201B)
    static let card = dynamic(0xFBF6EA, 0x1F2B25)
    static let ink = dynamic(0x1E3A2F, 0xEAF1EC)
    static let muted = dynamic(0x6B7A6F, 0xA0B0A6)
    static let forest = dynamic(0x2F6B4F, 0x6FBF93)
    static let terracotta = dynamic(0xC2613A, 0xE08A63)
    static let line = dynamic(0xD8CBAE, 0x33443B)

    private static func ui(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
}

extension View {
    /// Sand screen background that also works behind lists.
    func sandBackground() -> some View {
        scrollContentBackground(.hidden).background(AppBackground())
    }
}

/// Sand with two very soft colour washes, so glass has something to refract.
struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.sand
            GeometryReader { geo in
                RadialGradient(colors: [Palette.forest.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 190)
                    .frame(width: 380, height: 380).position(x: geo.size.width * 0.95, y: geo.size.height * 0.22)
                RadialGradient(colors: [Palette.terracotta.opacity(0.20), .clear], center: .center, startRadius: 0, endRadius: 190)
                    .frame(width: 380, height: 380).position(x: geo.size.width * 0.02, y: geo.size.height * 0.72)
            }
        }
        .ignoresSafeArea()
    }
}

/// Progress ring: the share of today's allowance already spent, with days left in the middle.
struct RingGauge: View {
    let progress: Double
    let centerTop: String
    let centerBottom: String
    var size: CGFloat = 96
    var accessibilityText: String = ""

    private var tint: Color { progress > 1 ? Palette.terracotta : Palette.forest }

    var body: some View {
        ZStack {
            Circle().stroke(Palette.line, lineWidth: 10)
            Circle().trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: progress)
            VStack(spacing: 0) {
                Text(centerTop).font(.system(size: size * 0.28, weight: .heavy, design: .rounded))
                Text(centerBottom).font(.caption2).foregroundStyle(Palette.muted)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText.isEmpty ? "\(centerTop) \(centerBottom)" : accessibilityText)
    }
}

/// One entry on the day timeline: time, a dot on the vertical line, then the card.
struct TimelineRow<Content: View>: View {
    let time: String
    var tint: Color = Palette.forest
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 10) {
            Text(time)
                .font(.caption.weight(.bold)).foregroundStyle(Palette.muted)
                .frame(width: 52, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            ZStack {
                Rectangle().fill(Palette.line).frame(width: 2)
                Circle().fill(tint).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Palette.sand, lineWidth: 3).frame(width: 18, height: 18))
            }
            .frame(width: 18)
            content
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.card))
                .padding(.vertical, 5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(time)
    }
}

/// Liquid Glass (iOS 26 and later) for floating controls; older systems get a frosted material instead.
/// It is used on the navigation layer only (tab bar, add button, action pills), never on content cards.
extension View {
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.glassEffect(Self.glass(tint: tint, interactive: interactive), in: shape)
        } else {
            frostedFallback(shape, tint: tint)
        }
        #else
        frostedFallback(shape, tint: tint)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26, *)
    private static func glass(tint: Color?, interactive: Bool) -> Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
    #endif

    private func frostedFallback<S: Shape>(_ shape: S, tint: Color?) -> some View {
        background(shape.fill(.ultraThinMaterial))
            .background(shape.fill((tint ?? .clear).opacity(0.85)))
            .overlay(shape.stroke(Color.white.opacity(0.25), lineWidth: 0.5))
    }
}

enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}

/// Horizontal progress bar: tinted normally, orange from 80%, red over 100%.
struct BudgetBar: View {
    let progress: Double
    var tint: Color = .accentColor

    private var color: Color { progress > 1 ? .red : progress >= 0.8 ? .orange : tint }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.18))
                Capsule().fill(color)
                    .frame(width: max(0, min(1, progress)) * geo.size.width)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// The small tinted capsule used for categories, accounts and labels.
struct Chip: View {
    let text: String
    var systemImage: String?
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.caption2) }
            Text(text).lineLimit(1)
        }
        .font(.caption)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.16)))
        .foregroundStyle(tint)
    }
}

/// Drives the "Saved" toast shown after quick add; the toast offers a one-tap category fix.
@Observable
@MainActor
final class ToastState {
    private(set) var expenseID: UUID?
    private(set) var note: String?
    private var task: Task<Void, Never>?

    func show(_ id: UUID, note: String? = nil) {
        expenseID = id
        self.note = note
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.expenseID = nil
        }
    }

    func dismiss() {
        task?.cancel()
        expenseID = nil
        note = nil
    }
}
