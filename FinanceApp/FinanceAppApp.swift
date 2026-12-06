import SwiftUI
import SwiftData

@main
struct FinanceAppApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    let container: ModelContainer
    @State private var auth: AuthService
    @State private var sync: SyncEngine
    @State private var backfill: BackfillService
    @State private var investments: InvestmentsService
    @State private var advisor: AdvisorService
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
        _investments = State(initialValue: InvestmentsService(auth: a))
        _advisor = State(initialValue: AdvisorService(auth: a))
        // The sand background behind every list, so screens not yet restyled still match.
        UICollectionView.appearance().backgroundColor = UIColor(Palette.sand)
        UITableView.appearance().backgroundColor = UIColor(Palette.sand)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Palette.forest)
                .environment(auth)
                .environment(sync)
                .environment(backfill)
                .environment(investments)
                .environment(advisor)
                .environment(toast)
                .environment(lock)
                .task { sync.start() }
        }
        .modelContainer(container)
    }
}
