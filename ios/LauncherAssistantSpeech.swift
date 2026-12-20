@preconcurrency import AVFoundation
@preconcurrency import Speech
import SwiftUI
import UIKit

@MainActor
final class LauncherAssistantSpeech: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var requesting = false
    @Published private(set) var status: String?
    var transcription: ((String) -> Void)?
    var finalTranscription: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private var activeRecognizer: SFSpeechRecognizer?
    private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var tapped = false
    private var activeAudio = false
    private var oldAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var generation = UUID()
    private var partial = ""

    func toggle() {
        if listening {
            let text = partial
            cancel()
            if !text.isEmpty { transcription?(text) }
            return
        }
        if requesting {
            cancel()
            return
        }

        status = nil
        guard ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"].allSatisfy({
            !(Bundle.main.object(forInfoDictionaryKey: $0) as? String ?? "").isEmpty
        }),
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
        recognizer.supportsOnDeviceRecognition else {
            status = "Локальное распознавание русского недоступно. Можно написать сообщение."
            return
        }

        let id = UUID()
        generation = id
        requesting = true
        SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
            let granted = authorization == .authorized
            Task { @MainActor [weak self] in
                guard let self, self.generation == id else { return }
                if !granted {
                    self.fail("Разреши распознавание речи в настройках iPhone или напиши сообщение.")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == id else { return }
                        guard granted else {
                            self.fail("Микрофон недоступен. Можно написать сообщение.")
                            return
                        }
                        self.start(id: id)
                    }
                }
            }
        }
    }

    private func start(id: UUID) {
        guard UIApplication.shared.applicationState != .background else { cancel(); return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            fail("Локальное распознавание сейчас недоступно. Можно написать сообщение.")
            return
        }

        let session = AVAudioSession.sharedInstance()
        oldAudio = (session.category, session.mode, session.categoryOptions)
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
            activeAudio = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                fail("Не удалось открыть микрофон.")
                return
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            activeRequest = request
            request.shouldReportPartialResults = true
            Self.install(input, format: format, request: request)
            tapped = true
            engine.prepare()
            try engine.start()
            requesting = false
            listening = true

            activeRecognizer = recognizer
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let transcript = result?.bestTranscription.formattedString
                let final = result?.isFinal == true
                let failed = error != nil
                Task { @MainActor [weak self] in
                    guard let self, self.generation == id else { return }
                    if let transcript { self.partial = transcript }
                    if final {
                        let draft = self.partial
                        self.cancel()
                        if !draft.isEmpty {
                            if let handler = self.finalTranscription { handler(draft) }
                            else { self.transcription?(draft) }
                        } else { self.status = "Речь не распознана." }
                    } else if failed {
                        self.fail("Не удалось распознать речь. Можно написать сообщение.")
                    }
                }
            }
            timeout = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let self, self.generation == id else { return }
                let draft = self.partial
                self.cancel()
                if !draft.isEmpty { self.transcription?(draft) }
                else { self.status = "Речь не распознана." }
            }
        } catch {
            fail("Не удалось запустить микрофон. Можно написать сообщение.")
        }
    }

    // Audio tap deliberately does not inherit the UI actor.
    private nonisolated static func install(_ input: AVAudioInputNode, format: AVAudioFormat,
                                            request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    func finishCapture() {
        guard listening, let request = activeRequest else { cancel(); return }
        if engine.isRunning { engine.stop() }
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        request.endAudio()
        listening = false
        requesting = true
        timeout?.cancel()
        let id = generation
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self, self.generation == id else { return }
            let draft = self.partial
            self.cancel()
            if !draft.isEmpty { self.transcription?(draft) }
            else { self.status = "Речь не распознана." }
        }
    }

    func cancel() {
        generation = UUID()
        listening = false
        requesting = false
        partial = ""
        timeout?.cancel()
        timeout = nil
        if engine.isRunning { engine.stop() }
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        recognition?.cancel()
        recognition = nil
        activeRecognizer = nil
        activeRequest = nil
        let session = AVAudioSession.sharedInstance()
        if activeAudio { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        activeAudio = false
        if let (category, mode, options) = oldAudio {
            try? session.setCategory(category, mode: mode, options: options)
        }
        oldAudio = nil
    }

    private func fail(_ message: String) {
        cancel()
        status = message
    }
}
