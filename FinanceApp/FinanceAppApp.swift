import SwiftUI
import SwiftData

@main
struct FinanceAppApp: App {
    let container: ModelContainer
    @State private var auth: AuthService
    @State private var sync: SyncEngine
    @State private var backfill: BackfillService
    @State private var toast = ToastState()
    @State private var lock = AppLock()

    init() {
        let c = Persistence.makeContainer()
        container = c
        // Seed before the first view reads the store.
        Seeder.seedIfNeeded(in: c.mainContext)
        let a = AuthService()
        _auth = State(initialValue: a)
        _sync = State(initialValue: SyncEngine(auth: a, container: c))
        _backfill = State(initialValue: BackfillService(auth: a))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .environment(sync)
                .environment(backfill)
                .environment(toast)
                .environment(lock)
                .task { sync.start() }
        }
        .modelContainer(container)
    }
}
