import SwiftUI
import SwiftData

struct RootView: View {
    @State private var showQuickAdd = false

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
                showQuickAdd = true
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
        .sheet(isPresented: $showQuickAdd) {
            QuickAddSheet()
                .presentationDetents([.large])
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
