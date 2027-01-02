import Foundation

func expect(_ condition: Bool, _ description: String) {
    print("\(condition ? "ok  " : "FAIL") \(description)")
    if !condition { exit(1) }
}

// MARK: - Fixtures

let now = Date(timeIntervalSince1970: 1_798_545_600)

func minutesAgo(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

func makeJob(
    _ status: String = "queued", created: Date = minutesAgo(60), name: String = "build", runner: String? = nil
) -> Job {
    Job(name: name, status: status, createdAt: created, runnerName: runner)
}

func makeDeployment(_ environment: String, canApprove: Bool = true) -> PendingDeployment {
    PendingDeployment(environment: .init(name: environment), currentUserCanApprove: canApprove)
}

func makeRun(
    _ id: Int = 1, _ status: String = "waiting", title: String = "Deploy v1",
    jobs: [Job] = [], deployments: [PendingDeployment] = [], host: String = "https://github.com"
) -> OpenRun {
    let run = WorkflowRun(
        id: id, workflowId: 1, name: "v1", runNumber: id, displayTitle: title, status: status,
        updatedAt: minutesAgo(5), htmlUrl: "\(host)/acme/shop/actions/runs/\(id)")
    return OpenRun(run: run, jobs: jobs, deployments: deployments)
}

func makeRepository(_ runs: [OpenRun], canPush: Bool = true) -> Repository {
    Repository(name: "acme/shop", canPush: canPush, workflows: [1: "Deploy"], openRuns: runs)
}

func items(_ runs: OpenRun..., canPush: Bool = true) -> [WaitingItem] {
    waitingItems(in: [makeRepository(runs, canPush: canPush)], at: now)
}

// MARK: - Approvals

let approval = items(makeRun(
    jobs: [makeJob("completed", created: minutesAgo(80)), makeJob("waiting", created: minutesAgo(42))],
    deployments: [makeDeployment("production")]))
expect(approval.map(\.kind) == [.approval], "a run the user may approve is listed")
expect(approval[0].targets == ["production"], "an approval names its environment")
expect(approval[0].since == minutesAgo(42), "the wait begins when the waiting job was created")
expect(approval[0].subtitle == "acme/shop · Deploy #1", "the subtitle names repository, workflow and run number")

let runWithOtherJobs = makeRun(
    1, "in_progress", jobs: [makeJob("in_progress", runner: "a"), makeJob("waiting")],
    deployments: [makeDeployment("status")])
expect(items(runWithOtherJobs).count == 1, "an approval is listed while other jobs of the run are still running")

let othersOnly = makeRun(jobs: [makeJob("waiting")], deployments: [makeDeployment("production", canApprove: false)])
expect(items(othersOnly).isEmpty, "a run only others may approve is not listed")

let mixed = makeRun(deployments: [makeDeployment("production", canApprove: false), makeDeployment("stage")])
expect(items(mixed)[0].targets == ["stage"], "environments only others may approve are left out")

// MARK: - Stuck runs

let stuckRun = makeRun(1, "queued", title: "Update server", jobs: [makeJob(name: "Deploy")])
let blockedRun = makeRun(2, "in_progress", title: "Release v2", jobs: [makeJob("pending")])
let stuck = items(stuckRun, blockedRun)
expect(stuck.map(\.kind) == [.stuck] && stuck[0].targets == ["Deploy"], "a run without a runner is stuck")
expect(stuck[0].blockedRuns == ["Release v2"], "a stuck run names the runs it blocks")
expect(items(makeRun(1, "queued", jobs: [makeJob(created: minutesAgo(9))])).isEmpty, "a run is not stuck within ten minutes")
expect(items(stuckRun, canPush: false).isEmpty, "stuck runs are only listed where the user can push")
expect(items(makeRun(1, "in_progress", jobs: [makeJob("in_progress", runner: "a")])).isEmpty, "a running job is not listed")

// MARK: - Order and links

func waitingRun(since minutes: Double) -> OpenRun {
    makeRun(Int(minutes), title: "\(Int(minutes))", jobs: [makeJob("waiting", created: minutesAgo(minutes))],
            deployments: [makeDeployment("production")])
}
let sorted = waitingItems(
    in: [makeRepository([waitingRun(since: 5)]), makeRepository([waitingRun(since: 50), waitingRun(since: 20)])], at: now)
expect(sorted.map(\.title) == ["50", "20", "5"], "the longest wait comes first, across repositories")

let foreign = makeRun(deployments: [makeDeployment("production")], host: "https://example.com")
expect(items(foreign)[0].link == nil, "links outside github.com are not opened")

// MARK: - Notifications

func makeSnapshot(_ items: [WaitingItem], unreadable: [String] = []) -> Snapshot {
    Snapshot(updatedAt: now, errorMessage: nil, unreadableRepositories: unreadable, repositoryCount: 5, items: items)
}

let first = newItems(in: makeSnapshot(approval), notified: [])
expect(first.items.count == 1, "a new item notifies")
expect(newItems(in: makeSnapshot(approval), notified: first.notified).items.isEmpty, "the same item notifies only once")

let nextEnvironment = items(makeRun(deployments: [makeDeployment("status")]))
expect(newItems(in: makeSnapshot(nextEnvironment), notified: first.notified).items.count == 1,
       "the next environment of the same run notifies again")

let incomplete = newItems(in: makeSnapshot([], unreadable: ["acme/shop"]), notified: first.notified)
expect(newItems(in: makeSnapshot(approval), notified: incomplete.notified).items.isEmpty,
       "an item that was briefly unreadable does not notify again")

let resolved = newItems(in: makeSnapshot([]), notified: first.notified)
expect(newItems(in: makeSnapshot(approval), notified: resolved.notified).items.count == 1,
       "an item that comes back after it was resolved notifies again")

// MARK: - Formatting and versions

let epoch = Date(timeIntervalSince1970: 0)
let durations = [1, 119, 7200, 172_800].map { elapsedTime(from: epoch, to: Date(timeIntervalSince1970: $0)) }
expect(durations == ["1 second", "1 minute", "2 hours", "2 days"], "elapsed time is rounded down to one unit")

expect(newerVersion("v1.2.0", than: "1.1.0") == "1.2.0", "a newer release is offered")
expect(newerVersion("v1.10.0", than: "1.9.3") == "1.10.0", "versions are compared as numbers, not as text")
expect(newerVersion("v1.1.0", than: "1.1.0") == nil, "the same version is not offered")
expect(newerVersion("v1.0.9", than: "1.1.0") == nil, "an older version is not offered")
expect(newerVersion("v9.0.0", than: "0") == nil, "a development build is never updated")
let invalidTags = ["9.0.0", "v9.0", "v9.0.0-beta", "v9.0.0 --clobber"]
expect(invalidTags.allSatisfy { newerVersion($0, than: "1.1.0") == nil }, "tags that are not a version are ignored")

// MARK: - Checking for updates

/// Returns the state right after a manual check, before the result disappears again.
@MainActor func manualCheck(latestRelease: String?) async -> (available: String?, result: Updater.ManualCheck?) {
    let responses = latestRelease.map { ["/repos/CoWebSo/pawproval/releases/latest": #"{"tag_name": "\#($0)"}"#] }
    let updater = Updater(FakeGitHub(responses ?? [:]), installedVersion: "1.0.0")
    let check = Task { await updater.checkNow() }
    while updater.manualCheck == nil && updater.availableVersion == nil { await Task.yield() }
    while updater.manualCheck == .running { await Task.yield() }
    check.cancel()
    return (updater.availableVersion, updater.manualCheck)
}

let withUpdate = await manualCheck(latestRelease: "v1.1.0")
expect(withUpdate.available == "1.1.0" && withUpdate.result == nil, "a manual check offers a newer release")
let withoutUpdate = await manualCheck(latestRelease: "v1.0.0")
expect(withoutUpdate.available == nil && withoutUpdate.result == .upToDate, "a manual check says if the app is up to date")
let failedCheck = await manualCheck(latestRelease: nil)
expect(failedCheck.available == nil && failedCheck.result == .failed, "a manual check says if it failed")

// MARK: - Signatures

let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let archive = folder.appending(path: "Pawproval.zip")
let signature = folder.appending(path: "Pawproval.zip.sig")

func makeKey(_ name: String) throws -> String {
    let file = folder.appending(path: name).path
    expect(try Shell.run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", file) != nil, "the key \(name) is made")
    return try String(contentsOfFile: file + ".pub", encoding: .utf8)
}

func sign(with key: String, purpose: String = "pawproval-release") throws {
    try? FileManager.default.removeItem(at: signature)
    let file = folder.appending(path: key).path
    expect(try Shell.run("/usr/bin/ssh-keygen", "-q", "-Y", "sign", "-f", file, "-n", purpose, archive.path) != nil,
           "the archive is signed with \(key) for \(purpose)")
}

let ourKey = try makeKey("ours")
_ = try makeKey("theirs")
func isSigned() throws -> Bool { try Updater.isSigned(archive, signature: signature, key: ourKey) }

try Data("the app".utf8).write(to: archive)
expect(try !isSigned(), "an update without a signature is refused")
try sign(with: "theirs")
expect(try !isSigned(), "an update signed with another key is refused")
try sign(with: "ours", purpose: "something-else")
expect(try !isSigned(), "a signature for another purpose is refused")
try sign(with: "ours")
expect(try isSigned(), "an update signed with our key is accepted")
let builtInKey = try String(contentsOfFile: "release-key.pub", encoding: .utf8)
expect(try !Updater.isSigned(archive, signature: signature, key: builtInKey), "the built-in key is not the test's")
try Data("another app".utf8).write(to: archive)
expect(try !isSigned(), "an update changed after signing is refused")
expect(try Shell.run("/usr/bin/ssh-keygen", "-l", "-f", "release-key.pub") != nil, "the built-in key is usable")
try FileManager.default.removeItem(at: folder)

// MARK: - Rate limit

func pause(_ statusCode: Int, retryAfter: String? = nil, hasRequestsLeft: Bool = true) -> TimeInterval? {
    pauseEnd(statusCode: statusCode, retryAfter: retryAfter, hasRequestsLeft: hasRequestsLeft,
             rateLimitReset: now + 900, now: now)?.timeIntervalSince(now)
}
expect(pause(403, hasRequestsLeft: false) == 900, "a used up limit pauses until it resets")
expect(pause(429, retryAfter: "30") == 30, "GitHub's own waiting time is kept")
expect(pause(429) == 60, "too many requests pause for a minute")
expect(pause(403) == nil && pause(404, hasRequestsLeft: false) == nil, "other errors don't pause")

// MARK: - Reader

actor FakeGitHub: GitHubAPI {
    var isNearRateLimit: Bool { requests.count >= requestsUntilNearLimit }
    private let requestsUntilNearLimit: Int
    private(set) var requests: [String] = []
    private let responses: [String: String]
    private let isOffline: Bool

    init(_ responses: [String: String] = [:], isOffline: Bool = false, requestsUntilNearLimit: Int = .max) {
        self.requestsUntilNearLimit = requestsUntilNearLimit
        self.responses = responses
        self.isOffline = isOffline
    }

    func dropCache(under path: String) {}

    func get<Value: Decodable & Sendable>(_ path: String) throws -> Value {
        requests.append(path)
        if isOffline { throw GitHubError("GitHub can’t be reached.", affectsEverything: true) }
        // "/runs?per_page=100&status=queued" becomes "/runs queued", every other query is dropped.
        let key = path.replacing(#/\?.*status=/#, with: " ").replacing(#/\?.*/#, with: "")
        guard let json = responses[key] else { throw GitHubError("GitHub answered with status 404.") }
        return try JSONDecoder.github.decode(Value.self, from: Data(json.utf8))
    }
}

func runJSON(_ id: Int, _ status: String) -> String {
    """
    {"id": \(id), "workflow_id": 1, "name": "v1", "run_number": 3, "display_title": "Deploy v1", "status": "\(status)",
     "updated_at": "2026-12-29T10:05:00Z", "html_url": "https://github.com/acme/shop/actions/runs/\(id)"}
    """
}

let runsPath = "/repos/acme/shop/actions/runs"
let github = FakeGitHub([
    "/user/repos": """
        [{"full_name": "acme/shop", "archived": false, "permissions": {"push": true}},
         {"full_name": "acme/archived", "archived": true},
         {"full_name": "acme/no-workflows", "archived": false},
         {"full_name": "acme/unreadable", "archived": false}]
        """,
    "/repos/acme/shop/actions/workflows": #"{"workflows": [{"id": 1, "name": "Deploy"}]}"#,
    "/repos/acme/no-workflows/actions/workflows": #"{"workflows": []}"#,
    "/repos/acme/unreadable/actions/workflows": #"{"workflows": [{"id": 2, "name": "Test"}]}"#,
    "\(runsPath) waiting": #"{"total_count": 1, "workflow_runs": [\#(runJSON(7, "waiting"))]}"#,
    "\(runsPath) queued": #"{"total_count": 2, "workflow_runs": [\#(runJSON(7, "waiting")), \#(runJSON(8, "queued"))]}"#,
    "\(runsPath) in_progress": #"{"total_count": 0, "workflow_runs": []}"#,
    "\(runsPath) pending": #"{"total_count": 0, "workflow_runs": []}"#,
    "\(runsPath)/7/jobs": """
        {"jobs": [{"name": "deploy", "status": "waiting", "created_at": "2026-12-29T10:05:00Z", "runner_name": null}]}
        """,
    "\(runsPath)/7/pending_deployments": """
        [{"environment": {"name": "production"}, "current_user_can_approve": true},
         {"environment": {"name": "other"}, "current_user_can_approve": false}]
        """,
    "\(runsPath)/8/jobs": """
        {"jobs": [{"name": "build", "status": "queued", "created_at": "2026-12-29T11:00:00Z", "runner_name": ""}]}
        """,
    "\(runsPath)/8/pending_deployments": "[]",
])
let reader = Reader(github)
let snapshot = try await reader.refresh()
expect(snapshot.items.map(\.targets) == [["production"], ["build"]], "an approval and a stuck run are read, each once")
expect(snapshot.items.map(\.workflow) == ["Deploy", "Deploy"], "the workflow's name is used, not the run's")
expect(snapshot.unreadableRepositories == ["acme/unreadable"], "an unreadable repository is reported")
expect(snapshot.repositoryCount == 2 && snapshot.errorMessage == nil, "the other repositories are still read")

let requests = await github.requests
expect(!requests.contains { $0.contains("acme/archived") }, "archived repositories are skipped")
expect(!requests.contains { $0.contains("acme/no-workflows/actions/runs") }, "runs are not read without workflows")

_ = try await reader.refresh()
expect(await github.requests.count == requests.count, "nothing is read again before it is due")

do {
    _ = try await Reader(FakeGitHub(isOffline: true)).refresh()
    expect(false, "a refresh throws while GitHub can't be reached")
} catch {
    expect((error as? GitHubError)?.affectsEverything == true, "a refresh throws while GitHub can't be reached")
}

// MARK: - Many runs

/// A repository with the given number of queued runs and, after them, one that waits for approval.
func makeBusyGitHub(queued: Int, total: Int, requestsUntilNearLimit: Int = .max) -> FakeGitHub {
    let ids = 1...queued
    let waiting = queued + 1
    var responses = [
        "/user/repos": #"[{"full_name": "acme/shop", "archived": false, "permissions": {"push": true}}]"#,
        "/repos/acme/shop/actions/workflows": #"{"workflows": [{"id": 1, "name": "Deploy"}]}"#,
        "\(runsPath) queued": #"{"total_count": \#(total), "workflow_runs": [\#(ids.map { runJSON($0, "queued") }.joined(separator: ","))]}"#,
        "\(runsPath) waiting": #"{"total_count": 1, "workflow_runs": [\#(runJSON(waiting, "waiting"))]}"#,
        "\(runsPath) in_progress": #"{"total_count": 0, "workflow_runs": []}"#,
        "\(runsPath) pending": #"{"total_count": 0, "workflow_runs": []}"#,
    ]
    for id in 1...waiting {
        responses["\(runsPath)/\(id)/jobs"] = #"{"jobs": []}"#
        responses["\(runsPath)/\(id)/pending_deployments"] =
            id == waiting ? #"[{"environment": {"name": "production"}, "current_user_can_approve": true}]"# : "[]"
    }
    return FakeGitHub(responses, requestsUntilNearLimit: requestsUntilNearLimit)
}

let few = try await Reader(makeBusyGitHub(queued: 99, total: 99)).refresh()
expect(few.isComplete && few.items.count == 1, "a hundred runs are read completely")

let busyGitHub = makeBusyGitHub(queued: 100, total: 100)
let busy = try await Reader(busyGitHub).refresh()
expect(busy.items.map(\.targets) == [["production"]], "an approval is read before all other runs")
expect(!busy.isComplete && busy.unreadableRepositories == ["acme/shop"], "runs that are left out are reported")
expect(await busyGitHub.requests.count { $0.hasSuffix("pending_deployments") } == 100, "at most a hundred runs are read")

let cut = try await Reader(makeBusyGitHub(queued: 3, total: 250)).refresh()
expect(!cut.isComplete, "runs missing from GitHub's list are reported")

let limitedGitHub = makeBusyGitHub(queued: 99, total: 99, requestsUntilNearLimit: 20)
let limited = try await Reader(limitedGitHub).refresh()
expect(!limited.isComplete, "a refresh that stops early is reported")
expect(await limitedGitHub.requests.count < 40, "a refresh stops when the rate limit runs low")
