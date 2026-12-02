import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]
    @Query(sort: \Member.name) private var members: [Member]

    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""
    @State private var newMemberName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Who am I") {
                    Picker("Logging as", selection: $currentMemberID) {
                        Text("Unset").tag("")
                        ForEach(members) { m in Text(m.name).tag(m.id.uuidString) }
                    }
                }

                Section("Members") {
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

                Section("Accounts") {
                    ForEach(accounts) { a in
                        HStack {
                            Text(a.name)
                            Spacer()
                            Text(a.type.rawValue).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Categories") {
                    ForEach(categories.filter { !$0.archived }) { c in
                        HStack {
                            Label(c.name, systemImage: c.icon)
                            Spacer()
                            Text(c.group.rawValue).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Sync") {
                    Text("Not connected. Supabase sync arrives in week 3.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                // First launch: log as the only seeded member.
                if currentMemberID.isEmpty, let first = members.first {
                    currentMemberID = first.id.uuidString
                }
            }
        }
    }
}
