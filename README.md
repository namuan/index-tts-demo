# IndexTTS2 Demo

A macOS SwiftUI application demonstrating zero-shot voice cloning with
[IndexTTS2](https://github.com/IndexTeam/IndexTTS-2) on Apple Silicon,
powered by [speech-swift](https://github.com/soniqo/speech-swift) and MLX.

Record or select a short voice sample, type text, and generate natural
speech in the cloned voice — **no cloud, no API keys, everything runs
locally on your Mac.**

## Features

- **Zero-shot voice cloning** — clone any voice from a 2–15 second reference sample
- **Emotion control** — 9 emotion presets (happy, sad, angry, calm, surprised, afraid, disgusted, melancholic, excited) with adjustable weight
- **Speaking rate** — adjustable from 0.5× to 1.5×
- **Pause compression** — automatically shorten long silences in generated speech
- **Drag-and-drop** reference audio files or browse via Finder
- **Save to WAV** — export synthesized audio
- **Rolling file logger** — debug with `~/Library/Logs/IndexTTS2Demo/app.log`
- **In-app log viewer** — filter by level, search, and auto-refresh
- **One-click install** — `install.command` builds the app, compiles Metal shaders,
  bundles into `.app`, and installs to `~/Applications/`

## Screenshots

| Synthesize | Logs |
|-----------|------|
| Text input, emotion picker, rate slider, playback | Color-coded log viewer with search and level filters |

## Requirements

- **macOS 15+** (Sequoia)
- **Apple Silicon** (M1 / M2 / M3 / M4)
- **Xcode 16+** (or Command Line Tools for CLI builds)
- **~6 GB RAM** available during inference
- **~5 GB disk** for model weights (downloaded once, cached)

## Quick Start

```bash
# Clone and install
git clone https://github.com/namuan/index-tts-demo.git
cd index-tts-demo
chmod +x install.command
./install.command
```

The installer:
1. Builds the Swift app (release)
2. Compiles MLX Metal shaders (107 MB)
3. Creates a proper `.app` bundle
4. Installs to `~/Applications/IndexTTS2Demo.app`
5. Launches the app

## Usage

1. **Load Model** — click "Load IndexTTS2 Model" (downloads ~3.5 GB on first run, cached for subsequent runs)
2. **Select Reference Audio** — drag a WAV/MP3 voice sample (2–15 seconds) into the drop zone, or click "Browse" to pick a file
3. **Enter Text** — type or choose a preset sentence
4. **Optionally Adjust Settings** — emotion, speaking rate, pause compression
5. **Synthesize & Play** — click the button and hear the result
6. **Save as WAV** — export to file

### Reference Audio Tips

- Use a clean recording with minimal background noise
- 3–10 seconds is ideal (longer clips are truncated to 15 seconds)
- Speak clearly and consistently — the model captures your timbre and style
- WAV format at 16–48 kHz works best; MP3 and M4A are also supported

## Architecture

```
IndexTTS2Demo/
├── install.command        # One-click build + metallib + .app bundle + install
├── Package.swift          # SPM manifest with speech-swift dependency
├── Sources/
│   ├── IndexTTS2Demo/     # macOS SwiftUI app
│   │   ├── IndexTTS2DemoApp.swift     # @main entry point
│   │   ├── ContentView.swift          # Synthesize + Logs + About tabs
│   │   ├── TTSViewModel.swift         # Model loading, synthesis, caching
│   │   ├── AudioPlaybackManager.swift # AVAudioEngine playback
│   │   └── AppLogger.swift            # Rolling file logger + sync logging
│   └── SmokeTest/         # CLI smoke test — validates the full pipeline
│       └── main.swift
└── Tests/
```

## Smoke Test

A standalone CLI target that exercises the full pipeline without a GUI:

```bash
swift run SmokeTest
```

Validates model loading, text tokenization, voice conditioning, semantic code
generation, S2Mel flow, BigVGAN vocoding, and WAV output — all from the
command line.

## Pipeline

```
Reference audio (WAV/MP3)
    │
    ├─→ w2v-BERT 2.0   →  semantic features
    ├─→ MaskGCT         →  quantize features
    ├─→ CAMPPlus        →  192-d style embedding
    └─→ S2Mel           →  prompt mel spectrogram

Input text
    │
    ├─→ SentencePiece BPE tokenizer
    └─→ Semantic GPT    →  auto-regressive code generation

Conditioned latent
    │
    ├─→ S2Mel CFM flow  →  80-band mel spectrogram
    └─→ BigVGAN         →  waveform (22.05 kHz mono)
```

## Credits

- [speech-swift](https://github.com/soniqo/speech-swift) — AI speech models for Apple Silicon
- [IndexTTS2](https://github.com/IndexTeam/IndexTTS-2) — zero-shot voice cloning model
- [MLX Swift](https://github.com/ml-explore/mlx-swift) — Apple Silicon GPU framework

## License

MIT — see [LICENSE](LICENSE) for details.
