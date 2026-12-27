import Testing
@testable import LoanApproval

struct AcceptanceTests {
    @Test func aLowCreditScoreApplicantIsHighRisk() {
        #expect(RiskScorer.tier(for: Applicant(id: "A1", creditScore: 550)) == .high)
    }

    @Test func aHighRiskApplicantWithoutACosignerIsDeclined() {
        let applicant = Applicant(id: "A1", creditScore: 550)
        let lender = Lender(id: "L1", minScoreAllowed: 500)
        #expect(ApprovalService.apply(applicant: applicant, lender: lender, hasCosigner: false)
            == .declined(reason: "保証人が必要です"))
    }

    @Test func aStandardRiskApplicantMeetingTheScoreThresholdIsAccepted() {
        let applicant = Applicant(id: "A2", creditScore: 700)
        let lender = Lender(id: "L1", minScoreAllowed: 500)
        #expect(ApprovalService.apply(applicant: applicant, lender: lender, hasCosigner: false) == .accepted)
    }
}
