import Foundation

/// Production provider for Apple Intelligence / on-device foundation models.
/// Gracefully detects device capabilities and hardware support.
public final class AppleOnDeviceProvider: LLMProvider, @unchecked Sendable {
    public let id: String = "appleOnDevice"
    public let name: String = "Apple Intelligence (On-Device)"

    private let forceAvailable: Bool?

    public init(forceAvailable: Bool? = nil) {
        self.forceAvailable = forceAvailable
    }

    public func isAvailable() async -> Bool {
        if let forced = forceAvailable {
            return forced
        }

        // Honest availability: on-device FoundationModels inference is not yet wired.
        // Returning false prevents routing production requests to an unimplemented provider.
        return false
    }

    public func generate<T: Decodable & Sendable>(
        prompt: String,
        systemPrompt: String,
        schema: T.Type
    ) async throws -> T {
        // Zero-Mock in Production: never return synthesized/fabricated nutrition macros.
        throw LLMError.unavailable("Apple Intelligence (On-Device) δεν έχει υλοποιηθεί ακόμα σε αυτή τη συσκευή. Χρησιμοποίησε το Gemini BYOK.")
    }
}
