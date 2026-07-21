# Lessons Learned — IndexTTS2 Demo

Building a SwiftUI macOS app to demonstrate zero-shot voice cloning with the
[speech-swift](https://github.com/soniqo/speech-swift) library and the
[IndexTTS2](https://github.com/soniqo/speech-swift/blob/main/docs/models/indextts2.md)
MLX model.

---

## 1. MLX Requires a Pre-Compiled Metal Shader Library

**Symptom:** The app crashe d reproducibly inside `model.generate()`. No crash report
was generated. The log stopped abruptly at the call site.

**Root cause:** MLX looks for `mlx.metallib` next to the binary at runtime. When
it's missing, MLX prints `"Failed to load the default metallib"` to stderr and
exits the process — no Swift exception, no crash report, no log entry.

**Fix:** Build the Metal shader library from the MLX kernel sources:

```bash
# Locate the 33 .metal shader files
KERNELS_DIR=".build/checkouts/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/kernels"

# Compile each to .air, then link into .metallib
xcrun -sdk macosx metal -c $KERNELS_DIR/*.metal -o shader.air
xcrun -sdk macosx metallib *.air -o .build/debug/mlx.metallib
```

The speech-swift repo ships `scripts/build_mlx_metallib.sh` that automates
this. The resulting `mlx.metallib` is ~107 MB for 33 shaders.

**Lesson:** Any app that imports an MLX-dependent module must ship `mlx.metallib`
in the same directory as the executable. CI, install scripts, and `.app` bundles
all need this step. The AGENTS.md warning about "~5x slower with JIT" is
misleading — the real risk is a fatal crash, not just slowness.

---

## 2. HuggingFace Hub File Locks Can Block Downloads Indefinitely

**Symptom:** Model download appeared "stuck" at 26% for minutes. The process was
alive (PID visible, 1.1% CPU) but had **zero network activity**.

**Root cause:** The HuggingFace hub downloader uses lock files
(`~/.cache/huggingface/hub/.locks/.../*.lock`) per blob. When a process is killed
mid-download, the lock file persists. On restart, `HuggingFaceDownloader` waits
on the lock forever — no timeout, no retry, no error.

We found the process holding an open file descriptor on:
```
a5b448aae319…lock  (0 bytes, fd 15)
```
The corresponding blob file did **not** exist — a stale lock.

**Fix:** Add a startup cleanup that scans `~/.cache/huggingface/hub/.locks/` for
lock files whose matching blob doesn't exist, and removes them:

```swift
for lockName in locks where lockName.hasSuffix(".lock") {
    let blobName = String(lockName.dropLast(5))
    if !FileManager.default.fileExists(atPath: blobPath) {
        try FileManager.default.removeItem(atPath: lockPath)
    }
}
```

Also expose a **"Clear Cache & Retry"** button in the UI that wipes the entire
cache so the user can start fresh.

**Lesson:** Always clean stale locks before downloading from HuggingFace.
The UI should have a visible "retry" path, not just an indefinite spinner.

---

## 3. The HuggingFace Hub Cache Has Two Different Formats

The speech-swift library uses **two** cache directories:

| Cache | Path | Format |
|-------|------|--------|
| Download cache | `~/Library/Caches/qwen3-speech/models/{org}/{repo}/` | Flat files (original filenames) |
| HF hub cache | `~/.cache/huggingface/hub/models--{org}--{repo}/` | Content-addressed blobs + snapshot symlinks |

The `HuggingFaceDownloader` writes to the **HF hub cache** (blob format).
`IndexTTS2BundleLoader.load()` copies verified files to the **app cache**
(flat format). `fromPretrained()` checks the HF hub cache first, then falls
back to downloading.

**Lesson:** Populating the cache manually requires both formats:

```
# Flat app cache (fromPretrained reads from here on success)
~/Library/Caches/qwen3-speech/models/aufklarer/IndexTTS2-MLX-fp16/

# HF hub cache (fromPretrained checks here first)
~/.cache/huggingface/hub/models--aufklarer--IndexTTS2-MLX-fp16/
  ├── blobs/{sha256}       — content-addressed file data
  ├── snapshots/{revision}/ — symlinks with original names → blobs
  └── refs/main            — commit hash
```

If you only populate the flat cache, `fromPretrained` will still try to
download because the HF hub cache is checked first. Use `fromBundle()` to
load directly from a local directory:

```swift
let model = try await IndexTTS2TTSModel.fromBundle(bundleDir)
```

---

## 4. SentencePiece Tokenizer Can Fail on Punctuation

**Symptom:** The first synthesis attempt threw `IndexTTS2TokenizerError:
could not encode text`. The Viterbi algorithm failed to find a valid path
through the vocabulary for `"Hello! Welcome to the IndexTTS2 voice cloning demo."`.

**Root cause:** The IndexTTS2 tokenizer preprocesses text by uppercasing
and joining with `▁`, then runs Viterbi encoding. Characters like `!`, `.`,
and `?` may not be in the SentencePiece vocabulary. When the search can't
reach the end of the string, it throws `unencodableText`.

The tokenizer code (from `IndexTTS2Tokenizer.swift`):
```swift
guard bestScores[scalars.count].isFinite else {
    throw IndexTTS2TokenizerError.unencodableText(text)
}
```

**Fix:** Strip trailing punctuation before passing to the tokenizer:

```swift
let cleaned = text.trimmingCharacters(in: .punctuationCharacters)
                   .trimmingCharacters(in: .whitespacesAndNewlines)
```

**Lesson:** TTS tokenizers trained on specific corpora may not handle all
Unicode. Always sanitize the input: strip punctuation, normalize whitespace,
and keep text within the max length (IndexTTS2: 2,048 Unicode scalars).

---

## 5. MLX Inference Must Run Off the Main Actor

**Symptom:** The UI froze during synthesis, and the app appeared to hang.
If synthesis took too long, the OS could kill the process (watchdog).

**Root cause:** `IndexTTS2TTSModel.generate()` is marked `async throws` but
executes synchronous MLX GPU work — Metal kernel launches are blocking.
Running this on `@MainActor` (which SwiftUI views do by default) blocks
event processing and renders.

**Fix:** Wrap the call in `Task.detached`:

```swift
samples = try await Task.detached { [model] in
    return try await model.generate(
        text: cleanedText,
        referenceAudio: referenceURL,
        …)
}.value
```

`IndexTTS2TTSModel` is `@unchecked Sendable` (it holds internal state that's
not mutated during inference), so capturing it in a detached task is safe.
The `emotionControl`, `synthesisOptions`, and `URL` types are all `Sendable`.

**Lesson:** Any function that does GPU work — even if marked `async` — must be
isolated from the main actor. The `async` keyword in MLX means "suspend point
for cooperative scheduling," not "truly asynchronous GPU offload."

---

## 6. Structured Logging Is Critical for Non-Crashable Failures

**Symptom:** The app "crashed" but the log file just… stopped. No error,
no backtrace, no crash report.

This is the signature of a **SIGKILL** or **abort()** — the process is
terminated externally or self-kills without generating a crash log. Common
causes:
- OS memory pressure kills the process
- `abort()` called inside a C library (Metal driver, MLX runtime)
- Watchdog timeout (main thread blocked too long)

**Diagnosis approach:**

1. **Synchronous logging (`fsync`)** — Don't rely on async log queues that
   get lost when killed. Write critical entries synchronously and flush
   to disk:

   ```swift
   func syncLog(_ message: String) {
       queue.sync {
           fileHandle?.write(data)
           fileHandle?.synchronizeFile()  // flush to disk
       }
   }
   ```

2. **Memory tracking** — Log RSS before and after each heavy operation
   using `task_info(MACH_TASK_BASIC_INFO)`. This lets you correlate
   memory growth with crashes.

3. **Granular checkpoints** — Place sync logs **between every sub-step**
   of the pipeline, not just at the boundaries:

   ```
   ✓ Audio file opened
   ✓ Text tokenized
   ✓ Runtime loaded
   ✗ Reference conditioning…  ← crash point isolated to this step
   ```

4. **Flush before danger** — Call `FlushLogs()` immediately before any
   operation known to crash, so async entries from earlier steps are
   guaranteed to be on disk.

**Lesson:** When debugging silent crashes, the logging infrastructure
itself must be crash-resilient. Async loggers can lose the most important
log entries — the ones right before the crash.

---

## 7. Load Model from Local Bundle, Not from Network

**Symptom:** `fromPretrained()` failed with `"Download failed: The request
timed out"` even though the model files were already on disk.

**Root cause:** `fromPretrained()` calls `HuggingFaceDownloader.download()`
which validates the HF hub cache before skipping the download. If the cache
isn't in the exact expected format, it tries the network anyway — and on a
CI machine with no connectivity, it fails.

**Fix:** Use `fromBundle()` to load directly from a known local path:

```swift
let bundleDir = URL(filePath: cachePath)
let model = try await IndexTTS2TTSModel.fromBundle(bundleDir)
```

This skips the network entirely, validates the bundle files locally, and
loads in milliseconds (vs. 5-7 seconds for `fromPretrained` even when
cache hits).

**Lesson:** For CI, smoke tests, and offline-first UX, prefer `fromBundle()`
over `fromPretrained()`. The latter is convenient for one-click setup but
adds a fragile network dependency.

---

## 8. Long Reference Audio Uses More Memory Than Expected

**Observation:** Processing a 29-second stereo 44.1 kHz WAV (5.1 MB on disk)
through the full IndexTTS2 pipeline (w2v-BERT → MaskGCT → CAMPPlus → S2Mel)
pushed process RSS from 26 MB to 475 MB — an increase of **449 MB**.

The pipeline:
1. Resamples to 16 kHz mono (for w2v-BERT and CAMPPlus) — smaller
2. Resamples to 22.05 kHz mono (for S2Mel prompt mel) — larger
3. Runs full MLX graphs for each auxiliary model simultaneously

IndexTTS2 clips reference audio to 15 seconds internally
(`maxSamples = sampleRate * 15`), so audio longer than 15 seconds is
truncated.

**Numbers from the smoke test:**
| Metric | Value |
|--------|-------|
| RSS at rest | 26 MB |
| RSS after model load | 26 MB (lazy, weights on GPU) |
| RSS after synthesis | 475 MB |
| Peak GPU memory (weights) | ~4.8 GB |
| Total process memory | ~5.3 GB |

On an 8 GB Mac, this risks OOM if other apps are open. On 16 GB or higher,
it's comfortable but still significant.

**Lesson:** Check available memory before synthesis. For production:
- Use a shorter reference clip (3-10 seconds is ideal)
- Warn the user if free memory is below a threshold
- Consider quantized model variants (INT8 instead of FP16) for memory-constrained devices

---

## 9. Don't Overwrite Binaries with Asset Files

**Symptom:** After running `cp metallib .build/debug/IndexTTS2Demo`, the
binary became a `MetalLib executable` instead of a `Mach-O executable`.
SPM silently relinked, but the damage was confusing.

**Lesson:** In SPM, executables and assets share the same `.build/debug/`
flat directory. The executable target name IS the binary filename. Never
copy a file to a path that matches an executable target name — use a
distinct filename or a subdirectory.

Correct approach:
```bash
# ✓ Good — distinct filename
cp mlx.metallib .build/debug/mlx.metallib

# ✗ Bad — overwrites the binary
cp mlx.metallib .build/debug/IndexTTS2Demo
```

---

## 10. Build Everything Into the Install Script

The `install.command` script must handle:

1. **Swift build** — compile the app
2. **Metallib build** — compile Metal shaders (or apps crash silently)
3. **Bundle creation** — `.app` with Info.plist, entitlements
4. **Asset copying** — `mlx.metallib` must go into `Contents/MacOS/`
5. **Installation** — copy to `~/Applications/`

A single missing step (like forgetting to copy the metallib) causes a
production crash that produces no error message.

---

## Quick Reference: IndexTTS2 Pipeline

```
User text: "Hello world"
    │
    ├─→ Tokenizer (SentencePiece Unigram BPE)
    │     └─ Required: bpe.model, uppercased text, ≤ 2048 scalars
    │
    ├─→ Reference conditioning
    │     ├─ Audio → 16 kHz mono (clamped to 15s)
    │     ├─ w2v-BERT 2.0  →  semantic hidden states (layer 17)
    │     ├─ MaskGCT       →  quantize semantic features
    │     ├─ CAMPPlus      →  192-d style embedding
    │     └─ S2Mel         →  prompt mel spectrogram (22.05 kHz)
    │
    ├─→ Semantic GPT
    │     └─ Auto-regressive semantic code generation (1,500 tokens max)
    │
    ├─→ S2Mel flow
    │     └─ Conditioned mel spectrogram generation (15 CFM steps)
    │
    └─→ BigVGAN vocoder
          └─ 80-band mel → waveform (22.05 kHz mono Float32)
```

## File Layout Reference

```
IndexTTS2Demo/
├── install.command          # One-click build, metallib, and install
├── Package.swift            # SPM manifest (2 executables)
├── LESSONS.md               # This file
├── Sources/
│   ├── IndexTTS2Demo/       # Main macOS SwiftUI app
│   │   ├── IndexTTS2DemoApp.swift
│   │   ├── ContentView.swift       # Synthesize + Logs + About tabs
│   │   ├── TTSViewModel.swift      # Model loading, synthesis, caching
│   │   ├── AudioPlaybackManager.swift
│   │   └── AppLogger.swift         # Rolling file logger + synchronous logging
│   └── SmokeTest/           # Standalone CLI smoke test
│       └── main.swift
├── Tests/
│   └── IndexTTS2DemoTests/
└── .build/
    ├── debug/
    │   ├── IndexTTS2Demo    # Mach-O binary (65 MB)
    │   ├── SmokeTest        # Mach-O binary (64 MB)
    │   └── mlx.metallib     # Metal shader library (107 MB)
    └── checkouts/
        ├── speech-swift/    # AI speech models for Apple Silicon
        └── mlx-swift/       # MLX GPU framework (33 Metal shaders)
```
