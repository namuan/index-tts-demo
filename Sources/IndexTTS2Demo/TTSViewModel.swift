import AudioCommon
import AVFoundation
import Foundation
import IndexTTS2TTS

/// The main ViewModel for IndexTTS2 text-to-speech demo.
///
/// Every significant stage is logged to `~/Library/Logs/IndexTTS2Demo/app.log`
/// with rolling rotation (5 × 500 KB).
@Observable
@MainActor
final class TTSViewModel {
    // MARK: - Model state
    private var model: IndexTTS2TTSModel?
    private(set) var isModelLoaded = false
    private(set) var isLoadingModel = false
    private(set) var loadingStatus = ""

    // MARK: - Synthesis state
    var text = "The quick brown fox jumps over the lazy dog."
    private(set) var isSynthesizing = false
    private(set) var synthesisProgress = 0.0
    private(set) var synthesisStatus = ""
    var errorMessage: String?

    // MARK: - Reference audio
    var referenceAudioURL: URL? {
        didSet {
            if let url = referenceAudioURL {
                referenceAudioLabel = url.lastPathComponent
                LogInfo("Reference audio set: \(url.path)")
            } else {
                referenceAudioLabel = "No file selected"
                LogDebug("Reference audio cleared")
            }
        }
    }
    private(set) var referenceAudioLabel = "No file selected"

    // MARK: - Emotion control
    var selectedEmotion: EmotionOption = .none {
        didSet { LogDebug("Emotion changed: \(selectedEmotion.displayName)") }
    }
    var emotionWeight: Double = 0.5 {
        didSet { LogDebug("Emotion weight changed: \(emotionWeight)") }
    }

    // MARK: - Synthesis options
    var speakingRate: Double = 1.0 {
        didSet { LogDebug("Speaking rate changed: \(speakingRate)") }
    }
    var maxPauseDuration: Double = 0.5 {
        didSet { LogDebug("Max pause duration changed: \(maxPauseDuration)s") }
    }
    var enablePauseCompression = true {
        didSet { LogDebug("Pause compression toggled: \(enablePauseCompression)") }
    }

    // MARK: - Generated audio
    private(set) var generatedSamples: [Float] = []
    private(set) var generatedSampleRate: Int = 22050
    private(set) var generatedDuration: TimeInterval = 0

    // MARK: - Playback
    let playbackManager = AudioPlaybackManager()

    // MARK: - Presets
    let exampleTexts: [String] = [
        "The quick brown fox jumps over the lazy dog.",
        "Hello and welcome to the voice cloning demo. I hope you enjoy this technology.",
        "This is a demonstration of zero shot voice cloning using Apple Silicon.",
        "This text to speech model can clone any voice from a short reference audio sample.",
        "The possibilities are endless including audiobooks, virtual assistants, and accessibility tools.",
    ]

    /// Available emotion options including "none".
    enum EmotionOption: String, CaseIterable, Identifiable {
        case none
        case happy
        case sad
        case angry
        case calm
        case surprised
        case afraid
        case disgusted
        case melancholic
        case excited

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

    // MARK: - Init

    init() {
        LogInfo("TTSViewModel initialized")
    }

    deinit {
        LogInfo("TTSViewModel deallocated")
    }

    // MARK: - Load model

    /// Remove stale huggingface hub lock files that can block downloads.
    /// These locks are created when a file download starts and removed when it
    /// completes. If the app was killed during a download they leak and the
    /// next attempt waits forever on a lock that will never release.
    private func clearStaleLocks() {
        let lockDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("huggingface/hub/.locks/models--aufklarer--IndexTTS2-MLX-fp16/blobs")
        guard FileManager.default.fileExists(atPath: lockDir.path) else { return }

        do {
            let locks = try FileManager.default.contentsOfDirectory(atPath: lockDir.path)
            let blobsDir = lockDir
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("blobs")

            var cleared = 0
            for lockName in locks where lockName.hasSuffix(".lock") {
                let blobName = String(lockName.dropLast(5)) // remove ".lock"
                let blobPath = blobsDir.appendingPathComponent(blobName).path
                let lockPath = lockDir.appendingPathComponent(lockName).path

                if !FileManager.default.fileExists(atPath: blobPath) {
                    // Lock exists but no blob → stale lock
                    try FileManager.default.removeItem(atPath: lockPath)
                    cleared += 1
                    LogInfo("Cleared stale lock: \(lockName)")
                }
            }

            if cleared > 0 {
                LogInfo("Cleared \(cleared) stale lock(s) from huggingface hub cache")
            } else {
                LogDebug("No stale locks found")
            }
        } catch {
            LogWarn("Could not scan lock directory: \(error.localizedDescription)")
        }
    }

