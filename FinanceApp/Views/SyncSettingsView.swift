import SwiftUI
import SwiftData
import AuthenticationServices

struct SyncSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AuthService.self) private var auth
    @Environment(SyncEngine.self) private var sync

    @State private var nonce = ""
    @State private var householdName = "Our household"
    @State private var memberName = ""
    @State private var inviteCode = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showCatchUp = false
    @Query(sort: \Member.name) private var members: [Member]
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    var body: some View {
        Form {
            if !auth.isConfigured {
                Section {
                    Label("Supabase is not configured", systemImage: "exclamationmark.triangle")
                    Text("Add your project host and publishable key to Config/Local.xcconfig, then rebuild. See docs/SETUP.md.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if !auth.isSignedIn {
                signedOut
            } else if !auth.hasHousehold {
                chooseHousehold
            } else {
                connected
            }

            if let error {
                Section { Text(error).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Family sync")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .overlay { if busy { ProgressView().controlSize(.large) } }
        .sheet(isPresented: $showCatchUp) {
            NavigationStack { CatchUpView(offered: true) }
        }
        .onAppear {
            if memberName.isEmpty { memberName = members.first { $0.id.uuidString == currentMemberID }?.name ?? "" }
        }
    }

    // MARK: States

    private var signedOut: some View {
        Section {
            SignInWithAppleButton(.signIn) { request in
                nonce = Nonce.random()
                request.requestedScopes = [.fullName]
                request.nonce = Nonce.sha256(nonce)
            } onCompletion: { result in
                Task { await handle(result) }
            }
            .frame(height: 48)
        } footer: {
            Text("Your entries stay on this phone until you sign in. Sync keeps every phone in the household and your Claude project on the same data.")
        }
    }

    private var chooseHousehold: some View {
        Group {
            Section {
                TextField("Your name", text: $memberName)
            } header: { Text("You") }

            Section {
                TextField("Household name", text: $householdName)
                Button("Create household and upload my data") {
                    Task { await run { try await sync.createHousehold(name: householdName, memberName: memberName, context: context) } }
                }
                .disabled(memberName.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("First phone") } footer: {
                Text("Uploads this phone's categories, accounts and entries.")
            }

            Section {
                TextField("Invite code", text: $inviteCode)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Join household") {
                    Task { await run { try await sync.joinHousehold(code: inviteCode, memberName: memberName, context: context) } }
                }
                .disabled(inviteCode.trimmingCharacters(in: .whitespaces).isEmpty || memberName.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Partner's phone") } footer: {
                Text("Replaces this phone's starter categories with the household's. Entries you already logged are kept and moved over.")
            }

            Section { Button("Sign out", role: .destructive) { auth.signOut() } }
        }
    }

    private var connected: some View {
        Group {
            Section("Status") {
                LabeledContent("State", value: statusText)
                if let t = sync.lastSyncAt {
                    LabeledContent("Last sync", value: t.formatted(date: .abbreviated, time: .shortened))
                }
                Button("Sync now", systemImage: "arrow.clockwise") { Task { await sync.syncNow() } }
            }

            Section {
                if let code = auth.inviteCode {
                    LabeledContent("Invite code") { Text(code).font(.body.monospaced()).textSelection(.enabled) }
                    ShareLink(item: "Join our household in the Finance app with this code: \(code)") {
                        Label("Share invite", systemImage: "square.and.arrow.up")
                    }
                    Button("New code (old one stops working)") { Task { await auth.rotateInviteCode() } }
                } else {
                    ProgressView()
                }
            } header: { Text("Add your partner") } footer: {
                Text("They install the app, sign in with their Apple ID, and enter this code.")
            }

            Section { Button("Sign out", role: .destructive) { auth.signOut() } } footer: {
                Text("Entries stay on this phone. Sign in again to resume sync.")
            }
        }
        .task { await auth.refreshInviteCode() }
    }

    private var statusText: String {
        switch sync.status {
        case .idle: "Up to date"
        case .syncing: "Syncing…"
        case .offline: "Offline: changes are queued"
        case .failed(let m): "Failed: \(m)"
        }
    }

    // MARK: Actions

    private func handle(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = e.localizedDescription }
        case .success(let auth0):
            guard let cred = auth0.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8)
            else { error = "Apple did not return an identity token."; return }
            if memberName.isEmpty, let given = cred.fullName?.givenName { memberName = given }
            await run {
                try await auth.signInWithApple(idToken: token, nonce: nonce)
                // A second phone or a reinstall reattaches to the existing household automatically.
                try await sync.attachExistingHousehold(context: context)
            }
        }
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        error = nil
        defer { busy = false }
        do { try await work() } catch { self.error = error.localizedDescription; return }
        // First time in a household: offer to collect the past months from email.
        if auth.hasHousehold, !AppGroup.defaults.bool(forKey: "catchUpOffered") {
            AppGroup.defaults.set(true, forKey: "catchUpOffered")
            showCatchUp = true
        }
    }
}
