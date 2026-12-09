import AVFoundation
import Foundation
import Observation
import ReadingCore

@MainActor @Observable
public final class SystemSpeechService {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String? = nil
    public var speechRate: SpeechRate = .standard

    private var synthesizer: AVSpeechSynthesizer?
    private let delegateProxy: SpeechDelegateProxy
    private var activeUtteranceID: ObjectIdentifier? = nil

    public static func utteranceRate(for speed: SpeechRate) -> Float {
        let raw = AVSpeechUtteranceDefaultSpeechRate * speed.rateMultiplier
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, raw))
    }

    public init() {
        let proxy = SpeechDelegateProxy()
        self.delegateProxy = proxy
        proxy.onFinished = { [weak self] utteranceID in
            Task { @MainActor in
                guard let self, self.activeUtteranceID == utteranceID else { return }
                self.activeUtteranceID = nil
                self.isSpeaking = false
                self.currentText = nil
            }
        }
    }

    private func ensureSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        let created = AVSpeechSynthesizer()
        created.delegate = delegateProxy
        self.synthesizer = created
        return created
    }

    public func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = Self.utteranceRate(for: speechRate)

        activeUtteranceID = ObjectIdentifier(utterance)
        currentText = trimmed
        isSpeaking = true

        let synth = ensureSynthesizer()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        synth.speak(utterance)
    }

    public func toggleSpeak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking && currentText == trimmed { stop() } else { speak(trimmed) }
    }

    public func stop() {
        guard isSpeaking || currentText != nil || activeUtteranceID != nil || (synthesizer?.isSpeaking == true) else {
            return
        }
        activeUtteranceID = nil
        if let synth = synthesizer, synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        currentText = nil
    }
}

private final class SpeechDelegateProxy: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onFinished: (@Sendable (ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinished?(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinished?(ObjectIdentifier(utterance))
    }
}
