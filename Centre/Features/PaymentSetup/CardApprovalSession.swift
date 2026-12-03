import Foundation
import Observation

enum CardApprovalAttempt: Equatable {
    case completed
    case requiresReconfirmation
    case failed(String)
}

@MainActor
@Observable
final class CardApprovalSession {
    typealias ApprovalOperation =
        (CardApprovalCandidate) throws -> CardApprovalResult

    private let approve: ApprovalOperation
    private(set) var candidate: CardApprovalCandidate?
    private(set) var notice: String?
    private(set) var isPresented = false

    init(approve: @escaping ApprovalOperation) {
        self.approve = approve
    }

    func begin(_ candidate: CardApprovalCandidate) {
        self.candidate = candidate
        notice = nil
        isPresented = true
    }

    func cancel() {
        candidate = nil
        notice = nil
        isPresented = false
    }

    func confirm() -> CardApprovalAttempt {
        guard let candidate else { return .completed }

        do {
            switch try approve(candidate) {
            case .recorded, .futureOnly, .alreadyRecorded:
                cancel()
                return .completed
            case .requiresReconfirmation(let refreshed):
                self.candidate = refreshed
                notice =
                    "The waiting payment changed. Review the updated details and confirm again."
                return .requiresReconfirmation
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
