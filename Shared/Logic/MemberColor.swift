import SwiftUI

/// One stable colour per family member, taken from the name, so Ema is always the same colour everywhere
/// (timeline, pocket money, widgets) without storing or syncing anything.
enum MemberColor {
    static let palette: [Color] = [
        Color(red: 0.184, green: 0.420, blue: 0.310),   // forest
        Color(red: 0.851, green: 0.510, blue: 0.169),   // amber
        Color(red: 0.482, green: 0.380, blue: 0.788),   // violet
        Color(red: 0.851, green: 0.341, blue: 0.478),   // rose
        Color(red: 0.180, green: 0.525, blue: 0.671),   // blue
        Color(red: 0.761, green: 0.380, blue: 0.227),   // terracotta
    ]

    /// Same name, same colour, on every device (a hand-rolled hash: Swift's own is different on every launch).
    static func color(for name: String) -> Color {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return .secondary }
        let h = key.unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7FFFFFFF }
        return palette[h % palette.count]
    }
}

/// A small round avatar with the first letter, in the member's colour.
struct MemberDot: View {
    let name: String
    var size: CGFloat = 22

    var body: some View {
        Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
            .font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(MemberColor.color(for: name)))
            .accessibilityHidden(true)
    }
}