    func loadModel() async {
        guard !isLoadingModel, !isModelLoaded else {
            LogWarn("loadModel called but model is already loaded or loading (loaded=\(isModelLoaded), loading=\(isLoadingModel))")
            return
        }

        isLoadingModel = true
        errorMessage = nil
        loadingStatus = "Starting IndexTTS2 model download..."
        LogInfo("━━━ Loading Model ━━━")
        LogInfo("Model ID: \(IndexTTS2TTSModel.defaultModelId)")

        // Check cache state before starting
        let hfDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("huggingface/hub/models--aufklarer--IndexTTS2-MLX-fp16")
        let qwenCacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("qwen3-speech/models/aufklarer/IndexTTS2-MLX-fp16")
        LogInfo("HF cache: \(hfDir.path)")
        LogInfo("App cache: \(qwenCacheDir.path)")

        // Log cache state
        if FileManager.default.fileExists(atPath: hfDir.path) {
            let blobCount = (try? FileManager.default.contentsOfDirectory(atPath: hfDir.appendingPathComponent("blobs").path).count) ?? 0
            let cacheSize = (try? FileManager.default.attributesOfItem(atPath: hfDir.path))?[.size] as? Int ?? 0
            LogInfo("Existing HF cache: \(blobCount) blobs, \(cacheSize) bytes")
        }
        if FileManager.default.fileExists(atPath: qwenCacheDir.path) {
            let totalSize = (try? FileManager.default.attributesOfItem(atPath: qwenCacheDir.path))?[.size] as? Int ?? 0
            LogInfo("Existing app cache: \(totalSize) bytes")
        }

        // Clear stale locks that would block the download
        clearStaleLocks()

        let downloadStart = Date()

        do {
            let loadedModel = try await Task.detached { () -> IndexTTS2TTSModel in
                LogInfo("Task.detached: starting fromPretrained download (this may take several minutes)")
                LogInfo("Required files: ~25+ files including gpt.safetensors (~1GB), s2mel.safetensors, qwen model, and 4 auxiliary models")
                LogInfo("If progress stalls, the current large .safetensors file is still downloading — the progress callback only fires AFTER each file completes")

                return try await IndexTTS2TTSModel.fromPretrained { progress, status in
                    let pct = Int(progress * 100)
                    let msg = status.isEmpty ? "Downloading... \(pct)%" : "\(status) (\(pct)%)"
                    AppLogger.shared.progress("Model download: \(msg)", progress)
                    DispatchQueue.main.async { [weak self] in
                        self?.loadingStatus = msg
                        self?.synthesisProgress = progress
                    }
                }
            }.value

            let elapsed = Date().timeIntervalSince(downloadStart)
            LogInfo("━━━ Model loaded in \(String(format: "%.1f", elapsed))s ━━━")
            LogInfo("Sample rate: \(loadedModel.sampleRate) Hz")
            LogInfo("Memory footprint: \(loadedModel.memoryFootprint) bytes")
            LogInfo("Bundle directory: \(loadedModel.bundleDirectory.path)")
            _ = MemoryLog("After model load") // baseline for OOM diagnosis
            if FileManager.default.fileExists(atPath: hfDir.path) {
                let blobCount = (try? FileManager.default.contentsOfDirectory(atPath: hfDir.appendingPathComponent("blobs").path).count) ?? 0
                let totalSize = (try? FileManager.default.attributesOfItem(atPath: hfDir.path))?[.size] as? Int ?? 0
                LogInfo("Final HF cache: \(blobCount) blobs, \(totalSize) bytes")
            }

            self.model = loadedModel
            isModelLoaded = true
            loadingStatus = "Model loaded (sample rate: \(loadedModel.sampleRate) Hz, took \(String(format: "%.1f", elapsed))s)"
            synthesisProgress = 1.0

        } catch {
            let elapsed = Date().timeIntervalSince(downloadStart)
            LogError("━━━ Model loading FAILED after \(String(format: "%.1f", elapsed))s ━━━")
            LogError("Error: \(error.localizedDescription)")
            if let err = error as? AudioModelError {
                LogError("AudioModelError detail: \(err.localizedDescription)")
            }

            // Check for locks that might have caused the issue
            let lockDir = hfDir.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent(".locks/models--aufklarer--IndexTTS2-MLX-fp16/blobs")
            if FileManager.default.fileExists(atPath: lockDir.path) {
                if let locks = try? FileManager.default.contentsOfDirectory(atPath: lockDir.path) {
                    for lockName in locks where lockName.hasSuffix(".lock") {
                        let blobName = String(lockName.dropLast(5))
                        let blobPath = lockDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                            .appendingPathComponent("blobs").appendingPathComponent(blobName).path
                        if !FileManager.default.fileExists(atPath: blobPath) {
                            LogError("Stale lock detected after failure: \(lockName) (missing blob)")
                        }
                    }
                }
            }

            errorMessage = "Failed to load model: \(error.localizedDescription)"
            loadingStatus = ""
            synthesisProgress = 0
        }

        isLoadingModel = false
        LogInfo("isLoadingModel = false, isModelLoaded = \(isModelLoaded)")
    }

