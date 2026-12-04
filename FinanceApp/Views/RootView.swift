import SwiftUI
import SwiftData

enum AppTab: String, CaseIterable, Identifiable {
    case today, family, money, me
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .family: "Family"
        case .money: "Money"
        case .me: "Me"
        }
    }

    var icon: String {
        switch self {
        case .today: "sun.max"
        case .family: "house"
        case .money: "creditcard"
        case .me: "person.crop.circle"
        }
    }
}

// Screens open quick add through the environment, so the floating "+" lives inside each tab
// (above the tab bar, and below the sidebar layout on wide screens) without layout guesses.
struct OpenQuickAdd {
    var action: (QuickAddPrefill) -> Void = { _ in }
    func callAsFunction(_ prefill: QuickAddPrefill = QuickAddPrefill(item: "")) { action(prefill) }
}

private struct OpenQuickAddKey: EnvironmentKey {
    static let defaultValue = OpenQuickAdd()
}

extension EnvironmentValues {
    var openQuickAdd: OpenQuickAdd {
        get { self[OpenQuickAddKey.self] }
        set { self[OpenQuickAddKey.self] = newValue }
    }
}

struct FloatingAddButton: ViewModifier {
    @Environment(\.openQuickAdd) private var openQuickAdd
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// On phones the centre "+" in the tab bar adds; the floating button is only for the wide layout.
    func body(content: Content) -> some View {
        if sizeClass != .regular { content } else { floating(content) }
    }

    private func floating(_ content: Content) -> some View {
        content.overlay(alignment: .bottomTrailing) {
            VStack(spacing: 12) {
                Button { openQuickAdd(QuickAddPrefill(item: "", sayIt: true)) } label: {
                    Image(systemName: "mic.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color(.secondarySystemBackground)))
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                }
                .accessibilityLabel("Say it: add by voice")
                Button { openQuickAdd() } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(Color.accentColor))
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                }
                .accessibilityLabel("Add expense")
            }
            .padding(20)
        }
    }
}

