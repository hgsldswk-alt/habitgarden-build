import SwiftUI
import UIKit
import UserNotifications

private final class GardenNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        guard let garden = try? Repository.shared().read(),
              Reminders.shouldPresent(notification.request, garden: garden, pro: AccessCache.unlocked, now: Date())
        else { return [] }
        return [.banner, .sound]
    }
}

@main
@MainActor
struct HabitGardenApp: App {
    @StateObject private var store: GardenStore
    @Environment(\.scenePhase) private var phase
    private let notificationDelegate = GardenNotificationDelegate()

    private let usesDemoData: Bool

    nonisolated private static var unitTestHost: Bool {
        #if DEBUG
        let process = ProcessInfo.processInfo
        return process.environment["XCTestConfigurationFilePath"] != nil && !process.arguments.contains("-demo")
        #else
        return false
        #endif
    }

    init() {
        let initialStore = Self.unitTestHost ? GardenStore(arguments: ["-demo", "today"]) : GardenStore()
        _store = StateObject(wrappedValue: initialStore)
        usesDemoData = initialStore.isDemo
        guard !Self.unitTestHost else { return }
        if !usesDemoData { UNUserNotificationCenter.current().delegate = notificationDelegate }
        let title: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor(Palette.ink)]
        UINavigationBar.appearance().largeTitleTextAttributes = title
        UINavigationBar.appearance().titleTextAttributes = title
        GardenPhotos.warm(initialStore.habits)
    }

    var body: some Scene {
        WindowGroup {
            GardenRoot()
                .environmentObject(store)
                .environment(\.calendar, store.calendar)
                .tint(store.accent)
                .task { await store.listenForPurchases() }
                .onChange(of: phase, initial: true) { _, value in
                    if value == .active {
                        store.activate()
                        Task { await store.refreshEntitlements() }
                    } else if value == .background && !store.isDemo {
                        Maintenance.schedule()
                        store.makeSnapshot()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    store.activate()
                }
                .alert(L("提示"), isPresented: Binding(get: { store.problem != nil },
                                                    set: { if !$0 { store.problem = nil } })) {
                    Button(L("好")) { store.problem = nil }
                } message: { Text(store.problem ?? "") }
        }
        .backgroundTask(.appRefresh(Maintenance.identifier)) { [usesDemoData] in
            guard !usesDemoData else { return }
            await Maintenance.run()
        }
    }
}

private struct GardenRoot: View {
    @EnvironmentObject private var store: GardenStore
    @State private var tab = 0
    @State private var detail: UUID?
    @State private var gardenPath: [UUID] = []
    @State private var stackIDs = [UUID(), UUID(), UUID(), UUID()]

    private func show(_ index: Int, root: Bool = false) {
        if root || tab == index {
            if index == 0 { detail = nil }
            if index == 1 { gardenPath.removeAll() }
            stackIDs[index] = UUID()
        }
        tab = index
    }

    var body: some View {
        Group {
            switch store.demo {
            case "add": TemplatesView()
            case "detail":
                if let item = store.habits.first { NavigationStack { DetailView(id: item.id) } }
            case "share": MonthlyReportView(date: store.today)
            case "paywall": PaywallView()
            default: tabs
            }
        }
        .blur(radius: store.flowerReward == nil ? 0 : 3)
        .allowsHitTesting(store.flowerReward == nil)
        .accessibilityHidden(store.flowerReward != nil)
        .overlay {
            if let id = store.flowerReward {
                FlowerRewardView {
                    store.flowerReward = nil
                } choosePot: {
                    store.flowerReward = nil
                    show(1, root: true)
                    gardenPath = [id]
                }
            }
        }
        .sheet(isPresented: $store.showPaywall) { PaywallView() }
        .onOpenURL { url in
            guard url.scheme == "habitgarden", !store.isDemo else { return }
            store.activate()
            switch url.host {
            case "unlock": store.showPaywall = !store.isPro
            case "garden": show(1, root: true)
            case "habit":
                show(0, root: true)
                if let id = UUID(uuidString: url.lastPathComponent), store.habits.contains(where: { $0.id == id }) {
                    detail = id
                }
            default: show(0, root: true)
            }
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            TabView(selection: $tab) {
                NavigationStack {
                    TodayView().navigationDestination(item: $detail) { id in DetailView(id: id) }
                }
                .id(stackIDs[0]).toolbar(.hidden, for: .tabBar).tag(0)
                NavigationStack(path: $gardenPath) {
                    GardenView()
                        .navigationDestination(for: UUID.self) { id in PotPicker(id: id) }
                }
                    .id(stackIDs[1]).toolbar(.hidden, for: .tabBar).tag(1)
                NavigationStack { StatsView() }
                    .id(stackIDs[2]).toolbar(.hidden, for: .tabBar).tag(2)
                NavigationStack { SettingsView() }
                    .id(stackIDs[3]).toolbar(.hidden, for: .tabBar).tag(3)
            }
            GardenTabs(selection: tab, select: { show($0) })
        }
        .gardenBackground()
        .onAppear {
            if store.demo == "garden" { tab = 1 }
            if store.demo == "stats" { tab = 2 }
        }
    }
}

private struct GardenTabs: View {
    let selection: Int
    let select: (Int) -> Void
    @EnvironmentObject private var store: GardenStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .caption) var size: CGFloat = 13

    var body: some View {
        HStack(spacing: 0) {
            tab(0, "nav_today", L("今天"))
            tab(1, "nav_garden", L("花园"))
            tab(2, "nav_stats", L("统计"))
            tab(3, "nav_settings", L("设置"))
        }
        .padding(.vertical, 6).padding(.horizontal, 6)
        .frame(maxWidth: 640)
        .gardenSurface(radius: 19)
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 6)
        .frame(maxWidth: .infinity)
    }

    private func tab(_ index: Int, _ asset: String, _ title: String) -> some View {
        let selected = selection == index
        let side: CGFloat = sizeClass == .regular ? 40 : 35
        return Button { select(index) } label: {
            VStack(spacing: 3) {
                GardenImage(asset)
                    .scaledToFit()
                    .frame(width: side, height: side)
                    .shadow(color: .brown.opacity(0.32), radius: 1.4, x: 1.5, y: 2)
                Text(title)
                    .font(.system(size: min(21, size), weight: selected ? .heavy : .bold))
                    .foregroundStyle(selected ? store.accent : Palette.muted)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
