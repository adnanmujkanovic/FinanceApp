import SwiftUI
import SwiftData

@main
struct FinanceAppApp: App {
    let container = Persistence.makeContainer()

    init() {
        // Seed before the first view reads the store.
        Seeder.seedIfNeeded(in: container.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}