    // MARK: - Synthesize

    func synthesize() async {
        LogInfo("━━━ Synthesis Request ━━━")
        LogInfo("Text length: \(text.count) chars")
        LogInfo("Text preview: \(text.prefix(120))")

        guard let model else {
            LogError("Synthesis aborted: model not loaded")
            errorMessage = "Model not loaded. Please load the model first."
            return
        }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            LogWarn("Synthesis aborted: empty text")
            errorMessage = "Please enter some text to synthesize."
            return
        }

        guard let referenceURL = referenceAudioURL else {
            LogWarn("Synthesis aborted: no reference audio selected")
            errorMessage = "Please select a reference audio file for voice cloning."
            return
        }

        // Validate reference file exists and is readable
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: referenceURL.path) else {
            LogError("Reference audio file does not exist: \(referenceURL.path)")
            errorMessage = "Reference audio file not found. Please re-select."
            return
        }
        let fileSize = ((try? fileManager.attributesOfItem(atPath: referenceURL.path))?[.size] as? Int) ?? 0
        LogInfo("Reference audio file: \(referenceURL.path) (\(fileSize) bytes)")

        isSynthesizing = true
        errorMessage = nil
        synthesisProgress = 0
        synthesisStatus = "Preparing reference conditioning..."
        let synthesisStart = Date()

