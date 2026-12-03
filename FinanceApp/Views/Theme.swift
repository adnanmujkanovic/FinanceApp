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
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemGroupedBackground)))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// Keeps content readable on wide screens (iPad, split view): centered, at most ~640pt.
    func readableWidth(_ max: CGFloat = 640) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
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
