import AVFoundation
import Foundation
import Observation
import ReadingCore

@MainActor
public protocol SpeechSynthesizing: AnyObject {
    var isSpeaking: Bool { get }
    var currentText: String? { get }
    var speechRate: SpeechRate { get set }
    var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? { get set }
    func speak(_ text: String)
    func toggleSpeak(_ text: String)
    func stop()
}

@MainActor @Observable
public final class SystemSpeechService: SpeechSynthesizing {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String? = nil
    public var speechRate: SpeechRate = .standard
    public var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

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
                self.onSpeakingStateChanged?(false)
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
        onSpeakingStateChanged?(true)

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
        onSpeakingStateChanged?(false)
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
