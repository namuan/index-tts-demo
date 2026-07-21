import AudioCommon
import AVFoundation
import Foundation
import IndexTTS2TTS

@Observable
@MainActor
final class IndexTTS2ViewModel {
    private var model: IndexTTS2TTSModel?
    private(set) var isModelLoaded = false
    private(set) var isLoadingModel = false
    private(set) var loadingStatus = ""

    var text = "The quick brown fox jumps over the lazy dog."
    private(set) var isSynthesizing = false
    private(set) var synthesisProgress = 0.0
    private(set) var synthesisStatus = ""
    var errorMessage: String?

    var referenceAudioURL: URL? {
        didSet {
            if let url = referenceAudioURL {
                referenceAudioLabel = url.lastPathComponent
                LogInfo("IndexTTS2: reference audio set: \(url.path)")
            } else {
                referenceAudioLabel = "No file selected"
            }
        }
    }
    private(set) var referenceAudioLabel = "No file selected"

    var selectedEmotion: EmotionOption = .none
    var emotionWeight: Double = 0.5
    var speakingRate: Double = 1.0
    var maxPauseDuration: Double = 0.5
    var enablePauseCompression = true

    private(set) var generatedSamples: [Float] = []
    private(set) var generatedSampleRate: Int = 22050
    private(set) var generatedDuration: TimeInterval = 0
    let playbackManager = AudioPlaybackManager()

    let exampleTexts: [String] = [
        "The quick brown fox jumps over the lazy dog.",
        "Hello and welcome to the voice cloning demo.",
        "This is a demonstration of zero shot voice cloning using Apple Silicon.",
        "This TTS model can clone any voice from a short reference audio sample.",
        "The possibilities are endless including audiobooks virtual assistants and accessibility tools.",
    ]

