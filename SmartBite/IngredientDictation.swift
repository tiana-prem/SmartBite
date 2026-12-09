import Foundation
import AVFoundation
import Speech
import Combine

@MainActor
final class IngredientDictation: ObservableObject {
    @Published private(set) var recording = false
    @Published private(set) var requesting = false
    @Published private(set) var transcript = ""
    @Published var error: String?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?
    private var tapInstalled = false
    private var generation = UUID()

    func start() async {
        guard !recording && !requesting else { return }
        stop()
        let run = UUID(); generation = run
        requesting = true; transcript = ""; error = nil
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard generation == run else { return }
        guard speech == .authorized else {
            requesting = false; error = "Allow Speech Recognition for SmartBite in Settings to use voice input. You can still type."; return
        }
        let microphone = await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard generation == run else { return }
        guard microphone else {
            requesting = false; error = "Allow Microphone access for SmartBite in Settings to use voice input. You can still type."; return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            requesting = false; error = "Speech recognition is unavailable right now. Try again or type your ingredients."; return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let bufferRequest = SFSpeechAudioBufferRecognitionRequest()
            bufferRequest.shouldReportPartialResults = true
            bufferRequest.taskHint = .dictation
            if recognizer.supportsOnDeviceRecognition { bufferRequest.requiresOnDeviceRecognition = true }
            request = bufferRequest
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 && format.channelCount > 0 else {
                throw NSError(domain: "SmartBite", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone is available. Try voice input on your iPhone."])
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in bufferRequest.append(buffer) }
            tapInstalled = true
            recognition = recognizer.recognitionTask(with: bufferRequest) { [weak self] result, failure in
                let text = result?.bestTranscription.formattedString
                let final = result?.isFinal ?? false
                let failed = failure != nil
                Task { @MainActor [weak self] in
                    guard let self, self.generation == run else { return }
                    if let text { self.transcript = text }
                    if final || failed {
                        self.stop()
                        if failed && self.transcript.isEmpty { self.error = "Couldn’t hear any ingredients. Try again or type them below." }
                    }
                }
            }
            engine.prepare(); try engine.start()
            requesting = false; recording = true
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(45))
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        } catch {
            stop(); self.error = error.localizedDescription
        }
    }

    func stop() {
        generation = UUID()
        timeout?.cancel(); timeout = nil
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        request?.endAudio(); recognition?.cancel()
        request = nil; recognition = nil
        recording = false; requesting = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
