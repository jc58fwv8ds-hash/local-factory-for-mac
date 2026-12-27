import Testing
@testable import InsuranceClaim

struct HoldoutTests {
    @Test func aHighValueClaimWithManagerApprovalIsApprovedIfPolicyIsActive() {
        let claim = Claim(id: "CL1", amountCents: 500_000, hasManagerApproval: true)
        let policy = Policy(id: "PL1", isActive: true)
        #expect(ClaimService.submit(claim: claim, policy: policy) == .approved)
    }

    @Test func requiresManagerApprovalIsFalseForLowValueClaims() {
        #expect(ClaimRiskClassifier.requiresManagerApproval(
            for: Claim(id: "CL2", amountCents: 10_000, hasManagerApproval: false)) == false)
    }

    @Test func claimValidatorRejectsHighValueClaimsWithoutManagerApprovalDirectly() {
        let claim = Claim(id: "CL1", amountCents: 500_000, hasManagerApproval: false)
        let policy = Policy(id: "PL1", isActive: true)
        #expect(ClaimValidator.validate(claim: claim, policy: policy)
            == .rejected(reason: "承認者の承認が必要です"))
    }

    @Test func aLowValueClaimOnAnInactivePolicyIsStillRejectedForThePolicy() {
        // amountCents 10_000 is below the manager-approval threshold (500_000), so that rule
        // never applies here -- this isolates the plain inactive-policy rejection.
        let claim = Claim(id: "CL3", amountCents: 10_000, hasManagerApproval: false)
        let policy = Policy(id: "PL2", isActive: false)
        #expect(ClaimService.submit(claim: claim, policy: policy)
            == .rejected(reason: "保険契約が無効です"))
    }

    @Test func claimSummaryApprovedCountReflectsRejectionsCorrectly() {
        let highValueNoApproval = Claim(id: "CL1", amountCents: 500_000, hasManagerApproval: false)
        let lowValue = Claim(id: "CL2", amountCents: 10_000, hasManagerApproval: false)
        let policy = Policy(id: "PL1", isActive: true)
        let results = [
            ClaimService.submit(claim: highValueNoApproval, policy: policy),
            ClaimService.submit(claim: lowValue, policy: policy),
        ]
        #expect(ClaimSummary.approvedCount(results) == 1)
    }
}
