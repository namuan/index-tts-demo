import AudioCommon
import AVFoundation
import Foundation
import IndexTTS2TTS

// ── Configuration ──────────────────────────────────────────────
let referenceAudioPath = ("~/temp/voice-extraction/vocals_29s.wav" as NSString).expandingTildeInPath
let testText = "This is a demonstration of zero-shot voice cloning using IndexTTS2 on Apple Silicon."

/// IndexTTS2 tokenizer uppercases and splits on whitespace. Punctuation
/// like `:` and `,` stays attached to words ("ENDLESS:") and fails Viterbi
/// if the combined token isn't in the vocabulary. Replace with spaces.
func cleanForIndexTTS2(_ text: String) -> String {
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
let cleanedText = cleanForIndexTTS2(testText)
if cleanedText != testText {
    log("Text cleaned: \"\(testText)\" → \"\(cleanedText)\"")
}
let outputPath = ("~/temp/voice-extraction/smoke_test_output.wav" as NSString).expandingTildeInPath

// ── Simple time-stamped log ────────────────────────────────────
let df = ISO8601DateFormatter()
df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
func log(_ msg: String) {
    print("\(df.string(from: Date()))  \(msg)")
}

// ── Memory reporting ──────────────────────────────────────────
func rssMB() -> Int? {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return nil }
    return Int(info.resident_size) / (1024 * 1024)
}

// ═══════════════════════════════════════════════════════════════
log("═══ IndexTTS2 Smoke Test ═══")
log("Reference audio: \(referenceAudioPath)")
log("Text: \(testText)")
log("Output: \(outputPath)")
log("RSS: \(rssMB().map{"\($0) MB"} ?? "N/A")")

// ── Validate reference file ───────────────────────────────────
guard FileManager.default.fileExists(atPath: referenceAudioPath) else {
    log("FATAL: reference audio not found at \(referenceAudioPath)")
    exit(1)
}
let refURL = URL(fileURLWithPath: referenceAudioPath)

// ── Inspect audio file ────────────────────────────────────────
do {
    let avFile = try AVAudioFile(forReading: refURL)
    let fmt = avFile.processingFormat
    let dur = Double(avFile.length) / fmt.sampleRate
    log("Audio info — rate: \(fmt.sampleRate) Hz, channels: \(fmt.channelCount), frames: \(avFile.length), duration: \(String(format:"%.1f", dur))s")
} catch {
    log("WARNING: could not inspect audio: \(error)")
}

log("RSS after audio open: \(rssMB().map{"\($0) MB"} ?? "N/A")")

// ── Load model from local cache ──────────────────────────────
let bundleDir = URL(fileURLWithPath: ("~/Library/Caches/qwen3-speech/models/aufklarer/IndexTTS2-MLX-fp16" as NSString).expandingTildeInPath)

log("--- Loading model ---")
let loadStart = Date()
let model: IndexTTS2TTSModel
do {
    // Skip network download entirely — load from cached bundle
    model = try await IndexTTS2TTSModel.fromBundle(bundleDir) { progress, status in
        log("Bundle load: \(Int(progress*100))% — \(status)")
    }
} catch {
    log("FATAL: model load from bundle failed: \(error)")
    log("Bundle path: \(bundleDir.path)")
    exit(1)
}
let loadT = Date().timeIntervalSince(loadStart)
log("Model loaded in \(String(format:"%.1f", loadT))s")
log("Sample rate: \(model.sampleRate) Hz")
log("Footprint: \(model.memoryFootprint) bytes")
log("RSS after load: \(rssMB().map{"\($0) MB"} ?? "N/A")")

// ── Synthesize ────────────────────────────────────────────────
log("--- Synthesizing ---")
let synStart = Date()
do {
    let samples: [Float] = try await model.generate(
        text: cleanedText,
        referenceAudio: refURL)

    let synT = Date().timeIntervalSince(synStart)
    let duration = TimeInterval(samples.count) / TimeInterval(model.sampleRate)

    log("Synthesis done in \(String(format:"%.1f", synT))s")
    log("Samples: \(samples.count)")
    log("Duration: \(String(format:"%.1f", duration))s")
    log("RTF: \(String(format:"%.2f", synT / max(duration, 0.001)))")
    log("RSS after synthesis: \(rssMB().map{"\($0) MB"} ?? "N/A")")

    // Check for silence (all zeros)
    let nonZero = samples.filter { abs($0) > 1e-6 }.count
    let peakSample = samples.map(abs).max() ?? 0
    let rms = sqrt(samples.reduce(0) { $0 + $1*$1 } / Float(samples.count))
    log("Signal — non-zero samples: \(nonZero)/\(samples.count), peak: \(String(format:"%.6f", peakSample)), RMS: \(String(format:"%.6f", rms))")

    guard nonZero > 0, peakSample > 1e-6 else {
        log("FATAL: generated audio is silent")
        exit(1)
    }

    // ── Write WAV ──────────────────────────────────────────────
    log("--- Writing output ---")
    try WAVWriter.write(samples: samples, sampleRate: model.sampleRate, to: URL(fileURLWithPath: outputPath))
    let outputSize = ((try? FileManager.default.attributesOfItem(atPath: outputPath))?[.size] as? Int) ?? -1
    log("WAV written: \(outputPath) (\(outputSize) bytes)")

} catch {
    let synT = Date().timeIntervalSince(synStart)
    log("FATAL: synthesis failed after \(String(format:"%.1f", synT))s: \(error)")
    exit(1)
}

// ── Emit success marker file ───────────────────────────────────
let markerPath = outputPath + ".done"
try? "success".write(toFile: markerPath, atomically: true, encoding: .utf8)

log("═══ PASS — output: \(outputPath) ═══")
