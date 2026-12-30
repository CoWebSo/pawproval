import Foundation

// The parts of GitHub's API responses that the app uses.

struct WorkflowRun: Decodable, Sendable {
    let id: Int
    let workflowId: Int
    let name: String?
    let runNumber: Int
    let displayTitle: String
    let status: String
    let updatedAt: Date
    let htmlUrl: String
}

struct Job: Decodable, Sendable {
    let name: String
    let status: String
    let createdAt: Date
    let runnerName: String?

    var hasRunner: Bool { runnerName?.isEmpty == false }
}

struct PendingDeployment: Decodable, Sendable {
    struct Environment: Decodable, Sendable { let name: String }

    let environment: Environment
    let currentUserCanApprove: Bool
}

/// A workflow run that has not finished yet.
struct OpenRun: Sendable {
    let run: WorkflowRun
    let jobs: [Job]
    let deployments: [PendingDeployment]
}

struct Repository: Sendable {
    let name: String
    var canPush = false
    /// Workflow names by workflow id.
    var workflows: [Int: String] = [:]
    var openRuns: [OpenRun] = []
    var errorMessage: String?
}
