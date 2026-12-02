import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var quickAdd: QuickAddPrefill?

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
            MonthView()
                .tabItem { Label("Month", systemImage: "calendar") }
            EntriesView()
                .tabItem { Label("Entries", systemImage: "list.bullet") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                quickAdd = QuickAddPrefill(item: "")
            } label: {
                Image(systemName: "plus")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.accentColor))
                    .shadow(radius: 4, y: 2)
            }
            .accessibilityLabel("Add expense")
            .padding(.trailing, 20)
            .padding(.bottom, 64) // clears the tab bar
        }
        .sheet(item: $quickAdd) { prefill in
            QuickAddSheet(prefill: prefill)
                .presentationDetents([.large])
        }
        // Widgets and lock screen: financeapp://add?item=Fuel
        .onOpenURL { url in
            guard url.scheme == DeepLink.scheme, url.host == "add" else { return }
            let item = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "item" }?.value ?? ""
            quickAdd = QuickAddPrefill(item: item)
        }
        // Control Center, lock-screen control, Action button, Siri "open quick add".
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, AppGroup.defaults.bool(forKey: "pendingQuickAdd") else { return }
            AppGroup.defaults.set(false, forKey: "pendingQuickAdd")
            quickAdd = QuickAddPrefill(item: "")
        }
    }
}

struct MonthView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Month view",
                systemImage: "chart.bar",
                description: Text("Spent vs budget per category arrives in week 4.")
            )
            .navigationTitle("Month")
        }
    }
}
