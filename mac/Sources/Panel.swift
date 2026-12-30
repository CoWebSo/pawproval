import SwiftUI

struct Panel: View {
    let monitor: Monitor
    let open: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelContent(
                snapshot: monitor.snapshot,
                isConnected: monitor.connectionError == nil,
                errorMessage: monitor.errorMessage,
                open: open
            )
            Divider().overlay(Palette.border)
            PanelFooter(monitor: monitor, open: open)
        }
        .frame(width: 420)
        .background(Palette.mutedBackground.ignoresSafeArea())
    }
}

private struct PanelFooter: View {
    let monitor: Monitor
    let open: (URL) -> Void

    private static let notificationSettings =
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !monitor.notificationsAllowed {
                Button("Notifications are off. Open settings") { open(Self.notificationSettings) }
                    .buttonStyle(.link)
            }
            if let error = monitor.updater.errorMessage {
                Text(error).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                Toggle("Start at login", isOn: Binding(
                    get: { monitor.startsAtLogin },
                    set: { monitor.setStartsAtLogin($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                version
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.link)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.secondaryText)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var version: some View {
        if monitor.updater.isInstalling {
            Text("Updating…")
        } else if let version = monitor.updater.availableVersion {
            Button("Update to \(version)") { Task { await monitor.updater.install() } }
                .buttonStyle(.link)
                .foregroundStyle(Palette.text)
                .fontWeight(.semibold)
        } else if let check = monitor.updater.manualCheck {
            switch check {
            case .running: Text("Checking…")
            case .upToDate: Text("Up to date")
            case .failed: Text("Couldn’t check for updates")
            }
        } else if Updater.currentVersion == "0" {
            Text("Development build")
        } else {
            Button("Version \(Updater.currentVersion)") { Task { await monitor.updater.checkNow() } }
                .buttonStyle(.link)
                .help("Check for updates")
        }
    }
}

struct PanelContent: View {
    let snapshot: Snapshot?
    let isConnected: Bool
    let errorMessage: String?
    let open: (URL) -> Void

    private var items: [WaitingItem] { snapshot?.items ?? [] }

    /// Without a connection nobody knows whether something is waiting, so the panel doesn't claim that nothing is.
    private var showsEmptyState: Bool { items.isEmpty && isConnected && snapshot?.updatedAt != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty { heading }
            if let errorMessage { ErrorBanner(message: errorMessage) }
            if !items.isEmpty {
                WaitingList(items: items, open: open).modifier(Card())
            } else if showsEmptyState {
                EmptyState().modifier(Card())
            }
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                Text(status(at: timeline.date))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondaryText)
                    .monospacedDigit()
            }
        }
        .padding(16)
    }

    private var heading: some View {
        HStack(spacing: 8) {
            Text("Waiting for you")
                .font(.system(size: 14, weight: .semibold))
            Text("\(items.count)")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(Palette.border.opacity(0.6), in: .capsule)
        }
        .foregroundStyle(Palette.text)
    }

    private func status(at now: Date) -> String {
        guard let snapshot, let updatedAt = snapshot.updatedAt else {
            return isConnected ? "Reading GitHub…" : "Trying again…"
        }
        let repositories = pluralized(snapshot.repositoryCount, "repository", plural: "repositories")
        return "\(repositories) · checked \(elapsedTime(from: updatedAt, to: now)) ago"
    }
}

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Palette.background)
            .clipShape(.rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
    }
}

private struct ErrorBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundStyle(Palette.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Palette.attention.opacity(0.12), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.attention.opacity(0.4)))
    }
}

private struct EmptyState: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: Icon.check)
                .foregroundStyle(Palette.success)
            Text("Nothing is waiting for you")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.text)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

private struct WaitingList: View {
    let items: [WaitingItem]
    let open: (URL) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item != items.first { Divider().overlay(Palette.border) }
                    WaitingRow(item: item, open: open)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct WaitingRow: View {
    let item: WaitingItem
    let open: (URL) -> Void
    @State private var isHovered = false

    private var isApproval: Bool { item.kind == .approval }

    var body: some View {
        Button {
            if let link = item.link { open(link) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(nsImage: isApproval ? Icon.clock : Icon.alert)
                    .foregroundStyle(isApproval ? Palette.attention : Palette.danger)
                    .padding(.top, 1)
                details
                action
            }
            .padding(12)
            .background(isHovered ? Palette.mutedBackground : Palette.background)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .accessibilityLabel(
            isApproval
                ? "Review \(item.targets.joined(separator: ", ")): \(item.title)"
                : "Open the stuck run: \(item.title)")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(2)
            HStack(spacing: 6) {
                ForEach(isApproval ? item.targets : ["Stuck"], id: \.self, content: label)
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text("for \(elapsedTime(from: item.since, to: timeline.date))").lineLimit(1)
                }
            }
            Text(item.subtitle).lineLimit(2)
            if !isApproval {
                Text("No runner picked this up. Cancel the run and start it again.")
                if !item.blockedRuns.isEmpty {
                    Text("Also blocked: \(item.blockedRuns.joined(separator: ", "))")
                }
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Palette.secondaryText)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var action: some View {
        Text(isApproval ? "Review" : "Open run")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isApproval ? .white : Palette.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(isApproval ? Palette.button : Palette.mutedBackground, in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isApproval ? .clear : Palette.border))
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(isApproval ? Palette.secondaryText : Palette.danger)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .circular)
                    .strokeBorder(isApproval ? Palette.border : Palette.danger.opacity(0.5)))
    }
}
