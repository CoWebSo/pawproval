import Foundation

/// A workflow run that needs the user's attention.
struct WaitingItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        /// Waits at an environment the user may approve.
        case approval
        /// Has a job that never got a runner.
        case stuck
    }

    let kind: Kind
    let repository: String
    let workflow: String
    let runNumber: Int
    let title: String
    /// The environments to approve, or the jobs without a runner.
    let targets: [String]
    /// Titles of other runs in the same repository that wait behind a stuck one.
    let blockedRuns: [String]
    let since: Date
    let url: String

    /// Includes the targets, so a run that reaches its next environment notifies again.
    var id: String { ([kind.rawValue, url] + targets).joined(separator: " ") }

    /// Nil for anything outside github.com, so a link can never lead elsewhere.
    var link: URL? { url.hasPrefix("https://github.com/") ? URL(string: url) : nil }

    var subtitle: String {
        title == workflow ? "\(repository) · #\(runNumber)" : "\(repository) · \(workflow) #\(runNumber)"
    }
}

/// The result of one refresh.
struct Snapshot: Equatable, Sendable {
    /// Nil until every repository was read once.
    let updatedAt: Date?
    let errorMessage: String?
    let unreadableRepositories: [String]
    let repositoryCount: Int
    let items: [WaitingItem]

    var isComplete: Bool { updatedAt != nil && errorMessage == nil && unreadableRepositories.isEmpty }
}

// MARK: - Rules

/// GitHub usually assigns a runner within seconds.
private let stuckAfter: TimeInterval = 10 * 60

/// Everything that needs the user, longest wait first.
func waitingItems(in repositories: [Repository], at now: Date) -> [WaitingItem] {
    repositories
        .flatMap { repository in
            repository.openRuns.compactMap { run in
                approvalItem(for: run, in: repository) ?? stuckItem(for: run, in: repository, at: now)
            }
        }
        .sorted { $0.since < $1.since }
}

private func approvalItem(for open: OpenRun, in repository: Repository) -> WaitingItem? {
    let approvable = open.deployments.filter(\.currentUserCanApprove)
    guard !approvable.isEmpty else { return nil }

    // GitHub creates a job when its turn comes, so its creation is when the wait began.
    let waitingSince = open.jobs.filter { $0.status == "waiting" }.map(\.createdAt).min()
    return item(.approval, for: open.run, in: repository,
                targets: approvable.map(\.environment.name), since: waitingSince ?? open.run.updatedAt)
}

private func stuckItem(for open: OpenRun, in repository: Repository, at now: Date) -> WaitingItem? {
    let stuckJobs = open.jobs.filter {
        $0.status == "queued" && !$0.hasRunner && now.timeIntervalSince($0.createdAt) > stuckAfter
    }
    guard repository.canPush, let since = stuckJobs.map(\.createdAt).min() else { return nil }

    let blocked = repository.openRuns.filter { other in
        other.run.id != open.run.id
            && (other.run.status == "pending" || other.jobs.contains { $0.status == "pending" })
    }
    return item(.stuck, for: open.run, in: repository,
                targets: stuckJobs.map(\.name), blockedRuns: blocked.map(\.run.displayTitle), since: since)
}

private func item(
    _ kind: WaitingItem.Kind, for run: WorkflowRun, in repository: Repository,
    targets: [String], blockedRuns: [String] = [], since: Date
) -> WaitingItem {
    WaitingItem(
        kind: kind,
        repository: repository.name,
        // run.name can be customised per run, so the workflow's own name comes first.
        workflow: repository.workflows[run.workflowId] ?? run.name ?? "",
        runNumber: run.runNumber,
        title: run.displayTitle,
        targets: targets.removingDuplicates(),
        blockedRuns: blockedRuns.removingDuplicates(),
        since: since,
        url: run.htmlUrl
    )
}

// MARK: - Notifications

/// Returns the items to notify about and the updated set of ids that were notified.
///
/// After an incomplete refresh, ids are kept even if their item is missing. Otherwise a repository that
/// was briefly unreadable would notify a second time.
func newItems(in snapshot: Snapshot, notified: Set<String>) -> (items: [WaitingItem], notified: Set<String>) {
    let current = Set(snapshot.items.map(\.id))
    return (
        items: snapshot.items.filter { !notified.contains($0.id) },
        notified: snapshot.isComplete ? current : notified.union(current)
    )
}

// MARK: - Formatting

func elapsedTime(from start: Date, to end: Date) -> String {
    let seconds = max(0, Int(end.timeIntervalSince(start)))
    switch seconds {
    case ..<60: return pluralized(seconds, "second")
    case ..<3600: return pluralized(seconds / 60, "minute")
    case ..<(48 * 3600): return pluralized(seconds / 3600, "hour")
    default: return pluralized(seconds / 86400, "day")
    }
}

func pluralized(_ count: Int, _ singular: String, plural: String? = nil) -> String {
    "\(count) \(count == 1 ? singular : plural ?? singular + "s")"
}

private extension Array where Element: Hashable {
    func removingDuplicates() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
