#if canImport(FoundationModels)
import FoundationModels

@available(macOS 26.0, *)
extension GenerationOptions {
    static func greedy(maximumResponseTokens: Int? = nil) -> Self {
        #if compiler(>=6.4)
        Self(samplingMode: .greedy, maximumResponseTokens: maximumResponseTokens)
        #else
        Self(sampling: .greedy, maximumResponseTokens: maximumResponseTokens)
        #endif
    }
}
#endif

/// SDK errors and local token checks use one vocabulary. Keep unrelated errors
/// (especially cancellation) intact. Raw values are safe to log without the prompt.
enum ModelFailure: String, Error {
    case contextOverflow = "context window"
    case guardrail, refusal, language, unavailable, busy, decoding, guide, other
    case rateLimited = "rate limited"

    static func classify(_ error: Error) -> Self? {
        if let failure = error as? Self { return failure }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            #if compiler(>=6.4)
            guard #unavailable(macOS 27.0) else {
                if let failure = error as? LanguageModelError {
                    return switch failure {
                    case .contextSizeExceeded: .contextOverflow
                    case .guardrailViolation: .guardrail
                    case .refusal: .refusal
                    case .unsupportedLanguageOrLocale: .language
                    case .rateLimited: .rateLimited
                    case .unsupportedGenerationGuide: .guide
                    default: .other
                    }
                }
                switch error {
                case SystemLanguageModel.Error.assetsUnavailable: return .unavailable
                case LanguageModelSession.Error.concurrentRequests: return .busy
                case is GeneratedContent.ParsingError: return .decoding
                default: return nil
                }
            }
            #endif
            guard let failure = error as? LanguageModelSession.GenerationError else { return nil }
            return switch failure {
            case .exceededContextWindowSize: .contextOverflow
            case .guardrailViolation: .guardrail
            case .refusal: .refusal
            case .unsupportedLanguageOrLocale: .language
            case .assetsUnavailable: .unavailable
            case .rateLimited: .rateLimited
            case .concurrentRequests: .busy
            case .decodingFailure: .decoding
            case .unsupportedGuide: .guide
            @unknown default: .other
            }
        }
        #endif
        return nil
    }
}
