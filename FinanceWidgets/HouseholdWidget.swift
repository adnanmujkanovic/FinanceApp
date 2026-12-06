import SwiftUI
import SwiftData
import WidgetKit
import AppIntents

// MARK: - Timeline

struct HouseholdEntry: TimelineEntry {
    let date: Date
    let snapshot: HouseholdSnapshot
}

struct HouseholdProvider: TimelineProvider {
    func placeholder(in context: Context) -> HouseholdEntry {
        HouseholdEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (HouseholdEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { @MainActor in
            completion(HouseholdEntry(date: .now, snapshot: Self.load()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HouseholdEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            // Refresh every 15 minutes so "what is next" stays right; the app also reloads on every change.
            completion(Timeline(entries: [HouseholdEntry(date: now, snapshot: Self.load())],
                                policy: .after(now.addingTimeInterval(15 * 60))))
        }
    }

    @MainActor
    private static func load() -> HouseholdSnapshot {
        HouseholdSnapshot.load(in: Persistence.makeContainer().mainContext)
    }
}

// MARK: - Widgets

struct HouseholdWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HouseholdWidget", provider: HouseholdProvider()) { entry in
            HouseholdWidgetView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Family today")
        .description("Today's events, tasks and the shopping list. Tick things off right here.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct HouseholdLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HouseholdLockWidget", provider: HouseholdProvider()) { entry in
            let s = entry.snapshot
            VStack(alignment: .leading, spacing: 1) {
                if let e = s.events.first {
                    Label("\(e.when) \(e.title)", systemImage: e.symbol).font(.caption.weight(.semibold)).lineLimit(1)
                } else {
                    Label("No events today", systemImage: "calendar").font(.caption)
                }
                Label("\(s.taskCount) task\(s.taskCount == 1 ? "" : "s") due", systemImage: "checklist").font(.caption2)
                Label("\(s.shoppingCount) to buy", systemImage: "cart").font(.caption2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Family at a glance")
        .description("Next event, tasks due and shopping count on the lock screen.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - View

struct HouseholdWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: HouseholdSnapshot

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemMedium: medium
        default: large
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Today").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if let e = snapshot.events.first {
                HStack(spacing: 6) {
                    Image(systemName: e.symbol).foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(e.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(e.when).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Nothing planned").font(.subheadline)
            }
            Spacer(minLength: 0)
            Label("\(snapshot.taskCount) due", systemImage: "checklist").font(.caption)
            Label("\(snapshot.shoppingCount) to buy", systemImage: "cart").font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            column(title: "Today", icon: "calendar") { events(limit: 3) }
            Divider()
            column(title: "To do", icon: "checklist") { tasks(limit: 3) }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                column(title: "Today", icon: "calendar") { events(limit: 4) }
                Divider()
                column(title: "To do", icon: "checklist") { tasks(limit: 4) }
            }
            Divider()
            column(title: "Shopping (\(snapshot.shoppingCount))", icon: "cart") { shopping(limit: 5) }
        }
    }

    private func column<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func events(limit: Int) -> some View {
        if snapshot.events.isEmpty {
            Text("Nothing planned").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(snapshot.events.prefix(limit)) { e in
            HStack(spacing: 5) {
                Image(systemName: e.symbol).font(.caption).foregroundStyle(MemberColor.color(for: e.who.components(separatedBy: ",").first ?? "")).frame(width: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.title).font(.caption.weight(.medium)).lineLimit(1)
                    Text(e.who.isEmpty ? e.when : "\(e.when) · \(e.who)").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func tasks(limit: Int) -> some View {
        if snapshot.tasks.isEmpty {
            Text("All done").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(snapshot.tasks.prefix(limit)) { t in
            Button(intent: DoneTaskIntent(taskID: t.id)) {
                HStack(spacing: 5) {
                    Image(systemName: "circle").font(.caption).foregroundStyle(t.overdue ? Color.red : Color.secondary)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.title).font(.caption.weight(.medium)).lineLimit(1)
                        if !t.assignee.isEmpty {
                            Text(t.assignee).font(.system(size: 10, weight: .semibold)).foregroundStyle(MemberColor.color(for: t.assignee))
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func shopping(limit: Int) -> some View {
        if snapshot.shopping.isEmpty {
            Text("Nothing to buy").font(.caption).foregroundStyle(.secondary)
        }
        ForEach(snapshot.shopping.prefix(limit)) { i in
            Button(intent: BuyItemIntent(itemID: i.id)) {
                HStack(spacing: 5) {
                    Image(systemName: "circle").font(.caption).foregroundStyle(.secondary)
                    Text(i.name).font(.caption.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
        }
    }
}
