import Foundation
@testable import HarnessCore
import Testing

/// The model writes the fields of its answer in the order the request's schema has them (2026-12-24: that order was another
/// one after every launch).
struct SchemaFieldOrderTests {
    private func body(_ runtime: RuntimeKind, _ output: InferenceStructuredOutput?, content: String = "hi") throws -> Data {
        try InferencePayloadEncoder.body(for: InferenceRequest(runtime: runtime, modelIdentifier: "m", messages: [.init(role: .user, content: content)],
                                                               maximumOutputTokens: 512, structuredOutput: output), schemaInPrompt: false)
    }

    @Test(arguments: [RuntimeKind.backburner, .lmStudio, .ollama]) func fieldsStandAsDeclared(_ runtime: RuntimeKind) throws {
        let plan = String(decoding: try body(runtime, .artifactPlan), as: UTF8.self)
        #expect(plan.contains(#""properties":{"path":{"type":"string"},"instruction":{"type":"string"}},"required":["path","instruction"]"#))
        let review = String(decoding: try body(runtime, .repairReview), as: UTF8.self)
        let places = try ["sourceDigest", "correctness", "maintainability", "explanation"].map { try #require(review.range(of: "\"\($0)\":{")).lowerBound }
        #expect(places == places.sorted())
        // The way through the code is written before the verdict on it.
        let check = String(decoding: try body(runtime, .requestCheck), as: UTF8.self)
        #expect(check.contains(#""properties":{"asked":{"type":"string"},"path":{"type":"string"},"works":{"type":"boolean"}}"#))
    }

    /// Nothing but the order differs from what `JSONEncoder` writes.
    @Test(arguments: InferenceStructuredOutput.allCases) func theSchemaIsWhole(_ output: InferenceStructuredOutput) throws {
        let whole = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(InferenceJSONSchema(output))) as? NSDictionary)
        let openAI = try #require(JSONSerialization.jsonObject(with: body(.backburner, output)) as? NSDictionary)
        #expect(openAI.value(forKeyPath: "response_format.json_schema.schema") as? NSDictionary == whole)
        #expect(openAI.value(forKeyPath: "response_format.json_schema.name") as? String == "harness_response")
        #expect(openAI.value(forKeyPath: "response_format.json_schema.strict") as? Bool == true)
        let ollama = try #require(JSONSerialization.jsonObject(with: body(.ollama, output)) as? NSDictionary)
        #expect(ollama["format"] as? NSDictionary == whole)
    }

    @Test func aRequestWithoutASchemaHasNone() throws {
        let openAI = try #require(JSONSerialization.jsonObject(with: body(.backburner, nil)) as? [String: Any])
        #expect(openAI["response_format"] == nil)
        let ollama = try #require(JSONSerialization.jsonObject(with: body(.ollama, nil)) as? [String: Any])
        #expect(ollama["format"] == nil)
    }
}
