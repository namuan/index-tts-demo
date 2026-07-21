import AudioCommon
import CosyVoiceTTS
import Foundation

@Observable
@MainActor
final class CosyVoiceTTSViewModel {
    private var model: CosyVoiceTTSModel?
    private(set) var isModelLoaded = false
    private(set) var isLoadingModel = false
    private(set) var loadingStatus = ""

    var text = "The quick brown fox jumps over the lazy dog."
    var language = "en"
    var instruction = "Speak in a calm and friendly tone."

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
        "Hello and welcome to the CosyVoice text-to-speech demo.",
        "This TTS model can clone any voice and follow speaking instructions.",
    ]

    let languages = ["en", "zh", "ja", "ko"]

    init() { LogInfo("CosyVoiceTTSViewModel initialized") }

    func loadModel() async {
        guard !isLoadingModel, !isModelLoaded else { return }
        isLoadingModel = true; errorMessage = nil; loadingStatus = "Downloading CosyVoice..."
        LogInfo("CosyVoice: loading \(CosyVoiceTTSModel.defaultModelId)")
        let start = Date()
        do {
            model = try await CosyVoiceTTSModel.fromPretrained { progress, status in
                DispatchQueue.main.async { self.loadingStatus = "\(status) (\(Int(progress*100))%)" }
            }
            let elapsed = Date().timeIntervalSince(start)
            LogInfo("CosyVoice: loaded in \(String(format: "%.1f", elapsed))s")
            isModelLoaded = true; loadingStatus = "Loaded (\(String(format: "%.1f", elapsed))s)"
        } catch {
            LogError("CosyVoice: load failed: \(error.localizedDescription)")
            errorMessage = "Failed to load CosyVoice: \(error.localizedDescription)"
        }
        isLoadingModel = false
    }

    func synthesize() async {
        guard let model else { errorMessage = "Model not loaded."; return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = "Enter text."; return }
        isSynthesizing = true; errorMessage = nil; synthesisStatus = "Synthesizing..."
        LogInfo("CosyVoice: text=\(trimmed.prefix(60))... lang=\(language)")

        let lang = self.language
        let instructionTrimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let useInstruction = !instructionTrimmed.isEmpty
        do {
            let samples: [Float] = model.synthesize(
                text: trimmed,
                language: lang,
                instruction: useInstruction ? instructionTrimmed : "You are a helpful assistant.",
                verbose: false)
            LogInfo("CosyVoice: synthesis complete — \(samples.count) samples")
            generatedSamples = samples; generatedSampleRate = 24000
            synthesisStatus = "\(samples.count) samples (\(String(format: "%.1f", TimeInterval(samples.count)/24000))s)"
            try playbackManager.play(samples: samples, sampleRate: 24000)
        } catch {
            LogError("CosyVoice: synthesis failed: \(error.localizedDescription)")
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
