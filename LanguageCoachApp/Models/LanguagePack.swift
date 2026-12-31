import Foundation

/// JSON-driven language configuration.
/// Adding a new language only requires dropping in `<id>.pack.json` and `<id>.deck.json`.
public struct LanguagePack: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let azureLocale: String?
    public let supportsProsody: Bool
    public let scriptType: String
    public let usesPencilCanvas: Bool
    public let coachSystemPrompt: String
    public let targetPhonemes: [String]
    /// Which on-device melody check fits this language; nil turns the feature off.
    public let prosodyMode: ProsodyMode?

    public init(
        id: String,
        displayName: String,
        azureLocale: String? = nil,
        supportsProsody: Bool,
        scriptType: String,
        usesPencilCanvas: Bool,
        coachSystemPrompt: String,
        targetPhonemes: [String],
        prosodyMode: ProsodyMode? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.azureLocale = azureLocale
        self.supportsProsody = supportsProsody
        self.scriptType = scriptType
        self.usesPencilCanvas = usesPencilCanvas
        self.coachSystemPrompt = coachSystemPrompt
        self.targetPhonemes = targetPhonemes
        self.prosodyMode = prosodyMode
    }

    /// True when Tier 2 Azure pronunciation assessment can be attempted for this language.
    public var supportsAzureAssessment: Bool {
        guard let locale = azureLocale else { return false }
        return !locale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