    enum EmotionOption: String, CaseIterable, Identifiable {
        case none, happy, sad, angry, calm, surprised, afraid, disgusted, melancholic, excited
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .none: return "None (Reference emotion)"
            case .happy: return "Happy"
            case .sad: return "Sad"
            case .angry: return "Angry"
            case .calm: return "Calm"
            case .surprised: return "Surprised"
            case .afraid: return "Afraid"
            case .disgusted: return "Disgusted"
            case .melancholic: return "Melancholic"
            case .excited: return "Excited"
            }
        }
        var indexTTS2Preset: IndexTTS2EmotionPreset? {
            switch self {
            case .none: return nil
            case .happy: return .happy
            case .sad: return .sad
            case .angry: return .angry
            case .calm: return .calm
            case .surprised: return .surprised
            case .afraid: return .afraid
            case .disgusted: return .disgusted
            case .melancholic: return .melancholic
            case .excited: return .excited
            }
        }
    }

    init() { LogInfo("IndexTTS2ViewModel initialized") }

    private func cleanedForIndexTTS2(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.letters.contains(scalar) || scalar == " " {
                result.unicodeScalars.append(scalar)
            } else { result.append(" ") }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func loadModel() async {
        guard !isLoadingModel, !isModelLoaded else { return }
        isLoadingModel = true
        errorMessage = nil
        loadingStatus = "Starting download..."
        LogInfo("IndexTTS2: loading model \(IndexTTS2TTSModel.defaultModelId)")

        clearStaleLocks()

        let hfDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("huggingface/hub/models--aufklarer--IndexTTS2-MLX-fp16")
        if FileManager.default.fileExists(atPath: hfDir.path) {
            let blobCount = (try? FileManager.default.contentsOfDirectory(atPath: hfDir.appendingPathComponent("blobs").path).count) ?? 0
            LogInfo("IndexTTS2: existing HF cache: \(blobCount) blobs")
        }

        let start = Date()
        do {
            let loaded = try await Task.detached {
                return try await IndexTTS2TTSModel.fromPretrained { progress, status in
                    let pct = Int(progress * 100)
                    DispatchQueue.main.async {
                        self.loadingStatus = "\(status) (\(pct)%)"
                        self.synthesisProgress = progress
                    }
                }
            }.value

            let elapsed = Date().timeIntervalSince(start)
            LogInfo("IndexTTS2: model loaded in \(String(format: "%.1f", elapsed))s")
            model = loaded
            isModelLoaded = true
            loadingStatus = "Loaded (sample rate: \(loaded.sampleRate) Hz, \(String(format: "%.1f", elapsed))s)"
            synthesisProgress = 1.0
        } catch {
            LogError("IndexTTS2: model loading failed: \(error.localizedDescription)")
            errorMessage = "Failed to load model: \(error.localizedDescription)"
            loadingStatus = ""
        }
        isLoadingModel = false
    }

    func synthesize() async {
        guard let model else { errorMessage = "Model not loaded."; return }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { errorMessage = "Please enter text."; return }
        guard let refURL = referenceAudioURL else { errorMessage = "Select a reference audio file."; return }

        isSynthesizing = true
        errorMessage = nil
        synthesisStatus = "Synthesizing..."
        LogInfo("IndexTTS2: synthesizing \(trimmedText.prefix(80))...")

        let cleaned = cleanedForIndexTTS2(trimmedText)
        if cleaned != trimmedText { LogInfo("IndexTTS2: text cleaned → \(cleaned.prefix(80))...") }
        guard !cleaned.isEmpty else { errorMessage = "Text contains only punctuation."; isSynthesizing = false; return }

        let emotionControl: IndexTTS2EmotionControl?
        if let preset = selectedEmotion.indexTTS2Preset {
            emotionControl = try? IndexTTS2EmotionControl(preset: preset, weight: Float(emotionWeight))
        } else { emotionControl = nil }

        let options: IndexTTS2SynthesisOptions
        do {
            options = try IndexTTS2SynthesisOptions(
                speakingRate: Float(speakingRate),
                maxInternalPauseDuration: enablePauseCompression ? Float(maxPauseDuration) : nil)
        } catch {
            errorMessage = "Invalid settings: \(error.localizedDescription)"
            isSynthesizing = false
            return
        }

        let start = Date()
        do {
            let samples = try await Task.detached { [model] in
                return try await model.generate(
                    text: cleaned,
                    referenceAudio: refURL,
                    emotionControl: emotionControl,
                    synthesisOptions: options)
            }.value

            let elapsed = Date().timeIntervalSince(start)
            LogInfo("IndexTTS2: synthesis complete in \(String(format: "%.2f", elapsed))s — \(samples.count) samples")
            generatedSamples = samples
            generatedSampleRate = model.sampleRate
            generatedDuration = TimeInterval(samples.count) / TimeInterval(model.sampleRate)
            synthesisStatus = "\(samples.count) samples (\(String(format: "%.1f", generatedDuration))s at \(model.sampleRate) Hz)"

            try playbackManager.play(samples: samples, sampleRate: model.sampleRate)
        } catch {
            LogError("IndexTTS2: synthesis failed: \(error.localizedDescription)")
            errorMessage = "Synthesis failed: \(error.localizedDescription)"
        }
        isSynthesizing = false
    }

    func saveAudio(to url: URL) throws {
        guard !generatedSamples.isEmpty else { throw SaveError.noAudio }
        try WAVWriter.write(samples: generatedSamples, sampleRate: generatedSampleRate, to: url)
    }

    enum SaveError: LocalizedError {
        case noAudio
        var errorDescription: String? { "No generated audio to save." }
    }

    func clearCache() {
        LogInfo("IndexTTS2: clearing cache")
        for path in [
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("huggingface/hub/models--aufklarer--IndexTTS2-MLX-fp16"),
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("huggingface/hub/.locks/models--aufklarer--IndexTTS2-MLX-fp16"),
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("qwen3-speech/models/aufklarer/IndexTTS2-MLX-fp16"),
        ] {
            if FileManager.default.fileExists(atPath: path.path) {
                try? FileManager.default.removeItem(at: path)
            }
        }
        model = nil; isModelLoaded = false; loadingStatus = ""; errorMessage = nil
    }

    func reset() {
        playbackManager.stop(); generatedSamples = []; generatedDuration = 0
        synthesisStatus = ""; errorMessage = nil; synthesisProgress = 0
    }

    private func clearStaleLocks() {
        let lockDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("huggingface/hub/.locks/models--aufklarer--IndexTTS2-MLX-fp16/blobs")
        guard FileManager.default.fileExists(atPath: lockDir.path) else { return }
        let blobsDir = lockDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("blobs")
        do {
            for lockName in try FileManager.default.contentsOfDirectory(atPath: lockDir.path) where lockName.hasSuffix(".lock") {
                let blobPath = blobsDir.appendingPathComponent(String(lockName.dropLast(5))).path
                if !FileManager.default.fileExists(atPath: blobPath) {
                    try FileManager.default.removeItem(atPath: lockDir.appendingPathComponent(lockName).path)
                }
            }
        } catch { LogWarn("IndexTTS2: lock scan failed: \(error.localizedDescription)") }
    }
}
