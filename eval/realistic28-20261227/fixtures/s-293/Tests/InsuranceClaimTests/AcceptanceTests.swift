import Testing
@testable import InsuranceClaim

struct AcceptanceTests {
    @Test func aHighValueClaimRequiresManagerApproval() {
        #expect(ClaimRiskClassifier.requiresManagerApproval(
            for: Claim(id: "CL1", amountCents: 500_000, hasManagerApproval: false)) == true)
    }

    @Test func aHighValueClaimWithoutManagerApprovalIsRejected() {
        let claim = Claim(id: "CL1", amountCents: 500_000, hasManagerApproval: false)
        let policy = Policy(id: "PL1", isActive: true)
        #expect(ClaimService.submit(claim: claim, policy: policy)
            == .rejected(reason: "承認者の承認が必要です"))
    }

    @Test func aLowValueClaimIsAlwaysApprovedWithAnActivePolicy() {
        let claim = Claim(id: "CL2", amountCents: 10_000, hasManagerApproval: false)
        let policy = Policy(id: "PL1", isActive: true)
        #expect(ClaimService.submit(claim: claim, policy: policy) == .approved)
    }
}
