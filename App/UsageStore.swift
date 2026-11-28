import Foundation
import WidgetKit
import UserNotifications

@MainActor
final class UsageStore: ObservableObject {
    @Published private(set) var snapshot: UsageSnapshot
    @Published private(set) var isRefreshing = false

    private let scanner = LocalLogScanner()
    private var apiTimer: Timer?
    private var localTimer: Timer?
    private var apiBackoffUntil: Date?
    private var lastWidgetReload = Date.distantPast

    static let apiInterval: TimeInterval = 180     // 3 min — endpoint rate-limits aggressive polling
    static let localInterval: TimeInterval = 60

    init() {
        snapshot = SharedStore.load() ?? UsageSnapshot()
    }

    func start() {
        Notifier.requestAuthorization()
        Task { await refreshAll() }
        apiTimer = Timer.scheduledTimer(withTimeInterval: Self.apiInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshAPI() }
        }
        localTimer = Timer.scheduledTimer(withTimeInterval: Self.localInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshLocal() }
        }
    }

    /// Called when the popover opens — refresh if data is getting stale.
    func refreshIfStale() {
        if let t = snapshot.apiUpdatedAt, Date.now.timeIntervalSince(t) < 60 { return }
        Task { await refreshAll() }
    }

    func refreshAll() async {
        isRefreshing = true
        async let a: Void = refreshAPI(force: true)
        async let l: Void = refreshLocal()
        _ = await (a, l)
        isRefreshing = false
    }

    func refreshAPI(force: Bool = false) async {
        if !force, let until = apiBackoffUntil, until > .now { return }
        do {
            let r = try await UsageAPI.fetch()
            snapshot.session = r.session
            snapshot.weekly = r.weekly
            snapshot.weeklyOpus = r.weeklyOpus
            snapshot.weeklySonnet = r.weeklySonnet
            snapshot.plan = r.plan
            snapshot.apiUpdatedAt = .now
            snapshot.apiError = nil
            apiBackoffUntil = nil
            Notifier.check(session: r.session, weekly: r.weekly)
        } catch UsageAPI.Failure.rateLimited(let ra) {
            apiBackoffUntil = .now.addingTimeInterval(ra ?? 600)
            snapshot.apiError = UsageAPI.Failure.rateLimited(retryAfter: ra).localizedDescription
        } catch {
            snapshot.apiError = error.localizedDescription
        }
        persist(forceWidget: true)
    }

    func refreshLocal() async {
        let stats = await scanner.scan()
        snapshot.local = stats
        snapshot.localUpdatedAt = .now
        persist(forceWidget: false)
    }

    private func persist(forceWidget: Bool) {
        SharedStore.save(snapshot)
        // WidgetKit budgets reloads; API changes always reload, local-only at most every 5 min.
        if forceWidget || Date.now.timeIntervalSince(lastWidgetReload) > 300 {
            WidgetCenter.shared.reloadAllTimelines()
            lastWidgetReload = .now
        }
    }
}

/// Notifies once per window/reset period when crossing 75% and 90%.
enum Notifier {
    private static let thresholds: [Double] = [75, 90]

    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func check(session: LimitWindow?, weekly: LimitWindow?) {
        evaluate(name: "Session 5h", key: "session", window: session)
        evaluate(name: "Weekly", key: "weekly", window: weekly)
    }

    private static func evaluate(name: String, key: String, window: LimitWindow?) {
        guard let w = window else { return }
        let d = UserDefaults.standard
        let period = w.resetsAt.map { String(Int($0.timeIntervalSince1970 / 60)) } ?? "none"
        let periodKey = "notify.\(key).period", levelKey = "notify.\(key).level"
        if d.string(forKey: periodKey) != period {
            d.set(period, forKey: periodKey)
            d.set(0.0, forKey: levelKey)
        }
        let notified = d.double(forKey: levelKey)
        guard let hit = thresholds.last(where: { w.percent >= $0 }), hit > notified else { return }
        d.set(hit, forKey: levelKey)

        let c = UNMutableNotificationContent()
        c.title = "Claude \(name): \(Fmt.percent(w.percent))"
        c.body = "Reset sau \(Fmt.countdown(to: w.resetsAt))."
        c.sound = hit >= 90 ? .default : nil
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "\(key)-\(period)-\(Int(hit))", content: c, trigger: nil))
    }
}
