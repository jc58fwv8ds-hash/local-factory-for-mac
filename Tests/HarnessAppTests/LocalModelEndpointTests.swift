import Foundation
import HarnessCore
import Testing

/// OpenSky safety boundary (2026-12-15): model endpoints are loopback only, so no configuration — including the
/// HARNESS_OPENAI_COMPATIBLE_URL override — can send a prompt to a cloud service.
struct LocalModelEndpointTests {
    @Test func loopbackEndpointsAreAccepted() {
        for text in [
            "http://127.0.0.1:8088/v1/chat/completions",
            "http://127.0.0.1:11434/api/chat",
            "http://127.1.2.3:1234/v1/chat/completions",
            "http://localhost:1234/v1/chat/completions",
            "http://models.localhost:1234/v1/chat/completions",
            "http://localhost.:1234/v1/chat/completions",
            "http://[::1]:8080/v1/chat/completions",
            "https://127.0.0.1:8443/v1/chat/completions",
        ] {
            #expect(LocalModelEndpoint.isLoopback(URL(string: text)!), "\(text) is this Mac")
        }
    }

    @Test func cloudAndLookalikeEndpointsAreRefused() {
        for text in [
            "https://api.openai.com/v1/chat/completions",
            "https://api.anthropic.com/v1/messages",
            "http://192.168.1.4:1234/v1/chat/completions",   // LAN is not this Mac
            "http://10.0.0.2:1234/v1/chat/completions",
            "http://0.0.0.0:1234/v1/chat/completions",
            "http://[::]:1234/v1/chat/completions",
            "http://2130706433:1234/v1/chat/completions",    // 127.0.0.1 as one integer
            "http://0177.0.0.1:1234/v1/chat/completions",    // octal reading
            "http://0x7f000001:1234/v1/chat/completions",    // hex reading
            "http://127.0.0.1@api.openai.com/v1/chat/completions",  // userinfo trick
            "http://localhost.evil.example:1234/v1/chat/completions",
            "ftp://127.0.0.1:1234/v1/chat/completions",
            "http://127.0.0.256:1234/v1/chat/completions",
        ] {
            #expect(!LocalModelEndpoint.isLoopback(URL(string: text)!), "\(text) is refused")
        }
    }

    @Test func validatedThrowsBeforeAnyRequestIsBuilt() {
        #expect(throws: InferenceError.nonLocalEndpoint("https://api.openai.com/v1/chat/completions")) {
            try LocalModelEndpoint.validated(URL(string: "https://api.openai.com/v1/chat/completions")!)
        }
        #expect((try? LocalModelEndpoint.validated(URL(string: "http://127.0.0.1:8088/v1/chat/completions")!)) != nil)
    }
}
