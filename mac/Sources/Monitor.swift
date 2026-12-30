import AppKit
import Observation
import ServiceManagement
import UserNotifications

/// Refreshes the list of waiting runs and sends a notification for each new one.
@MainActor @Observable
final class Monitor: NSObject, UNUserNotificationCenterDelegate {
    private(set) var snapshot: Snapshot?
    /// Set while GitHub can't be read at all.
    private(set) var connectionError: String?
    private(set) var notificationsAllowed = true
    private(set) var startsAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored let updater: Updater
    @ObservationIgnored private let reader: Reader
    @ObservationIgnored private var activity: NSObjectProtocol?

    private enum DefaultsKey {
        static let notifiedItems = "notifiedItems"
        static let hasLaunchedBefore = "hasLaunchedBefore"
    }

    override init() {
        let github = GitHub()
        reader = Reader(github)
        updater = Updater(github)
    }

    var waitingCount: Int { snapshot?.items.count ?? 0 }

    var errorMessage: String? {
        if let connectionError {
            return waitingCount > 0 ? "\(connectionError) This list may be out of date." : connectionError
        }
        if let error = snapshot?.errorMessage { return error }
        if let names = snapshot?.unreadableRepositories, !names.isEmpty {
            return "Couldn’t read \(names.joined(separator: ", ")). Something may be missing here."
        }
        return nil
    }

    func start() {
        // Keeps macOS from suspending the app, which would delay notifications.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checks GitHub for waiting runs")
        UNUserNotificationCenter.current().delegate = self
        enableStartAtLoginOnFirstLaunch()
        // Separate tasks, because the permission request only returns once the user has answered it.
        Task { await requestNotificationPermission() }
        Task {
            while true {
                await refresh()
                await updater.checkIfDue()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func refresh() async {
        do {
            let snapshot = try await reader.refresh()
            connectionError = nil
            self.snapshot = snapshot
            await notify(about: snapshot)
        } catch {
            connectionError = error.localizedDescription
        }
    }

    // MARK: Notifications

    private func notify(about snapshot: Snapshot) async {
        guard snapshot.updatedAt != nil else { return }
        let defaults = UserDefaults.standard
        let center = UNUserNotificationCenter.current()
        // Without an answer to the permission request, items would be marked as notified but never shown.
        guard await center.notificationSettings().authorizationStatus != .notDetermined else { return }
        let alreadyNotified = Set(defaults.stringArray(forKey: DefaultsKey.notifiedItems) ?? [])
        let (items, notified) = newItems(in: snapshot, notified: alreadyNotified)
        defaults.set(notified.sorted(), forKey: DefaultsKey.notifiedItems)

        for item in items {
            let content = UNMutableNotificationContent()
            content.title = switch item.kind {
            case .approval: "Waiting for you: \(item.targets.joined(separator: ", "))"
            case .stuck: "A run is stuck"
            }
            content.body = "\(item.title)\n\(item.repository) #\(item.runNumber)"
            content.sound = .default
            content.userInfo = ["url": item.link?.absoluteString ?? ""]
            try? await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
        }

        let outdated = await center.deliveredNotifications().map(\.request.identifier).filter { !notified.contains($0) }
        if !outdated.isEmpty { center.removeDeliveredNotifications(withIdentifiers: outdated) }
    }

    private func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        notificationsAllowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let string = response.notification.request.content.userInfo["url"] as? String,
              let url = URL(string: string)
        else { return }
        await MainActor.run { _ = NSWorkspace.shared.open(url) }
    }

    // MARK: Settings

    /// Only on the first launch, so the app doesn't turn it back on after the user has turned it off.
    private func enableStartAtLoginOnFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: DefaultsKey.hasLaunchedBefore) else { return }
        UserDefaults.standard.set(true, forKey: DefaultsKey.hasLaunchedBefore)
        setStartsAtLogin(true)
    }

    func setStartsAtLogin(_ enabled: Bool) {
        if enabled {
            try? SMAppService.mainApp.register()
        } else {
            try? SMAppService.mainApp.unregister()
        }
        refreshSettings()
    }

    /// Both settings can also be changed in System Settings.
    func refreshSettings() {
        startsAtLogin = SMAppService.mainApp.status == .enabled
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus == .authorized
        }
    }
}
