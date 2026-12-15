#if canImport(FoundationModels)
import FoundationModels

/// The real SDK error for the current OS, without running a language model.
@available(macOS 26.0, *)
func modelOverflow(_ message: String) -> Error {
    #if compiler(>=6.4)
    guard #unavailable(macOS 27.0) else {
        return LanguageModelError.contextSizeExceeded(.init(contextSize: 100, tokenCount: 101, debugDescription: message))
    }
    #endif
    return LanguageModelSession.GenerationError.exceededContextWindowSize(.init(debugDescription: message))
}

@available(macOS 26.0, *)
func nonOverflowModelErrors() -> [Error] {
    #if compiler(>=6.4)
    guard #unavailable(macOS 27.0) else {
        return [
            LanguageModelError.guardrailViolation(.init(debugDescription: "guardrail")),
            GeneratedContent.ParsingError(rawContent: "", debugDescription: "schema"),
            LanguageModelError.unsupportedLanguageOrLocale(.init(languageCode: "en", debugDescription: "language")),
            SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "unavailable")),
            LanguageModelSession.Error.concurrentRequests,
            LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "limit")),
            LanguageModelError.unsupportedGenerationGuide(.init(schemaName: nil, debugDescription: "guide")),
            LanguageModelError.refusal(.init(explanation: "no", debugDescription: "refusal")),
        ]
    }
    #endif
    typealias GenerationError = LanguageModelSession.GenerationError
    return [
        GenerationError.guardrailViolation(.init(debugDescription: "guardrail")),
        GenerationError.decodingFailure(.init(debugDescription: "schema")),
        GenerationError.unsupportedLanguageOrLocale(.init(debugDescription: "language")),
        GenerationError.assetsUnavailable(.init(debugDescription: "unavailable")),
        GenerationError.concurrentRequests(.init(debugDescription: "busy")),
        GenerationError.rateLimited(.init(debugDescription: "limit")),
        GenerationError.unsupportedGuide(.init(debugDescription: "guide")),
        GenerationError.refusal(.init(transcriptEntries: []), .init(debugDescription: "refusal")),
    ]
}
#endif
