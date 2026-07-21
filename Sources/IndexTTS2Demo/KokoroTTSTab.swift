import SwiftUI

struct KokoroTTSTab: View {
    @Bindable var vm: KokoroTTSViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kokoro TTS").font(.title2).fontWeight(.bold)
                    Text("Lightweight CoreML TTS with 54 built-in voices — no reference audio needed")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                modelSection
                if vm.isModelLoaded {
                    voiceSection
                    textSection
                    settingsSection
                    synthesizeSection
                    resultsSection
                    errorBanner
                }
            }.padding()
        }
    }

    private var modelSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Model", systemImage: "cpu").font(.headline)
                    Spacer()
                    if vm.isModelLoaded {
                        Label("Loaded", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                if vm.isLoadingModel {
                    ProgressView().progressViewStyle(.linear)
                    Text(vm.loadingStatus).font(.caption).foregroundStyle(.secondary)
                }
                if !vm.isModelLoaded {
                    Button(action: { Task { await vm.loadModel() } }) {
                        Text(vm.isLoadingModel ? "Loading..." : "Load Kokoro Model")
                    }
                    .buttonStyle(.borderedProminent).disabled(vm.isLoadingModel)
                    .help("Downloads ~300 MB — CoreML, runs on Neural Engine")
                }
                if let err = vm.errorMessage, !vm.isModelLoaded {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                    .padding(8).background(Color.red.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }.padding(8)
        }
    }

    private var voiceSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Voice", systemImage: "person.wave.2").font(.headline)
                if vm.availableVoices.isEmpty {
                    Text("Loading voices...").font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Voice", selection: $vm.selectedVoice) {
                        ForEach(vm.availableVoices, id: \.self) { v in Text(v).tag(v) }
                    }.pickerStyle(.menu).frame(width: 280)
                }
            }.padding(8)
        }
    }

    private var textSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Text", systemImage: "text.quote").font(.headline)
                TextEditor(text: $vm.text).font(.body).frame(minHeight: 80)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(vm.exampleTexts, id: \.self) { ex in
                            Button(ex.prefix(40) + "...") { vm.text = ex }
                                .buttonStyle(.bordered).font(.caption)
                        }
                    }
                }
            }.padding(8)
        }
    }

    private var settingsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Settings", systemImage: "slider.horizontal.3").font(.headline)
                Picker("Language", selection: $vm.language) {
                    ForEach(vm.languages, id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.menu).frame(width: 120)
                VStack(alignment: .leading) {
                    Text("Speed: \(vm.speed, format: .number.precision(.fractionLength(2)))").font(.caption)
                    Slider(value: $vm.speed, in: 0.5...2.0, step: 0.1)
                }
            }.padding(8)
        }
    }

    private var synthesizeSection: some View {
        VStack(spacing: 12) {
            if vm.isSynthesizing {
                ProgressView()
                Text(vm.synthesisStatus).font(.caption).foregroundStyle(.secondary)
            }
            Button(action: { Task { await vm.synthesize() } }) {
                HStack {
                    Image(systemName: "play.fill")
                    Text("Synthesize & Play")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large).disabled(vm.isSynthesizing)
            if vm.playbackManager.isActive {
                Button(action: { vm.playbackManager.stop() }) {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
        }
    }

    private var resultsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                if !vm.synthesisStatus.isEmpty {
                    Label("Result", systemImage: "checkmark.circle").font(.headline)
                    Text(vm.synthesisStatus).font(.caption).foregroundStyle(.secondary)
                }
                if !vm.generatedSamples.isEmpty {
                    HStack(spacing: 12) {
                        Button("Save as WAV...") { saveAudio() }.buttonStyle(.bordered)
                        Button("Play Again") {
                            try? vm.playbackManager.play(
                                samples: vm.generatedSamples,
                                sampleRate: vm.generatedSampleRate)
                        }
                        .buttonStyle(.bordered).disabled(vm.playbackManager.isActive)
                    }
                }
            }.padding(8)
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let err = vm.errorMessage {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(err).font(.caption).foregroundStyle(.red)
            }
            .padding(8).background(Color.red.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func saveAudio() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]; panel.nameFieldStringValue = "kokoro-output.wav"
        panel.begin { r in if r == .OK, let u = panel.url { try? vm.saveAudio(to: u) } }
    }
}
