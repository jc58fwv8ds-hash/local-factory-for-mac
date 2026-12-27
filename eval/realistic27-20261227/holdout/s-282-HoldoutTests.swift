import Testing
@testable import LoanApproval

struct HoldoutTests {
    @Test func aHighRiskApplicantWithACosignerIsAcceptedIfScoreMeetsThreshold() {
        let applicant = Applicant(id: "A1", creditScore: 550)
        let lender = Lender(id: "L1", minScoreAllowed: 500)
        #expect(ApprovalService.apply(applicant: applicant, lender: lender, hasCosigner: true) == .accepted)
    }

    @Test func requiresCosignerIsTrueOnlyForHighRiskApplicants() {
        #expect(RiskScorer.requiresCosigner(for: Applicant(id: "A1", creditScore: 550)) == true)
        #expect(RiskScorer.requiresCosigner(for: Applicant(id: "A2", creditScore: 700)) == false)
    }

    @Test func approvalValidatorRejectsHighRiskApplicantsWithoutACosignerDirectly() {
        let applicant = Applicant(id: "A1", creditScore: 550)
        let lender = Lender(id: "L1", minScoreAllowed: 500)
        #expect(ApprovalValidator.validate(applicant: applicant, lender: lender, hasCosigner: false)
            == .rejected(reason: "保証人が必要です"))
    }

    @Test func aStandardRiskApplicantBelowTheScoreThresholdIsStillDeclinedForScore() {
        // creditScore 650 is standard risk (>= 600), so the cosigner rule never applies here --
        // this isolates the plain score-threshold rejection from the cosigner rejection.
        let applicant = Applicant(id: "A2", creditScore: 650)
        let lender = Lender(id: "L1", minScoreAllowed: 700)
        #expect(ApprovalService.apply(applicant: applicant, lender: lender, hasCosigner: false)
            == .declined(reason: "スコア不足です"))
    }

    @Test func approvalSummaryAcceptedCountReflectsDeclinesCorrectly() {
        let highRisk = Applicant(id: "A1", creditScore: 550)
        let standard = Applicant(id: "A2", creditScore: 700)
        let lender = Lender(id: "L1", minScoreAllowed: 500)
        let results = [
            ApprovalService.apply(applicant: highRisk, lender: lender, hasCosigner: false),
            ApprovalService.apply(applicant: standard, lender: lender, hasCosigner: false),
        ]
        #expect(ApprovalSummary.acceptedCount(results) == 1)
    }
}
