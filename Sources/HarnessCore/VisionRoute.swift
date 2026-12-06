import Foundation

/// Where a request with pictures goes when its model may not see them (2026-12-06). Qwen4 on rem5 reads pictures with its
/// projector, so by default nothing changes; a catalog that names a `visionModel` sends every request with pictures for a
/// rem5 model there instead (the picture check, the person in a photo, screenshots, chat pictures), with everything else
/// of the request kept. A switch back, should Qwen4's judgement of pictures fall short.
public enum VisionRoute {
    public static func apply(_ request: InferenceRequest, visionModel: ModelSelection?) -> InferenceRequest {
        guard !request.images.isEmpty, request.runtime == .backburner,
              request.modelIdentifier.hasPrefix(LocalInferenceService.rem5Prefix),
              let visionModel, visionModel.identifier != request.modelIdentifier else { return request }
        return InferenceRequest(runtime: visionModel.runtime, modelIdentifier: visionModel.identifier, messages: request.messages,
                                maximumOutputTokens: request.maximumOutputTokens, structuredOutput: request.structuredOutput,
                                images: request.images, minimumContextTokens: request.minimumContextTokens,
                                temperature: request.temperature)
    }
}
