import AVFoundation
import Foundation
import Observation
import ReadingCore

/// 平台語音能力接縫：Apple Silicon（arm64）支援本機離線 TTS 朗讀，Intel（x86_64）自動降級僅提供系統朗讀。
public struct SpeechPlatformCapabilities: Equatable, Sendable {
    public let supportsLocalNeuralTTS: Bool

    public init(supportsLocalNeuralTTS: Bool) {
        self.supportsLocalNeuralTTS = supportsLocalNeuralTTS
    }

    public static var current: SpeechPlatformCapabilities {
        #if arch(arm64)
        SpeechPlatformCapabilities(supportsLocalNeuralTTS: true)
        #else
        SpeechPlatformCapabilities(supportsLocalNeuralTTS: false)
        #endif
    }
}

/// 系統朗讀英文聲線口音群組（對應 ADR-0009）。
public enum SystemVoiceAccentGroup: String, CaseIterable, Hashable, Sendable, Identifiable {
    case american
    case british
    case otherEnglish

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .american: return "美式英文"
        case .british: return "英式英文"
        case .otherEnglish: return "其他英語"
        }
    }

    public static func from(languageCode: String) -> SystemVoiceAccentGroup {
        let normalized = languageCode.replacingOccurrences(of: "_", with: "-").lowercased()
        if normalized == "en-us" || normalized.hasPrefix("en-us-") {
            return .american
        }
        if normalized == "en-gb" || normalized.hasPrefix("en-gb-") {
            return .british
        }
        return .otherEnglish
    }
}

/// macOS 系統朗讀可用英文聲線描述。
public struct SystemVoiceDescriptor: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let language: String
    public let qualityRank: Int
    public let isNovelty: Bool

    public init(
        id: String,
        name: String,
        language: String,
        qualityRank: Int = 1,
        isNovelty: Bool = false
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.qualityRank = qualityRank
        self.isNovelty = isNovelty
    }

    public var accentGroup: SystemVoiceAccentGroup {
        SystemVoiceAccentGroup.from(languageCode: language)
    }

    public var qualityLabel: String {
        switch qualityRank {
        case 3...: return "進階"
        case 2: return "增強"
        default: return "標準"
        }
    }

    public var localeBadge: String {
        let parts = language.replacingOccurrences(of: "_", with: "-").split(separator: "-")
        if parts.count >= 2 {
            return "\(parts[0].lowercased())-\(parts[1].uppercased())"
        }
        return language
    }
}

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

/// Phase 7-6 (#209): 導覽步驟 ④ 系統朗讀聲線列舉與指定聲線試聽接縫。
/// 與既有 `SpeechSynthesizing` 分離，確保既有測試假物件零破壞相容。
@MainActor
public protocol OnboardingSystemVoiceProviding: AnyObject {
    func availableOnboardingSystemVoices() -> [SystemVoiceDescriptor]
    var selectedSystemVoiceId: String? { get set }
    func speakWithSystemVoice(_ text: String, voiceIdentifier: String?)
}

/// 系統朗讀底層後端接縫，方便單元測試完全隔離真實音訊輸出。
@MainActor
public protocol SystemSpeechBackend: AnyObject {
    func availableEnglishVoices() -> [SystemVoiceDescriptor]
    func speak(
        text: String,
        voiceIdentifier: String?,
        rate: Float,
        onFinish: @escaping @Sendable () -> Void
    )
    func stopImmediately()
}

/// 透過 `AVSpeechSynthesizer` 實作的真實系統朗讀後端。
@MainActor
public final class AVSpeechSystemBackend: SystemSpeechBackend {
    private var synthesizer: AVSpeechSynthesizer?
    private let delegateProxy = SpeechDelegateProxy()
    private var activeUtteranceID: ObjectIdentifier? = nil
    private var activeOnFinish: (@Sendable () -> Void)? = nil

    public init() {
        delegateProxy.onFinished = { [weak self] utteranceID in
            Task { @MainActor [weak self] in
                guard let self, self.activeUtteranceID == utteranceID else { return }
                let callback = self.activeOnFinish
                self.activeUtteranceID = nil
                self.activeOnFinish = nil
                callback?()
            }
        }
    }

    private static var cachedEnglishVoices: [SystemVoiceDescriptor]? = nil

    public func availableEnglishVoices() -> [SystemVoiceDescriptor] {
        if let cached = Self.cachedEnglishVoices {
            return cached
        }
        let voices = AVSpeechSynthesisVoice.speechVoices().compactMap { voice -> SystemVoiceDescriptor? in
            let lang = voice.language.replacingOccurrences(of: "_", with: "-")
            let lowerLang = lang.lowercased()
            guard lowerLang == "en" || lowerLang.hasPrefix("en-") else { return nil }
            let trimmedName = voice.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedId = voice.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, !trimmedId.isEmpty else { return nil }
            let rank: Int
            switch voice.quality {
            case .premium: rank = 3
            case .enhanced: rank = 2
            default: rank = 1
            }
            return SystemVoiceDescriptor(
                id: trimmedId,
                name: trimmedName,
                language: lang,
                qualityRank: rank,
                isNovelty: voice.voiceTraits.contains(.isNoveltyVoice)
            )
        }
        let sorted = voices.sorted { lhs, rhs in
            if lhs.qualityRank != rhs.qualityRank {
                return lhs.qualityRank > rhs.qualityRank
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        Self.cachedEnglishVoices = sorted
        return sorted
    }

    private func ensureSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        let created = AVSpeechSynthesizer()
        created.delegate = delegateProxy
        self.synthesizer = created
        return created
    }

    public func speak(
        text: String,
        voiceIdentifier: String?,
        rate: Float,
        onFinish: @escaping @Sendable () -> Void
    ) {
        let utterance = AVSpeechUtterance(string: text)
        if let id = voiceIdentifier, let voice = AVSpeechSynthesisVoice(identifier: id) {
            utterance.voice = voice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
                ?? AVSpeechSynthesisVoice(language: "en-GB")
                ?? AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language.lowercased().hasPrefix("en") })
        }
        utterance.rate = rate