        do {
            // ── Emotion control ──
            var emotionDesc = "none"
            let emotionControl: IndexTTS2EmotionControl?
            if let preset = selectedEmotion.indexTTS2Preset {
                emotionDesc = "\(preset.rawValue) @ weight \(emotionWeight)"
                emotionControl = try? IndexTTS2EmotionControl(
                    preset: preset,
                    weight: Float(emotionWeight))
                LogInfo("Emotion control: \(emotionDesc)")
            } else {
                emotionControl = nil
                LogInfo("Emotion control: none (using reference emotion)")
            }

            // ── Synthesis options ──
            let pauseDesc = enablePauseCompression ? "max \(maxPauseDuration)s" : "disabled"
            LogInfo("Speaking rate: \(speakingRate)")
            LogInfo("Pause compression: \(pauseDesc)")
            LogInfo("S2Mel steps: 15 (default)")

            let options = try IndexTTS2SynthesisOptions(
                speakingRate: Float(speakingRate),
                maxInternalPauseDuration: enablePauseCompression ? Float(maxPauseDuration) : nil)

            // ── Text preprocessing for tokenizer compatibility ──
            // IndexTTS2's SentencePiece tokenizer uppercases and splits on
            // whitespace. Only `trimmingCharacters(in:)` strips edges —
            // internal punctuation (:, !, comma, period) stays attached to
            // words ("ENDLESS:") and fails Viterbi because the combined
            // token isn't in the vocabulary.
            let cleanedText = cleanedForIndexTTS2(trimmedText)
            if cleanedText != trimmedText {
                LogInfo("Text cleaned for tokenizer: \"\(trimmedText)\" → \"\(cleanedText)\"")
            }
            guard !cleanedText.isEmpty else {
                errorMessage = "Text contains only punctuation — please add words."
                isSynthesizing = false
                return
            }

            // ═══ DIAGNOSTIC: inspect reference audio file ═══
            do {
                let avFile = try AVAudioFile(forReading: referenceURL)
                let fmt = avFile.processingFormat
                let dur = Double(avFile.length) / fmt.sampleRate
                LogSync("AUDIO FILE — rate: \(fmt.sampleRate) Hz, channels: \(fmt.channelCount), frames: \(avFile.length), duration: \(String(format:"%.1f", dur))s, size: \(fileSize) bytes")
            } catch {
                LogSync("AUDIO FILE — could not open: \(error.localizedDescription)")
            }

            // ═══ DIAGNOSTIC: memory + flush before MLX ═══
            _ = MemoryLog("BEFORE model.generate()")
            FlushLogs()
            LogSync("→ ENTERING model.generate(…). If the log ends here, the crash is the very first thing inside generate().")

            let genStart = Date()
            let samples: [Float]

            do {
                samples = try await Task.detached { [model] in
                    LogSync("▸ Task.detached entered. About to call model.generate().")
                    _ = MemoryLog("INSIDE detached task, before model.generate()")
                    // Flush again inside the detached task (different thread)
                    FlushLogs()

                    let result = try await model.generate(
                        text: cleanedText,
                        referenceAudio: referenceURL,
                        emotionControl: emotionControl,
                        synthesisOptions: options)

                    LogSync("▸ model.generate() returned inside detached task (\(result.count) samples)")
                    _ = MemoryLog("INSIDE detached task, after model.generate()")
                    return result
                }.value
            } catch {
                let elapsed = Date().timeIntervalSince(genStart)
                LogSync("▸ model.generate() THREW after \(String(format: "%.1f", elapsed))s: \(error.localizedDescription)")
                LogError("MLX inference failed after \(String(format: "%.1f", elapsed))s: \(error.localizedDescription)")
                throw error
            }

            let genElapsed = Date().timeIntervalSince(genStart)
            LogSync("▸ model.generate() returned successfully in \(String(format: "%.2f", genElapsed))s")
            _ = MemoryLog("AFTER model.generate()")
            LogInfo("model.generate() returned in \(String(format: "%.2f", genElapsed))s")

            guard !samples.isEmpty else {
                LogError("Synthesis returned empty samples array")
                errorMessage = "Synthesis produced no audio samples."
                isSynthesizing = false
                return
            }

            generatedSamples = samples
            generatedSampleRate = model.sampleRate
            generatedDuration = TimeInterval(samples.count) / TimeInterval(model.sampleRate)
            let totalElapsed = Date().timeIntervalSince(synthesisStart)
            LogInfo("━━━ Synthesis complete ━━━")
            LogInfo("Samples: \(samples.count)")
            LogInfo("Duration: \(String(format: "%.2f", generatedDuration))s")
            LogInfo("Sample rate: \(model.sampleRate) Hz")
            LogInfo("Total time: \(String(format: "%.2f", totalElapsed))s")
            LogInfo("RTF: \(String(format: "%.2f", totalElapsed / max(generatedDuration, 0.001)))")
            synthesisStatus = "Generated \(samples.count) samples (\(String(format: "%.1f", generatedDuration))s at \(model.sampleRate) Hz)"

            // ── Auto-play ──
            LogInfo("Starting playback...")
            do {
                try playbackManager.play(samples: samples, sampleRate: model.sampleRate)
                LogInfo("Playback started successfully")
            } catch {
                LogError("Playback failed to start: \(error.localizedDescription)")
                // Don't fail synthesis for playback issues — the audio is still generated
                errorMessage = "Synthesis succeeded but playback failed: \(error.localizedDescription)"
            }

        } catch let error as AudioModelError {
            LogError("AudioModelError during synthesis: \(error.localizedDescription)")
            errorMessage = "Synthesis failed: \(error.localizedDescription)"
        } catch {
            LogError("Unexpected error during synthesis: \(error.localizedDescription)")
            LogError("Error type: \(type(of: error))")
            errorMessage = "Synthesis failed: \(error.localizedDescription)"
        }

