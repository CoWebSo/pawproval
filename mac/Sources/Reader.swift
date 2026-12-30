import Foundation

/// Keeps track of the open workflow runs in every repository the user can read.
actor Reader {
    private static let maxConcurrentRepositories = 8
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
        try await forEachRepository(due) { reader, name in
            try await reader.recordingErrors(for: name) { try await reader.readOpenRuns(of: name) }
            await reader.markAsRead(name)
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

        try await forEachRepository(Array(names)) { reader, name in
            try await reader.recordingErrors(for: name) { try await reader.readWorkflows(of: name) }
        }
    }

    private func readWorkflows(of name: String) async throws {
        let response: WorkflowsResponse = try await api.get("/repos/\(name)/actions/workflows?per_page=100")
        repositories[name]?.workflows = Dictionary(
            response.workflows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Runs

    private struct RunsResponse: Decodable { let workflowRuns: [WorkflowRun] }
    private struct JobsResponse: Decodable { let jobs: [Job] }

    private func readOpenRuns(of name: String) async throws {
        let api = api
        let path = "/repos/\(name)/actions/runs"

        // Keyed by id, because a run that changes status between two requests is in both responses.
        let runs = try await withThrowingTaskGroup(of: RunsResponse.self) { group in
            for status in Self.openStatuses {
                group.addTask { try await api.get("\(path)?per_page=50&status=\(status)") }
            }
            return try await group.reduce(into: [Int: WorkflowRun]()) { runs, response in
                for run in response.workflowRuns { runs[run.id] = run }
            }
        }

        for previous in repositories[name]?.openRuns ?? [] where runs[previous.run.id] == nil {
            await api.dropCache(under: "\(path)/\(previous.run.id)/")
        }

        repositories[name]?.openRuns = try await withThrowingTaskGroup(of: OpenRun.self) { group in
            for run in runs.values {
                group.addTask {
                    async let jobs: JobsResponse = api.get("\(path)/\(run.id)/jobs?per_page=100")
                    async let deployments: [PendingDeployment] = api.get("\(path)/\(run.id)/pending_deployments")
                    return try await OpenRun(run: run, jobs: jobs.jobs, deployments: deployments)
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
    }

    // MARK: Helpers

    private func forEachRepository(
        _ names: [String], _ body: @escaping @Sendable (Reader, String) async throws -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, name) in names.enumerated() {
                if index >= Self.maxConcurrentRepositories { try await group.next() }
                group.addTask { try await body(self, name) }
            }
            try await group.waitForAll()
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
