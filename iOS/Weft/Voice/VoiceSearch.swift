import AVFoundation
import Speech
import UIKit

/// Listens while the pill is held and turns speech into text on the device. Recognition that
/// would need Apple's servers is refused: what is said stays on the phone.
final class VoiceSearch {
    enum Failure {
        case denied, unavailable
    }

    // The system session is shared. Finish one search's deactivation before the next
    // activation, without ever blocking the main thread. Only this queue touches activeSession.
    private static let sessionQueue = DispatchQueue(label: "weft.voice.session")
    private var activeSession: AVAudioSession?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private(set) var transcript = ""
    private var cannedTimer: Timer?

    /// The words so far, and how loud the voice is (0…1), as they come.
    var onTranscript: ((String) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onFailure: ((Failure) -> Void)?

    func start() {
        transcript = ""
        if let canned = LaunchOptions.fakeVoice {
            // Tests speak with a launch argument instead of a microphone.
            cannedTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
                self?.transcript = canned
                self?.onTranscript?(canned)
            }
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        self.request = request
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.request === request else { return }
                guard status == .authorized else { self.onFailure?(.denied); return }
                AVAudioApplication.requestRecordPermission { [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self, self.request === request else { return }
                        guard granted else { self.onFailure?(.denied); return }
                        self.listen(request)
                    }
                }
            }
        }
    }

    private func listen(_ request: SFSpeechAudioBufferRecognitionRequest) {
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            onFailure?(.unavailable)
            return
        }
        Self.sessionQueue.async {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true)
                self.activeSession = session
                DispatchQueue.main.async {
                    guard self.request === request else { return }
                    self.record(request, with: recognizer)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.request === request else { return }
                    self.onFailure?(.unavailable)
                }
            }
        }
    }

    private func record(_ request: SFSpeechAudioBufferRecognitionRequest, with recognizer: SFSpeechRecognizer) {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stop()
            onFailure?(.unavailable)
            return
        }
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0] else { return }
            var sum: Float = 0
            for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
            let level = min(1, sqrt(sum / Float(max(1, buffer.frameLength))) * 12)
            DispatchQueue.main.async {
                guard self?.request === request else { return }
                self?.onLevel?(level)
            }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            onFailure?(.unavailable)
            return
        }
        task = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let result else { return }
            DispatchQueue.main.async {
                guard self?.request === request else { return }
                self?.transcript = result.bestTranscription.formattedString
                self?.onTranscript?(result.bestTranscription.formattedString)
            }
        }
    }

    /// Stops listening and returns what was heard.
    @discardableResult
    func stop() -> String {
        cannedTimer?.invalidate()
        cannedTimer = nil
        if let engine {
            if engine.isRunning { engine.stop() }
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        if let request {
            self.request = nil
            request.endAudio()
            task?.finish()
            task = nil
            Self.sessionQueue.async {
                try? self.activeSession?.setActive(false, options: .notifyOthersOnDeactivation)
                self.activeSession = nil
            }
        }
        return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
