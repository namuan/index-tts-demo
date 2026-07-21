import SwiftUI
import UniformTypeIdentifiers

struct CosyVoiceTTSTab: View {
    @Bindable var vm: CosyVoiceTTSViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CosyVoice TTS").font(.title2).fontWeight(.bold)
                    Text("LLM + Flow + HiFiGAN pipeline — voice cloning with instruction control")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                modelSection
                if vm.isModelLoaded {
                    referenceAudioSection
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
                        Text(vm.isLoadingModel ? "Loading..." : "Load CosyVoice Model")
                    }
                    .buttonStyle(.borderedProminent).disabled(vm.isLoadingModel)
                    .help("Downloads ~2 GB — MLX GPU")
                }
                if let e = vm.errorMessage, !vm.isModelLoaded {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        Text(e).font(.caption).foregroundStyle(.red)
                    }
                    .padding(8).background(Color.red.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }.padding(8)
        }
    }

    private var referenceAudioSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Reference Audio (optional)", systemImage: "waveform").font(.headline)
                Text("Voice cloning with instruction-based emotion/style control.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Image(systemName: "doc.audiovisual").foregroundStyle(.secondary)
                    Text(vm.referenceAudioLabel).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Browse...") { selectReferenceAudio() }.buttonStyle(.bordered)
                }
                .padding(8).background(Color.gray.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 6))
                TextField("Speaking instruction (e.g. 'speak calmly and warmly')", text: $vm.instruction)
                    .textFieldStyle(.roundedBorder).font(.caption)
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
        if let e = vm.errorMessage {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(e).font(.caption).foregroundStyle(.red)
            }
            .padding(8).background(Color.red.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func selectReferenceAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .mp3, .mpeg4Audio, .aiff, .audio]
        panel.allowsMultipleSelection = false
        panel.message = "Select reference audio (optional)"
        panel.begin { r in if r == .OK, let u = panel.url { vm.referenceAudioURL = u } }
    }

    private func saveAudio() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]; panel.nameFieldStringValue = "cosyvoice-output.wav"
        panel.begin { r in if r == .OK, let u = panel.url { try? vm.saveAudio(to: u) } }
    }
}