        isSynthesizing = false
        synthesisProgress = isSynthesizing ? 0 : 1.0
        LogInfo("isSynthesizing = false, synthesisProgress = \(synthesisProgress)")
    }

    // MARK: - Save audio

    func saveAudio(to url: URL) throws {
        LogInfo("━━━ Save Audio ━━━")
        LogInfo("Target: \(url.path)")

        guard !generatedSamples.isEmpty else {
            LogWarn("Save audio aborted: no samples available")
            throw SaveError.noAudio
        }

        LogInfo("Writing \(generatedSamples.count) samples at \(generatedSampleRate) Hz")
        let writeStart = Date()
        try WAVWriter.write(
            samples: generatedSamples,
            sampleRate: generatedSampleRate,
            to: url)
        let elapsed = Date().timeIntervalSince(writeStart)
        let fileSize = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? 0
        LogInfo("WAV written in \(String(format: "%.3f", elapsed))s (\(fileSize) bytes)")
    }

    enum SaveError: LocalizedError {
        case noAudio

        var errorDescription: String? {
            switch self {
            case .noAudio: return "No generated audio to save."
            }
        }
    }

    // MARK: - Reset

    // MARK: - Cache management

    /// Clear the huggingface hub cache for this model so the next
    /// `loadModel()` attempt downloads everything fresh.
    func clearCache() {
        LogInfo("━━━ Clearing model cache ━━━")

        let paths = [
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("huggingface/hub/models--aufklarer--IndexTTS2-MLX-fp16"),
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("huggingface/hub/.locks/models--aufklarer--IndexTTS2-MLX-fp16"),
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("qwen3-speech/models/aufklarer/IndexTTS2-MLX-fp16"),
        ]

        for path in paths {
            if FileManager.default.fileExists(atPath: path.path) {
                do {
                    try FileManager.default.removeItem(at: path)
                    LogInfo("Removed: \(path.path)")
                } catch {
                    LogError("Failed to remove \(path.path): \(error.localizedDescription)")
                }
            } else {
                LogDebug("Does not exist (skipping): \(path.path)")
            }
        }

        isModelLoaded = false
        model = nil
        loadingStatus = ""
        errorMessage = nil
        synthesisProgress = 0
        LogInfo("Cache cleared — model will be re-downloaded on next load")
    }

    /// Replace all non-letter characters with spaces so the IndexTTS2
    /// tokenizer never hits a combined token like "INDEXTTS2" or "ENDLESS:".
    /// Digits, punctuation, symbols — all become spaces. Only letters and
    /// CJK ideographs pass through.
    private func cleanedForIndexTTS2(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.letters.contains(scalar) || scalar == " " {
                result.unicodeScalars.append(scalar)
            } else {
                result.append(" ")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func reset() {
        LogInfo("Resetting ViewModel state")
        playbackManager.stop()
        generatedSamples = []
        generatedDuration = 0
        synthesisStatus = ""
        errorMessage = nil
        synthesisProgress = 0
    }
}
