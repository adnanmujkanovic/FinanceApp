import SwiftUI
import SwiftData
import WidgetKit
import AppIntents

@main
struct FinanceWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HomeWidget()
        LockCircularWidget()
        LockRectangularWidget()
        HouseholdWidget()
        HouseholdLockWidget()
        PickupLiveActivity()
        LogExpenseControl()
        SayItControl()
    }
}

// MARK: - Timeline

struct FinanceEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// Item name while the 3-second "Saved, tap to undo" state is showing.
    let savedName: String?
}

struct FinanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FinanceEntry {
        FinanceEntry(date: .now, snapshot: .placeholder, savedName: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (FinanceEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { @MainActor in
            completion(FinanceEntry(date: .now, snapshot: Self.load(), savedName: nil))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FinanceEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            let snapshot = Self.load()
            var entries = [FinanceEntry]()
            if let last = LastLogged.recent(now: now) {
                entries.append(FinanceEntry(date: now, snapshot: snapshot, savedName: last.name))
                entries.append(FinanceEntry(date: last.at.addingTimeInterval(LastLogged.undoWindow), snapshot: snapshot, savedName: nil))
            } else {
                entries.append(FinanceEntry(date: now, snapshot: snapshot, savedName: nil))
            }
            // Writes in the app reload timelines at once; this only covers the day rolling over.
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }

    @MainActor
    private static func load() -> WidgetSnapshot {
        WidgetSnapshot.load(in: Persistence.makeContainer().mainContext)
    }
}

// MARK: - Home screen (small + medium)

struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomeWidget", provider: FinanceProvider()) { entry in
            HomeWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Quick expenses")
        .description("Left today and one-tap buttons for your most frequent items.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FinanceEntry

    var body: some View {
        if let name = entry.savedName {
            SavedView(name: name)
        } else if family == .systemSmall {
            small
        } else {
            medium
        }
    }

    private var headline: some View {
        let s = entry.snapshot
        return VStack(alignment: .leading, spacing: 2) {
            Text(s.hasBudget ? "Left today" : "Spent today")
                .font(.caption).foregroundStyle(.secondary)
            Text(Money.format(fening: s.hasBudget ? s.leftTodayFening : s.spentTodayFening))
                .font(.title2.weight(.semibold))
                .foregroundStyle(s.hasBudget && s.leftTodayFening < 0 ? Color.red : Color.primary)
                .minimumScaleFactor(0.7)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            headline
            HStack(spacing: 6) {
                if let first = entry.snapshot.items.first {
                    ItemButton(item: first)
                }
                NewButton(compact: true)
            }
        }
    }

    private var medium: some View {
        let s = entry.snapshot
        let items = Array(s.items.prefix(5))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                headline
                Spacer()
                if s.hasBudget {
                    Text("\(s.monthName): \(Money.format(fening: s.spentMonthFening)) of \(Money.format(fening: s.budgetFening))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    ForEach(0..<3, id: \.self) { i in cell(items, i) }
                }
                GridRow {
                    ForEach(3..<5, id: \.self) { i in cell(items, i) }
                    NewButton(compact: false)
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ items: [WidgetItem], _ i: Int) -> some View {
        if i < items.count { ItemButton(item: items[i]) } else { Color.clear.frame(maxWidth: .infinity) }
    }
}

/// Fixed-price items run the intent in place; variable ones deep-link to quick add.
struct ItemButton: View {
    let item: WidgetItem

    var body: some View {
        if item.isFixedPrice {
            Button(intent: QuickLogItemIntent(item: item.name, amountFening: item.amountFening)) { label }
                .buttonStyle(.plain)
        } else {
            Link(destination: DeepLink.add(item: item.name)) { label }
        }
    }

    private var label: some View {
        VStack(spacing: 1) {
            Text(item.name).font(.caption.weight(.medium)).lineLimit(1)
            Text(item.isFixedPrice ? Money.format(fening: item.amountFening) : "asks amount")
                .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background.opacity(0.7)))
    }
}

struct NewButton: View {
    let compact: Bool

    var body: some View {
        Link(destination: DeepLink.add()) {
            Text(compact ? "+" : "+ New")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.2)))
        }
    }
}

struct SavedView: View {
    let name: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
            Text("Saved \(name)").font(.subheadline.weight(.medium)).lineLimit(1)
            Button(intent: UndoLastLogIntent()) {
                Text("Tap to undo")
                    .font(.caption)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Capsule().fill(Color.secondary.opacity(0.2)))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Lock screen

struct LockCircularWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockCircularWidget", provider: FinanceProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.title2.weight(.semibold))
            }
            .widgetURL(DeepLink.add())
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Add expense")
        .description("Opens quick add from the lock screen.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct LockRectangularWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockRectangularWidget", provider: FinanceProvider()) { entry in
            let s = entry.snapshot
            VStack(alignment: .leading, spacing: 1) {
                Text(s.hasBudget ? "Left today" : "Spent today").font(.caption2)
                Text(Money.format(fening: s.hasBudget ? s.leftTodayFening : s.spentTodayFening))
                    .font(.headline)
                if s.hasBudget {
                    Text("of \(Money.format(fening: s.allowanceFening + s.spentTodayFening))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(DeepLink.add())
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Left today")
        .description("What is left to spend today.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Control (iOS 18): Control Center, lock-screen button, Action button

struct LogExpenseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.financeapp.logexpense") {
            ControlWidgetButton(action: OpenQuickAddIntent()) {
                Label("Log expense", systemImage: "plus.circle.fill")
            }
        }
        .displayName("Log expense")
        .description("Open quick add with the keypad ready.")
    }
}

/// Lock-screen / Control Center / Action button: opens the app straight on the Say it microphone.
struct SayItControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.financeapp.sayit") {
            ControlWidgetButton(action: OpenSayItIntent()) {
                Label("Say it", systemImage: "mic.circle.fill")
            }
        }
        .displayName("Say it")
        .description("Say what you bought, or a task, in one sentence.")
    }
}
