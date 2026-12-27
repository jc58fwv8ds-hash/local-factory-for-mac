import Testing
@testable import StreamingPlayback

struct HoldoutTests {
    @Test func playingMatureContentWithConsentIsAllowed() {
        let viewer = Viewer(id: "V1", hasParentalConsent: true)
        let content = Content(id: "C1", isMature: true)
        #expect(PlaybackService.play(viewer: viewer, content: content) == .allowed)
    }

    @Test func requiresParentalConsentIsFalseForNonMatureContent() {
        #expect(ContentRating.requiresParentalConsent(for: Content(id: "C2", isMature: false)) == false)
    }

    @Test func playbackValidatorRejectsMatureContentWithoutConsentDirectly() {
        let viewer = Viewer(id: "V1", hasParentalConsent: false)
        let content = Content(id: "C1", isMature: true)
        #expect(PlaybackValidator.validate(viewer: viewer, content: content)
            == .rejected(reason: "保護者の同意が必要です"))
    }

    @Test func playbackSummaryAllowedCountReflectsDenialsCorrectly() {
        let consentingViewer = Viewer(id: "V1", hasParentalConsent: true)
        let nonConsentingViewer = Viewer(id: "V2", hasParentalConsent: false)
        let mature = Content(id: "C1", isMature: true)
        let results = [
            PlaybackService.play(viewer: consentingViewer, content: mature),
            PlaybackService.play(viewer: nonConsentingViewer, content: mature),
        ]
        #expect(PlaybackSummary.allowedCount(results) == 1)
    }
}
