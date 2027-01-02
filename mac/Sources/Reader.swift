import Foundation

/// Keeps track of the open workflow runs in every repository the user can read.
actor Reader {
    private static let maxConcurrentRepositories = 8
    private static let maxConcurrentRuns = 4
    /// Per repository, and the most GitHub lists at once. Each run takes two requests.
    private static let maxRuns = 100
    private static let openStatuses = ["waiting", "queued", "in_progress", "pending"]

    private enum Interval {
        static let withOpenRuns: TimeInterval = 20
        static let idle: TimeInterval = 60
        static let nearRateLimit: TimeInterval = 300
        static let repositoryList: TimeInterval = 600
    }

    private let api: any GitHubAPI
    private var repositories: [String: Repository] = [:]
    private var lastRead: [String: Date] = [:]
    private var nextListUpdate = Date.distantPast
    private var updatedAt: Date?
    private var errorMessage: String?

    init(_ api: any GitHubAPI) { self.api = api }

    /// Reads every repository that is due. Throws only if GitHub can't be read at all; what was read before is kept.
    func refresh() async throws -> Snapshot {
        if Date.now >= nextListUpdate { try await updateRepositoryList() }

        let isNearRateLimit = await api.isNearRateLimit
        let due = repositories.values.filter { isDue($0, isNearRateLimit: isNearRateLimit) }.map(\.name)
        _ = try await concurrently(due, atMost: Self.maxConcurrentRepositories) { name in
            try await self.recordingErrors(for: name) {
                try await self.readOpenRuns(of: name, isNearRateLimit: isNearRateLimit)
            }
            await self.markAsRead(name)
        }
        if !repositories.isEmpty { updatedAt = .now }
        return snapshot()
    }

    private func snapshot() -> Snapshot {
        let sorted = repositories.values.sorted { $0.name < $1.name }
        return Snapshot(
            updatedAt: updatedAt,
            errorMessage: errorMessage,
            unreadableRepositories: sorted.filter { $0.errorMessage != nil }.map(\.name),
            repositoryCount: sorted.count { !$0.workflows.isEmpty },
            items: waitingItems(in: sorted, at: .now)
        )
    }

    private func isDue(_ repository: Repository, isNearRateLimit: Bool) -> Bool {
        guard !repository.workflows.isEmpty else { return false }
        guard let lastRead = lastRead[repository.name] else { return true }
        let interval = if isNearRateLimit {
            Interval.nearRateLimit
        } else if repository.openRuns.isEmpty {
            Interval.idle
        } else {
            Interval.withOpenRuns
        }
        return Date.now.timeIntervalSince(lastRead) >= interval
    }

    private func markAsRead(_ name: String) { lastRead[name] = .now }

    // MARK: Repositories and workflows

    private struct RepositoryResponse: Decodable {
        struct Permissions: Decodable { let push: Bool }
        let fullName: String
        let archived: Bool
        let permissions: Permissions?
    }

    private struct WorkflowsResponse: Decodable {
        struct Workflow: Decodable { let id: Int; let name: String }
        let workflows: [Workflow]
    }

    private func updateRepositoryList() async throws {
        do {
            try await readRepositories()
            errorMessage = nil
        } catch let error as GitHubError where error.affectsEverything {
            throw error
        } catch {
            errorMessage = error.localizedDescription
        }
        nextListUpdate = .now + (errorMessage == nil ? Interval.repositoryList : Interval.idle)
    }

    private func readRepositories() async throws {
        var found: [RepositoryResponse] = []
        for page in 1... {
            let batch: [RepositoryResponse] = try await api.get(
                "/user/repos?per_page=100&page=\(page)&affiliation=owner,collaborator,organization_member&sort=full_name")
            found += batch
            if batch.count < 100 { break }
        }
        let active = found.filter { !$0.archived }
        for repository in active {
            let name = repository.fullName
            repositories[name, default: Repository(name: name)].canPush = repository.permissions?.push ?? false
        }
        let names = Set(active.map(\.fullName))
        repositories = repositories.filter { names.contains($0.key) }

        _ = try await concurrently(Array(names), atMost: Self.maxConcurrentRepositories) { name in
            try await self.recordingErrors(for: name) { try await self.readWorkflows(of: name) }
        }
    }

    private func readWorkflows(of name: String) async throws {
        let response: WorkflowsResponse = try await api.get("/repos/\(name)/actions/workflows?per_page=100")
        repositories[name]?.workflows = Dictionary(
            response.workflows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Runs

    private struct RunsResponse: Decodable { let totalCount: Int; let workflowRuns: [WorkflowRun] }
    private struct JobsResponse: Decodable { let jobs: [Job] }

    private func readOpenRuns(of name: String, isNearRateLimit: Bool) async throws {
        let api = api
        let path = "/repos/\(name)/actions/runs"

        let responses: [RunsResponse] = try await concurrently(Self.openStatuses, atMost: Self.openStatuses.count) {
            try await api.get("\(path)?per_page=\(Self.maxRuns)&status=\($0)")
        }
        // Keyed by id, because a run that changes status between two requests is in both responses.
        let found = Dictionary(
            responses.flatMap(\.workflowRuns).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        // Approvals matter most, and what has waited longest.
        let runs = found.values
            .sorted { ($0.status == "waiting" ? 0 : 1, $0.id) < ($1.status == "waiting" ? 0 : 1, $1.id) }
            .prefix(Self.maxRuns)

        let ids = Set(runs.map(\.id))
        for previous in repositories[name]?.openRuns ?? [] where !ids.contains(previous.run.id) {
            await api.dropCache(under: "\(path)/\(previous.run.id)/")
        }

        repositories[name]?.openRuns = try await concurrently(Array(runs), atMost: Self.maxConcurrentRuns) { run in
            // Leaves the rest of the limit to others. The next attempt is at the slower pace.
            if !isNearRateLimit, await api.isNearRateLimit { throw GitHubError("GitHub’s rate limit is running low.") }
            async let jobs: JobsResponse = api.get("\(path)/\(run.id)/jobs?per_page=100")
            async let deployments: [PendingDeployment] = api.get("\(path)/\(run.id)/pending_deployments")
            return try await OpenRun(run: run, jobs: jobs.jobs, deployments: deployments)
        }

        // Shown as an error, so a missing approval doesn't go unnoticed.
        if found.count > Self.maxRuns || responses.contains(where: { $0.totalCount > Self.maxRuns }) {
            throw GitHubError("There are too many open runs to read them all.")
        }
    }

    // MARK: Helpers

    /// Returns the results in the order they arrive.
    private func concurrently<Element: Sendable, Result: Sendable>(
        _ elements: [Element], atMost limit: Int, _ body: @escaping @Sendable (Element) async throws -> Result
    ) async throws -> [Result] {
        try await withThrowingTaskGroup(of: Result.self) { group in
            var results: [Result] = []
            for (index, element) in elements.enumerated() {
                if index >= limit, let result = try await group.next() { results.append(result) }
                group.addTask { try await body(element) }
            }
            for try await result in group { results.append(result) }
            return results
        }
    }

    /// Stores an error that concerns one repository, so the others are still read.
    private func recordingErrors(for name: String, _ body: @Sendable () async throws -> Void) async throws {
        do {
            try await body()
            repositories[name]?.errorMessage = nil
        } catch let error as GitHubError where error.affectsEverything {
            throw error
        } catch {
            repositories[name]?.errorMessage = error.localizedDescription
        }
    }
}
