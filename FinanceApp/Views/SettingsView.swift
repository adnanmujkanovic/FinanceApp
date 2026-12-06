import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AuthService.self) private var auth
    @Environment(SyncEngine.self) private var sync
    @Environment(AppLock.self) private var lock
    @State private var backupURL: URL?

    @Query(sort: \Member.name) private var members: [Member]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @State private var newMemberName = ""
    @State private var nudges = Notifications.nudgesEnabled
    @State private var notificationsDenied = false
    @State private var confirmHome = false
    @AppStorage("hideMoney", store: AppGroup.defaults) private var hideMoney = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Sync") {
                    NavigationLink {
                        CatchUpView()
                    } label: {
                        Label("Catch up on the past 3 months", systemImage: "clock.arrow.circlepath")
                    }
                    NavigationLink {
                        SyncSettingsView()
                    } label: {
                        HStack {
                            Label("Family sync", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            Text(syncSummary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("People") {
                    Picker("Logging as", selection: $currentMemberID) {
                        Text("Unset").tag("")
                        ForEach(members) { m in Text(m.name).tag(m.id.uuidString) }
                    }
                    ForEach(members) { m in
                        TextField("Name", text: Binding(
                            get: { m.name },
                            set: { m.name = $0; m.updatedAt = .now; m.needsSync = true }
                        ))
                    }
                    HStack {
                        TextField("Add member", text: $newMemberName)
                        Button("Add") {
                            let name = newMemberName.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty else { return }
                            context.insert(Member(name: name))
                            newMemberName = ""
                        }
                        .disabled(newMemberName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("Manage") {
                    NavigationLink { AccountsSettings() } label: { Label("Accounts", systemImage: "creditcard") }
                    NavigationLink { CategoriesSettings() } label: { Label("Categories", systemImage: "square.grid.2x2") }
                    NavigationLink { RulesSettings() } label: { Label("Keyword rules", systemImage: "text.magnifyingglass") }
                    NavigationLink { WidgetItemsSettings() } label: { Label("Widget items", systemImage: "square.grid.3x2") }
                }

                Section {
                    Toggle(isOn: $nudges) { Label("Budget nudges and bill reminders", systemImage: "bell") }
                        .onChange(of: nudges) { _, on in
                            Task {
                                if on {
                                    let granted = await Notifications.requestAuthorization()
                                    notificationsDenied = !granted
                                    nudges = granted
                                    Notifications.nudgesEnabled = granted
                                } else {
                                    Notifications.nudgesEnabled = false
                                }
                                await Notifications.rescheduleBillReminders(in: context)
                            }
                        }
                    if notificationsDenied {
                        Text("Notifications are off for this app. Turn them on in the iOS Settings app.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Toggle(isOn: Binding(get: { lock.isEnabled }, set: { lock.setEnabled($0) })) { Label("Lock with Face ID", systemImage: "faceid") }
                } header: { Text("Alerts and privacy") } footer: {
                    Text("Nudges fire once when a category passes 80% and 100% of its budget. The lock only covers the app; the lock-screen widget still shows what is left today.")
                }

                Section {
                    Toggle(isOn: $hideMoney) { Label("Hide money on this phone", systemImage: "eye.slash") }
                } footer: {
                    Text("Takes the Spending, Expenses and Budget tabs and the money cards off this phone. Nothing is deleted and everything still syncs. Turn it off to see it again.")
                }

                Section {
                    Button { confirmHome = true } label: {
                        Label("Use this device as the home display", systemImage: "rectangle.on.rectangle")
                    }
                } header: { Text("Home tablet") } footer: {
                    Text("For a shared tablet: shows the calendar, tasks, shopping and meals, and nothing about money. Sign in on the tablet with the same account, then switch this on there.")
                }

                Section("Data") {
                    ShareLink(
                        item: CSVFile(text: CSVExport.make(expenses: expenses, categories: categories, accounts: accounts, members: members)),
                        preview: SharePreview("expenses.csv")
                    ) { Label("Export all entries (CSV)", systemImage: "square.and.arrow.up") }
                    if let backupURL {
                        ShareLink(item: backupURL) { Label("Share the backup file", systemImage: "square.and.arrow.up.on.square") }
                    } else {
                        Button {
                            backupURL = try? Backup.file(in: context, household: auth.householdID ?? UUID())
                        } label: { Label("Back up everything (JSON file)", systemImage: "externaldrive.badge.checkmark") }
                    }
                    NavigationLink { RecentlyDeletedView() } label: {
                        Label("Recently deleted", systemImage: "trash")
                    }
                    LabeledContent("Entries", value: "\(expenses.count)")
                }

                Section("Help") {
                    Label("Action button: iOS Settings → Action Button → Controls → Log expense", systemImage: "button.programmable")
                        .font(.footnote)
                    Label("Siri: say \"Log expense in Finance\", or use the Shortcuts action to pass amount and item.", systemImage: "mic")
                        .font(.footnote)
                }
            }
            .navigationTitle("Me")
            .sandBackground()
            .readableWidth(720)
            .confirmationDialog("Use this device as the home display?", isPresented: $confirmHome, titleVisibility: .visible) {
                Button("Switch to home display", role: .destructive) {
                    HomeMode.purgeMoney(in: context, household: auth.householdID)
                    HomeMode.enabled = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Spending, accounts, bills and loans are removed from this device and stop syncing to it. Leaving the display later needs the device passcode and downloads them again.")
            }
            .onAppear {
                // First launch: log as the only seeded member.
                if currentMemberID.isEmpty, let first = members.first { currentMemberID = first.id.uuidString }
            }
        }
        .floatingAddButton()
    }

    private var syncSummary: String {
        if !auth.isConfigured { return "Not set up" }
        if !auth.isSignedIn { return "Signed out" }
        switch sync.status {
        case .syncing: return "Syncing…"
        case .offline: return "Offline"
        case .failed: return "Error"
        case .idle: return sync.lastSyncAt.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Signed in"
        }
    }
}
