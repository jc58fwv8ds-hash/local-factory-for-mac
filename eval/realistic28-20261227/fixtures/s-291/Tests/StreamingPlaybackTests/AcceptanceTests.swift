import Testing
@testable import StreamingPlayback

struct AcceptanceTests {
    @Test func matureContentRequiresParentalConsent() {
        #expect(ContentRating.requiresParentalConsent(for: Content(id: "C1", isMature: true)) == true)
    }

    @Test func playingMatureContentWithoutConsentIsDenied() {
        let viewer = Viewer(id: "V1", hasParentalConsent: false)
        let content = Content(id: "C1", isMature: true)
        #expect(PlaybackService.play(viewer: viewer, content: content)
            == .denied(reason: "保護者の同意が必要です"))
    }

    @Test func playingNonMatureContentIsAlwaysAllowed() {
        let viewer = Viewer(id: "V1", hasParentalConsent: false)
        let content = Content(id: "C2", isMature: false)
        #expect(PlaybackService.play(viewer: viewer, content: content) == .allowed)
    }
}