        let synth = ensureSynthesizer()
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
        activeUtteranceID = ObjectIdentifier(utterance)
        activeOnFinish = onFinish
        synth.speak(utterance)
    }

    public func stopImmediately() {
        activeUtteranceID = nil
        activeOnFinish = nil
        if let synth = synthesizer, synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
    }
}

@MainActor @Observable
public final class SystemSpeechService: SpeechSynthesizing, OnboardingSystemVoiceProviding {
    public private(set) var isSpeaking: Bool = false
    public private(set) var currentText: String? = nil
    public var speechRate: SpeechRate = .standard
    public var selectedVoiceIdentifier: String? = nil
    public var onSpeakingStateChanged: (@MainActor (Bool) -> Void)? = nil

    private let backend: any SystemSpeechBackend
    private var playbackSessionId: UInt64 = 0

    public static func utteranceRate(for speed: SpeechRate) -> Float {
        let raw = AVSpeechUtteranceDefaultSpeechRate * speed.rateMultiplier
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, raw))
    }

    public init(backend: any SystemSpeechBackend = AVSpeechSystemBackend()) {
        self.backend = backend
    }

    public func availableVoices() -> [SystemVoiceDescriptor] {
        backend.availableEnglishVoices()
    }

    public func availableOnboardingSystemVoices() -> [SystemVoiceDescriptor] {
        availableVoices()
    }

    public var selectedSystemVoiceId: String? {
        get { selectedVoiceIdentifier }
        set { selectedVoiceIdentifier = newValue }
    }

    public func speakWithSystemVoice(_ text: String, voiceIdentifier: String?) {
        selectedVoiceIdentifier = voiceIdentifier
        speak(text, voiceOverride: voiceIdentifier)
    }

    /// macOS 搞笑／特效聲線基底名稱清單（保底自動挑選時一律排除，避免選到沙啞或機器音效聲線）。
    public static let noveltyVoiceBaseNames: Set<String> = [
        "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
        "deranged", "fred", "good news", "hysterical", "jester", "organ",
        "pipe organ", "superstar", "trinoids", "whisper", "wobble", "zarvox"
    ]

    /// 保底自動挑選時的自然人聲優先序（同品質等級下優先 Samantha、Alex、Ava 等正常自然聲線）。
    public static let preferredNaturalVoiceBaseNames: [String] = [
        "samantha", "alex", "ava", "zoe", "allison", "tom", "nicky", "aaron",
        "daniel", "serena", "kate", "karen", "moira", "tessa"
    ]

    public static func normalizedVoiceBaseName(_ rawName: String) -> String {
        var name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parenRange = name.range(of: " (") {
            name = String(name[..<parenRange.lowerBound])
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func isNoveltyVoice(_ voice: SystemVoiceDescriptor) -> Bool {
        voice.isNovelty || noveltyVoiceBaseNames.contains(normalizedVoiceBaseName(voice.name))
    }

    /// 依使用者偏好或試聽覆寫解析實際可用的系統聲線 ID；若聲線未指定或已移除，排除特效聲線並優先退回自然美式／英文人聲。
    public func resolvedVoiceIdentifier(preferred: String?) -> String? {
        let installed = backend.availableEnglishVoices()
        guard !installed.isEmpty else { return nil }
        if let preferred, !preferred.isEmpty, installed.contains(where: { $0.id == preferred }) {
            return preferred
        }
        let naturalPool = installed.filter { !Self.isNoveltyVoice($0) }
        let candidates = naturalPool.isEmpty ? installed : naturalPool
        if let bestAmerican = candidates
            .filter({ $0.accentGroup == .american })
            .sorted(by: Self.preferredFallbackOrder)
            .first
        {
            return bestAmerican.id
        }
        return candidates.sorted(by: Self.preferredFallbackOrder).first?.id
    }

    private static func preferredFallbackOrder(_ lhs: SystemVoiceDescriptor, _ rhs: SystemVoiceDescriptor) -> Bool {
        if lhs.qualityRank != rhs.qualityRank {
            return lhs.qualityRank > rhs.qualityRank
        }
        let lhsRank = preferredNaturalVoiceBaseNames.firstIndex(of: normalizedVoiceBaseName(lhs.name)) ?? Int.max
        let rhsRank = preferredNaturalVoiceBaseNames.firstIndex(of: normalizedVoiceBaseName(rhs.name)) ?? Int.max
        if lhsRank != rhsRank {
            return lhsRank < rhsRank
        }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    public func speak(_ text: String) {
        speak(text, voiceOverride: nil)
    }

    public func speak(_ text: String, voiceOverride: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        playbackSessionId &+= 1
        let session = playbackSessionId

        backend.stopImmediately()
        currentText = trimmed
        isSpeaking = true
        onSpeakingStateChanged?(true)

        let voiceId = resolvedVoiceIdentifier(preferred: voiceOverride ?? selectedVoiceIdentifier)
        let rate = Self.utteranceRate(for: speechRate)
        backend.speak(text: trimmed, voiceIdentifier: voiceId, rate: rate) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playbackSessionId == session else { return }
                self.isSpeaking = false
                self.currentText = nil
                self.onSpeakingStateChanged?(false)
            }
        }
    }

    public func toggleSpeak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isSpeaking && currentText == trimmed { stop() } else { speak(trimmed) }
    }

    public func stop() {
        guard isSpeaking || currentText != nil else { return }
        playbackSessionId &+= 1
        backend.stopImmediately()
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
