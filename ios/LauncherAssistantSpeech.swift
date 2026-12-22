@preconcurrency import AVFoundation
@preconcurrency import Speech
import SwiftUI
import UIKit

@MainActor
final class LauncherAssistantSpeech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private static weak var currentSpeaker: LauncherAssistantSpeech?
    @Published private(set) var speaking = false
    struct Transcript: Identifiable {
        let id = UUID()
        let text: String
        let final: Bool
    }

    @Published private var capture = AssistantCapture()
    @Published private(set) var status: String?
    @Published private(set) var partial = ""
    @Published private(set) var result: Transcript?
    var phase: AssistantCapture.Phase { capture.phase }
    var busy: Bool { phase != .idle }

    private var engine: AVAudioEngine?
    private var activeRecognizer: SFSpeechRecognizer?
    private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var silence: Task<Void, Never>?
    private var tapped = false
    private var activeAudio = false
    private var oldAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var speaker: AVSpeechSynthesizer?
    private var spokeQuestion: (() -> Void)?
    private var shortCapture = false
    private var active: Bool { UIApplication.shared.applicationState == .active }
    private var declared: Bool {
        ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"].allSatisfy {
            !(Bundle.main.object(forInfoDictionaryKey:$0) as? String ?? "").isEmpty
        }
    }

    /// The follow-up never asks for new permissions or starts a permission
    /// flow that could continue after leaving the launcher.
    @discardableResult
    func beginFollowUp() -> Bool {
        guard active, declared, !busy, !speaking,
              AVAudioApplication.shared.recordPermission == .granted,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { return false }
        cancel()
        shortCapture=true
        apply(capture.beginGranted(active:active))
        return busy
    }

    func begin() {
        Self.currentSpeaker?.stopSpeaking()
        cancel()
        guard declared else {
            status = "В этой сборке нет разрешений для голоса. Напиши сообщение."
            return
        }
        let effect = capture.begin(active: active)
        apply(effect)
    }

    func becameActive() {
        let effect = capture.advance(active: active)
        apply(effect)
    }

    private func apply(_ effect: AssistantCapture.Effect?) {
        let id = capture.id
        switch effect {
        case .askMicrophone:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor in self?.permission(id, .microphone, granted) }
            }
        case .askRecognition:
            SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
                let granted = authorization == .authorized
                Task { @MainActor in self?.permission(id, .recognition, granted) }
            }
        case .deniedMicrophone:
            fail("Нет доступа к микрофону. Разреши его в настройках iPhone или напиши сообщение.")
        case .deniedRecognition:
            fail("Распознавание речи запрещено. Проверь доступ в настройках iPhone или напиши сообщение.")
        case .start: start(id: id)
        case nil: break
        }
    }

    private func permission(_ id: UUID, _ phase: AssistantCapture.Phase, _ granted: Bool) {
        let effect = capture.permission(id: id, for: phase, granted: granted, active: active)
        apply(effect)
    }

    private func start(id: UUID) {
        guard active, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            fail("Локальное распознавание русского сейчас недоступно. Напиши сообщение.")
            return
        }
        let session = AVAudioSession.sharedInstance()
        oldAudio = (session.category, session.mode, session.categoryOptions)
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
            activeAudio = true
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard session.isInputAvailable, format.sampleRate > 0, format.channelCount > 0 else {
                fail("Не удалось открыть микрофон. Проверь подключение гарнитуры.")
                return
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            activeRequest = request
            recognizer.queue = .main
            activeRecognizer = recognizer
            Self.install(input, format: format, request: request)
            tapped = true
            engine.prepare()
            try engine.start()
            recognition = recognizer.recognitionTask(with: request) { [weak self] response, error in
                let text = response?.bestTranscription.formattedString
                let final = response?.isFinal == true
                let failed = error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.capture.id == id else { return }
                    if let text, !text.isEmpty, text != self.partial {
                        self.partial = text
                        if self.phase == .listening { self.finishAfterPause(id) }
                    }
                    if final || failed { self.complete(final: final && !failed) }
                }
            }
            let limit = shortCapture ? 8 : 20
            timeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(limit)) } catch { return }
                guard let self, self.capture.id == id else { return }
                self.finishCapture()
            }
        } catch {
            fail("Не удалось запустить микрофон. Можно написать сообщение.")
        }
    }

    private func finishAfterPause(_ id: UUID) {
        silence?.cancel()
        silence = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(1800)) } catch { return }
            guard let self, self.capture.id == id else { return }
            self.finishCapture()
        }
    }

    private nonisolated static func install(_ input: AVAudioInputNode, format: AVAudioFormat,
                                            request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    private func stopInput() {
        if let engine, engine.isRunning { engine.stop() }
        if tapped {
            engine?.inputNode.removeTap(onBus: 0)
            tapped = false
        }
    }

    func finishCapture() {
        guard phase == .listening else { return }
        capture.finish()
        stopInput()
        activeRequest?.endAudio()
        silence?.cancel()
        timeout?.cancel()
        let id = capture.id
        timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.capture.id == id else { return }
            self.complete(final: false)
        }
    }

    private func complete(final: Bool) {
        let text = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        cancel()
        guard active, !text.isEmpty else {
            status = "Речь не распознана. Попробуй ещё раз или напиши сообщение."
            return
        }
        // Never execute or upload an unfinished transcription.
        result = Transcript(text: text, final: final)
    }

    @discardableResult
    func speak(_ text: String, onFinish:(() -> Void)? = nil) -> Bool {
        guard active, !busy, let voice = AVSpeechSynthesisVoice(language: "ru-RU") else {
            status = "Озвучка на русском недоступна."
            return false
        }
        stopSpeaking()
        Self.currentSpeaker?.stopSpeaking()
        Self.currentSpeaker = self
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        speaking = true
        synth.usesApplicationAudioSession = false
        speaker = synth
        spokeQuestion = onFinish
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synth.speak(utterance)
        return true
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.speaker === synthesizer else { return }
            let completion=self.spokeQuestion
            self.spokeQuestion=nil
            self.speaking=false
            completion?()
        }
    }

    func stopSpeaking() {
        if Self.currentSpeaker === self { Self.currentSpeaker = nil }
        speaking = false
        spokeQuestion = nil
        speaker?.stopSpeaking(at: .immediate)
        speaker = nil
    }

    func interrupt() {
        stopSpeaking()
        if busy { fail("Голосовой ввод прерван. Нажми микрофон, чтобы начать заново.") }
    }

    func cancel() {
        capture.cancel()
        shortCapture=false
        stopSpeaking()
        partial = ""
        status = nil
        result = nil
        silence?.cancel()
        silence = nil
        timeout?.cancel()
        timeout = nil
        stopInput()
        recognition?.cancel()
        recognition = nil
        activeRecognizer = nil
        activeRequest = nil
        engine = nil
        if let (category, mode, options) = oldAudio {
            let session = AVAudioSession.sharedInstance()
            if activeAudio { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
            try? session.setCategory(category, mode: mode, options: options)
        }
        activeAudio = false
        oldAudio = nil
    }

    private func fail(_ message: String) {
        cancel()
        status = message
    }
}
