import AudioCommon
import F5TTS
import Foundation

@Observable
@MainActor
final class F5TTSViewModel {
    private var model: F5TTSModel?
    private(set) var isModelLoaded = false
    private(set) var isLoadingModel = false
    private(set) var loadingStatus = ""

    var text = "The quick brown fox jumps over the lazy dog."
    var referenceText = ""

    private(set) var isSynthesizing = false
    private(set) var synthesisStatus = ""
    var errorMessage: String?

    var referenceAudioURL: URL? {
        didSet { referenceAudioLabel = referenceAudioURL?.lastPathComponent ?? "No file selected" }
    }
    private(set) var referenceAudioLabel = "No file selected"
    let playbackManager = AudioPlaybackManager()
    private(set) var generatedSamples: [Float] = []
    private(set) var generatedSampleRate = 24000

    let exampleTexts = [
        "The quick brown fox jumps over the lazy dog.",
        "Hello and welcome to the F5-TTS voice cloning demo.",
        "This is zero-shot voice cloning running entirely on Apple Silicon.",
    ]

    init() { LogInfo("F5TTSViewModel initialized") }

    func loadModel() async {
        guard !isLoadingModel, !isModelLoaded else { return }
        isLoadingModel = true; errorMessage = nil; loadingStatus = "Downloading F5-TTS..."
        LogInfo("F5: loading \(F5TTSModel.defaultModelId)")
        let start = Date()
        do {
            model = try await F5TTSModel.fromPretrained { progress, status in
                DispatchQueue.main.async { self.loadingStatus = "\(status) (\(Int(progress*100))%)" }
            }
            let elapsed = Date().timeIntervalSince(start)
            LogInfo("F5: loaded in \(String(format: "%.1f", elapsed))s")
            isModelLoaded = true; loadingStatus = "Loaded (\(String(format: "%.1f", elapsed))s)"
        } catch {
            LogError("F5: load failed: \(error.localizedDescription)")
            errorMessage = "Failed to load F5-TTS: \(error.localizedDescription)"
        }
        isLoadingModel = false
    }

    func synthesize() async {
        guard let model else { errorMessage = "Model not loaded."; return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = "Enter text."; return }
        guard let refURL = referenceAudioURL else { errorMessage = "Select reference audio."; return }
        isSynthesizing = true; errorMessage = nil; synthesisStatus = "Synthesizing..."
        let refText = referenceText.trimmingCharacters(in: .whitespacesAndNewlines)
        LogInfo("F5: synthesizing text=\(trimmed.prefix(60))... refAudio=\(refURL.lastPathComponent)")

        do {
            let samples = try await Task.detached { [model] in
                return try await model.generate(text: trimmed, referenceAudio: refURL, referenceText: refText.isEmpty ? trimmed : refText)
            }.value
            LogInfo("F5: synthesis complete — \(samples.count) samples")
            generatedSamples = samples; generatedSampleRate = model.sampleRate
            synthesisStatus = "\(samples.count) samples (\(String(format: "%.1f", TimeInterval(samples.count)/TimeInterval(model.sampleRate)))s)"
            try playbackManager.play(samples: samples, sampleRate: model.sampleRate)
        } catch {
            LogError("F5: synthesis failed: \(error.localizedDescription)")
            errorMessage = "Synthesis failed: \(error.localizedDescription)"
        }
        isSynthesizing = false
    }

    func saveAudio(to url: URL) throws {
        guard !generatedSamples.isEmpty else { throw IndexTTS2ViewModel.SaveError.noAudio }
        try WAVWriter.write(samples: generatedSamples, sampleRate: generatedSampleRate, to: url)
    }

    func reset() {
        playbackManager.stop(); generatedSamples = []; synthesisStatus = ""; errorMessage = nil
    }
}
