import Foundation
import AVFoundation
import Speech
import SkydiveCore

/// Voice input (Speech framework) and output (AVSpeechSynthesizer). Everything stays on device
/// when the recognizer supports it.
@MainActor
final class SpeechService: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var transcript = ""
    @Published private(set) var lastError: String?
    @Published private(set) var speechAuthorized = false
    @Published private(set) var microphoneAuthorized = false

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinal: ((String) -> Void)?

    private var recognizer: SFSpeechRecognizer? {
        // The app language wins so a Russian user is not forced into English recognition.
        let preferred = Locale(identifier: L10n.language.localeIdentifier)
        return SFSpeechRecognizer(locale: preferred)
            ?? SFSpeechRecognizer(locale: Locale.current)
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    var isAvailable: Bool { recognizer?.isAvailable ?? false }

    func refreshAuthorizationStatus() async {
        let speech = await Self.requestSpeechAuthorization()
        let microphone = await Self.requestMicrophonePermission()
        speechAuthorized = speech
        microphoneAuthorized = microphone
    }

    static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    func start(onPartial: @escaping (String) -> Void, onFinal: @escaping (String) -> Void) {
        guard !isListening else { return }
        lastError = nil
        transcript = ""
        self.onFinal = onFinal

        Task {
            if !speechAuthorized || !microphoneAuthorized {
                await refreshAuthorizationStatus()
            }
            guard speechAuthorized, microphoneAuthorized else {
                lastError = L10n.t("Нет разрешения на микрофон или распознавание речи.", "Microphone or speech recognition permission is missing.")
                return
            }
            begin(onPartial: onPartial)
        }
    }

    private func begin(onPartial: @escaping (String) -> Void) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer?.supportsOnDeviceRecognition == true {
                request.requiresOnDeviceRecognition = true
            }

            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()

            audioEngine = engine
            recognitionRequest = request
            isListening = true

            recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        self.transcript = text
                        onPartial(text)
                        if result.isFinal {
                            self.stop(finalText: text)
                        }
                    }
                    if error != nil {
                        self.stop(finalText: self.transcript)
                    }
                }
            }
        } catch {
            lastError = L10n.t("Не удалось начать запись: \(error.localizedDescription)", "Could not start recording: \(error.localizedDescription)")
            isListening = false
            teardown()
        }
    }

    func stop(finalText: String? = nil) {
        let text = finalText ?? transcript
        teardown()
        isListening = false
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onFinal?(text)
        }
        onFinal = nil
    }

    private func teardown() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speak(_ text: String, rate: Double = 0.48) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: String(trimmed.prefix(1200)))
        utterance.rate = Float(min(max(rate, 0.3), 0.6))
        let language = L10n.language.localeIdentifier
        utterance.voice = AVSpeechSynthesisVoice(language: language)
            ?? AVSpeechSynthesisVoice(language: String(language.prefix(2)))
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier)
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