extension View {
    func floatingAddButton() -> some View { modifier(FloatingAddButton()) }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.modelContext) private var context
    @Environment(SyncEngine.self) private var sync
    @Environment(AuthService.self) private var auth
    @Environment(ToastState.self) private var toast
    @Environment(AppLock.self) private var lock

    @AppStorage("onboarded", store: AppGroup.defaults) private var onboarded = false
    @AppStorage(HomeMode.key, store: AppGroup.defaults) private var homeMode = false
    @AppStorage("hideMoney", store: AppGroup.defaults) private var hideMoney = false

    @State private var tab: AppTab = .today
    @State private var quickAdd: QuickAddPrefill?

    var body: some View {
        ZStack {
            if homeMode {
                HomeDisplayView()
            } else {
                layout
                    .environment(\.openQuickAdd, OpenQuickAdd { quickAdd = $0 })
                    .overlay(alignment: .top) { toastOverlay }
            }

            if lock.isLocked { LockScreen(lock: lock).transition(.opacity) }
        }
        .sheet(item: $quickAdd) { prefill in
            QuickAddSheet(prefill: prefill)
                .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: .init(get: { !onboarded }, set: { _ in })) {
            OnboardingView { onboarded = true }
        }
        // Widgets and lock screen: financeapp://add?item=Fuel
        .onOpenURL { url in
            guard url.scheme == DeepLink.scheme, url.host == "add" else { return }
            let item = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "item" }?.value ?? ""
            quickAdd = QuickAddPrefill(item: item)
        }
        // Control Center, lock-screen control, Action button, Siri "open quick add".
        .onReceive(NotificationCenter.default.publisher(for: .apnsTokenChanged)) { _ in
            Task { await PushRegistration.sync(auth: auth) }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                if AppGroup.defaults.bool(forKey: "pendingSayIt") {
                    AppGroup.defaults.set(false, forKey: "pendingSayIt")
                    quickAdd = QuickAddPrefill(item: "", sayIt: true)
                } else if AppGroup.defaults.bool(forKey: "pendingQuickAdd") {
                    AppGroup.defaults.set(false, forKey: "pendingQuickAdd")
                    quickAdd = QuickAddPrefill(item: "")
                }
                if !homeMode { CashTransfer.sync(in: context) }
                EventSeries.extend(in: context)
                sync.requestSync()
                Task { await PushRegistration.sync(auth: auth) }
                if !homeMode { Notifications.evaluateNudges(in: context) }
                if !homeMode { Task { await Notifications.rescheduleBillReminders(in: context) } }
                Task { await Notifications.rescheduleEventReminders(in: context); await Notifications.rescheduleRecordReminders(in: context); await Notifications.scheduleBackupReminder(); await Notifications.scheduleReviewReminder() }
                Task {
                    await Notifications.rescheduleTaskReminders(in: context)
                    await Notifications.rescheduleDocumentReminders(in: context)
                    await Notifications.rescheduleWeekPlan(in: context)
                }
            case .background:
                lock.lockIfNeeded()
            default:
                break
            }
        }
        .animation(.easeInOut(duration: 0.2), value: lock.isLocked)
        // Leaving home display: the money tables download again from the start.
        .onChange(of: homeMode) { _, on in if !on { sync.requestSync() } }
    }

    @ViewBuilder
    private var layout: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                List(visibleTabs, selection: Binding<AppTab?>(get: { tab }, set: { if let v = $0 { tab = v } })) { t in
                    Label(t.title, systemImage: t.icon).tag(t)
                }
                .navigationTitle("Family")
            } detail: {
                if tab == .today {
                    HStack(spacing: 0) {
                        screen(.today)
                        Divider()
                        screen(.family)
                    }
                } else {
                    screen(tab)
                }
            }
        } else {
            // All tabs stay alive, so each keeps its place when you switch.
            // The bar is part of the layout (not an overlay), so no screen ever scrolls underneath it.
            VStack(spacing: 0) {
                ZStack {
                    ForEach(visibleTabs) { t in
                        screen(t)
                            .opacity(tab == t ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: tab)
                            .allowsHitTesting(tab == t)
                            .accessibilityHidden(tab != t)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                PhoneTabBar(tabs: visibleTabs, selection: $tab) { quickAdd = $0 }
                    .zIndex(1)
            }
        }
    }

    /// A phone set to "hide money" shows no Money tab; the data stays in sync underneath.
    private var visibleTabs: [AppTab] {
        hideMoney ? AppTab.allCases.filter { $0 != .money } : AppTab.allCases
    }

    @ViewBuilder
    private func screen(_ t: AppTab) -> some View {
        switch t {
        case .today: TodayView()
        case .family: FamilyHubView()
        case .money: MoneyTabView()
        case .me: SettingsView()
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let id = toast.expenseID {
            ToastView(expenseID: id)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - Phone tab bar

/// Today, Family, a centre "+", Money, Me. Tap "+" to add; press and hold to say it.
struct PhoneTabBar: View {
    let tabs: [AppTab]
    @Binding var selection: AppTab
    let openAdd: (QuickAddPrefill) -> Void

    var body: some View {
        let half = (tabs.count + 1) / 2
        HStack(alignment: .top, spacing: 0) {
            ForEach(tabs.prefix(half)) { tabButton($0) }
            addButton
            ForEach(tabs.dropFirst(half)) { tabButton($0) }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(Palette.card)
                .shadow(color: .black.opacity(0.08), radius: 8, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabButton(_ t: AppTab) -> some View {
        let on = selection == t
        return Button {
            Haptics.tap()
            selection = t
        } label: {
            VStack(spacing: 3) {
                Image(systemName: on ? t.icon + ".fill" : t.icon).font(.title3)
                Text(t.title).font(.caption2.weight(on ? .heavy : .semibold))
            }
            .foregroundStyle(on ? Palette.forest : Palette.muted)
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Tap adds an expense; press and hold for voice or a receipt photo.
    private var addButton: some View {
        Menu {
            Button { openAdd(QuickAddPrefill(item: "", sayIt: true)) } label: { Label("Say it", systemImage: "mic.fill") }
            Button { openAdd(QuickAddPrefill(item: "")) } label: { Label("Type it", systemImage: "keyboard") }
        } label: {
            Image(systemName: "plus")
                .font(.title.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 54, height: 54)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.terracotta))
                .shadow(color: Palette.terracotta.opacity(0.35), radius: 8, y: 4)
                .offset(y: -14)
                .frame(maxWidth: .infinity, minHeight: 48)
        } primaryAction: {
            Haptics.tap()
            openAdd(QuickAddPrefill(item: ""))
        }
        .accessibilityLabel("Add expense")
        .accessibilityHint("Press and hold for voice entry")
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// The Money overview: what we are worth, what is free after fixed costs, and the way into the 12-month plan.
struct MoneyOverviewView: View {
    @Query(filter: #Predicate<PlannedPayment> { $0.active }) private var bills: [PlannedPayment]
    @Query(filter: #Predicate<Loan> { $0.active }) private var loans: [Loan]
    @Query(filter: #Predicate<IncomeSource> { $0.active }) private var sources: [IncomeSource]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HomeBalanceCard()
                    let fixed = FixedCosts.make(sources: sources, bills: bills, loans: loans)
                    if fixed.incomeFening > 0 {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Free after fixed costs").font(.subheadline.weight(.heavy))
                                Spacer()
                                Text(Money.format(fening: fixed.availableFening))
                                    .font(.title3.weight(.heavy))
                                    .foregroundStyle(fixed.availableFening >= 0 ? Palette.forest : Palette.terracotta)
                            }
                            BudgetBar(progress: Double(fixed.incomeFening - fixed.availableFening) / Double(fixed.incomeFening), tint: Palette.forest)
                            HStack {
                                Text("Regular income").foregroundStyle(Palette.muted); Spacer()
                                Text(Money.format(fening: fixed.incomeFening))
                            }.font(.subheadline)
                            HStack {
                                Text("Bills, loans, yearly costs").foregroundStyle(Palette.muted); Spacer()
                                Text("-" + Money.format(fening: fixed.incomeFening - fixed.availableFening)).foregroundStyle(Palette.terracotta)
                            }.font(.subheadline)
                        }
                        .card()
                    }
                    NavigationLink { ForecastView() } label: {
                        HStack {
                            Label("Next 12 months", systemImage: "chart.bar.xaxis").font(.subheadline.weight(.heavy))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
                .readableWidth()
            }
            .navigationTitle("Money")
            .sandBackground()
        }
    }
}

/// Spending, expenses and budget in one tab instead of three.
struct MoneyTabView: View {
    enum Part: String, CaseIterable, Identifiable {
        case overview = "Overview", spending = "Spending", expenses = "Expenses", budget = "Budget"
        var id: String { rawValue }
    }
    @State private var part: Part = .overview

    var body: some View {
        VStack(spacing: 0) {
            Picker("Money", selection: $part) {
                ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16).padding(.vertical, 8)
            switch part {
            case .overview: MoneyOverviewView()
            case .spending: MonthView()
            case .expenses: EntriesView()
            case .budget: BudgetView()
            }
        }
        .sandBackground()
    }
}

// MARK: - Toast

/// "Saved 15 KM · Coffee" with the category as an editable chip, shown after quick add.
/// The category is resolved on save, so this is where the family sees it and fixes it.
struct ToastView: View {
    @Environment(\.modelContext) private var context
    @Environment(ToastState.self) private var toast

    @Query private var matches: [Expense]
    @Query(sort: \ExpenseCategory.sortOrder) private var categories: [ExpenseCategory]

    init(expenseID: UUID) {
        _matches = Query(filter: #Predicate<Expense> { $0.id == expenseID })
    }

    var body: some View {
        if let e = matches.first {
            let category = categories.first { $0.id == e.categoryID }
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saved \(Money.format(fening: e.amountFening))")
                        .font(.subheadline.weight(.semibold))
                    if let note = toast.note {
                        Text(note).font(.caption).foregroundStyle(.green).lineLimit(2)
                    } else if !e.item.isEmpty {
                        Text(e.item).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Menu {
                    ForEach(categories.filter { !$0.archived }) { c in
                        Button {
                            ExpenseStore.setCategory(e, to: c, in: context)
                            toast.dismiss()
                        } label: { Label(c.name, systemImage: c.icon) }
                    }
                } label: {
                    Chip(text: category?.name ?? "Pick category", systemImage: "chevron.up.chevron.down",
                         tint: category?.group.color ?? .secondary)
                }
                Button { toast.dismiss() } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel("Dismiss")
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .readableWidth(560)
        }
    }
}

// MARK: - Onboarding

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Member.name) private var members: [Member]
    @State private var name = ""
    let finish: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "plus.circle.fill").font(.system(size: 64)).foregroundStyle(Color.accentColor)
            Text("Log a spend in 5 seconds").font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text("Amount first, one tap to save. Categories fill themselves, widgets and Siri work offline, and your family sees the same numbers.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            TextField("Your name", text: $name)
                .textFieldStyle(.roundedBorder)
                .textContentType(.givenName)
                .submitLabel(.done)
            Button {
                if let me = members.first, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    me.name = name.trimmingCharacters(in: .whitespaces)
                    me.updatedAt = .now
                    me.needsSync = true
                    try? context.save()
                }
                finish()
            } label: {
                Text("Get started").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            Text("Sign in to sync with your partner later in Settings.")
                .font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(28)
        .readableWidth(460)
    }
}
