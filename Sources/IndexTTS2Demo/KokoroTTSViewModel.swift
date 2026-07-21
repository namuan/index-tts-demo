import AudioCommon
import Foundation
import KokoroTTS

@Observable
@MainActor
final class KokoroTTSViewModel {
    private var model: KokoroTTSModel?
    private(set) var isModelLoaded = false
    private(set) var isLoadingModel = false
    private(set) var loadingStatus = ""
    private(set) var availableVoices: [String] = []

    var text = "Hello, welcome to the Kokoro text-to-speech demo."
    var selectedVoice = "af_heart"
    var language = "en"
    var speed: Float = 1.0

    private(set) var isSynthesizing = false
    private(set) var synthesisStatus = ""
    var errorMessage: String?

    private(set) var generatedSamples: [Float] = []
    private(set) var generatedSampleRate = KokoroTTSModel.outputSampleRate
    let playbackManager = AudioPlaybackManager()

    let exampleTexts = [
        "Hello, welcome to the Kokoro text-to-speech demo.",
        "The quick brown fox jumps over the lazy dog.",
        "I'm an on-device TTS model running entirely on Apple Silicon.",
    ]

    let languages = ["en", "ja", "zh", "ko", "fr", "es", "it", "pt", "hi", "ar"]

    init() { LogInfo("KokoroTTSViewModel initialized") }

    func loadModel() async {
        guard !isLoadingModel, !isModelLoaded else { return }
        isLoadingModel = true; errorMessage = nil; loadingStatus = "Downloading Kokoro model..."
        LogInfo("Kokoro: loading \(KokoroTTSModel.defaultModelId)")
        let start = Date()
        do {
            let loaded = try await KokoroTTSModel.fromPretrained { progress, status in
                DispatchQueue.main.async { self.loadingStatus = "\(status) (\(Int(progress*100))%)" }
            }
            let elapsed = Date().timeIntervalSince(start)
            availableVoices = loaded.availableVoices
            if !availableVoices.isEmpty { selectedVoice = availableVoices.first! }
            LogInfo("Kokoro: loaded in \(String(format: "%.1f", elapsed))s — \(availableVoices.count) voices")
            model = loaded; isModelLoaded = true
            loadingStatus = "Loaded — \(availableVoices.count) voices, \(String(format: "%.1f", elapsed))s"
        } catch {
            LogError("Kokoro: load failed: \(error.localizedDescription)")
            errorMessage = "Failed to load Kokoro: \(error.localizedDescription)"
        }
        isLoadingModel = false
    }

    func synthesize() async {
        guard let model else { errorMessage = "Model not loaded."; return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = "Enter text."; return }
        isSynthesizing = true; errorMessage = nil; synthesisStatus = "Synthesizing..."
        let voice = selectedVoice
        let lang = language
        let spd = speed
        LogInfo("Kokoro: synthesizing voice=\(voice) lang=\(lang) speed=\(spd)")

        do {
            let samples = try await Task.detached {
                return try model.synthesize(
                    text: trimmed, voice: voice, language: lang, speed: spd)
            }.value

            LogInfo("Kokoro: synthesis complete — \(samples.count) samples")
            generatedSamples = samples; generatedSampleRate = KokoroTTSModel.outputSampleRate
            synthesisStatus = "\(samples.count) samples (\(String(format: "%.1f", TimeInterval(samples.count)/24000))s)"
            try playbackManager.play(samples: samples, sampleRate: KokoroTTSModel.outputSampleRate)
        } catch {
            LogError("Kokoro: synthesis failed: \(error.localizedDescription)")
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
