import Foundation

/// Thin platform adapter for translating English focus units into Traditional Chinese.
/// In Phase 1 on macOS 15+, the app layer wires Apple's offline `TranslationSession`.
public protocol SentenceTranslating: Sendable {
    func translateToTraditionalChinese(_ text: String) async throws -> String
}

/// Thin platform adapter for offline text-to-speech (words and full sentences).
public protocol SpeechSpeaking: Sendable {
    func speak(_ text: String)
    func stop()
    var isSpeaking: Bool { get }
}
