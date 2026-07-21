import SwiftUI
import UniformTypeIdentifiers

struct IndexTTS2Tab: View {
    @Bindable var vm: IndexTTS2ViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                modelSection
                if vm.isModelLoaded {
                    referenceAudioSection
                    textInputSection
                    emotionSection
                    settingsSection
                    synthesizeSection
                    resultsSection
                    errorBanner
                }
            }
            .padding()
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("IndexTTS2 Voice Cloning").font(.title2).fontWeight(.bold)
            Text("Zero-shot voice cloning with reference audio — MLX on Apple Silicon")
                .font(.subheadline).foregroundStyle(.secondary)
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
                    ProgressView(value: 0.5).progressViewStyle(.linear)
                    Text(vm.loadingStatus).font(.caption).foregroundStyle(.secondary)
                }
                if !vm.isModelLoaded {
                    Button(action: { Task { await vm.loadModel() } }) {
                        Text(vm.isLoadingModel ? "Loading..." : "Load Model")
                    }
                    .buttonStyle(.borderedProminent).disabled(vm.isLoadingModel)
                    .help("Downloads ~3.5 GB on first run")
                }
                if let error = vm.errorMessage, !vm.isModelLoaded {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            Text(error).font(.caption).foregroundStyle(.red)
                        }
                        HStack(spacing: 12) {
                            Button("Retry") { Task { await vm.loadModel() } }.buttonStyle(.bordered)
                            Button("Clear Cache & Retry") {
                                vm.clearCache()
                                Task { await vm.loadModel() }
                            }
                            .buttonStyle(.bordered).foregroundStyle(.red)
                        }
                    }
                    .padding(8).background(Color.red.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                if vm.loadingStatus.hasPrefix("Loaded") {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(vm.loadingStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.padding(8)
        }
    }

    private var referenceAudioSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Reference Audio", systemImage: "waveform").font(.headline)
                Text("Select a short WAV/MP3 sample (2-15s) of the voice to clone.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Image(systemName: "doc.audiovisual").foregroundStyle(.secondary)
                    Text(vm.referenceAudioLabel).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Browse...") { selectReferenceAudio() }.buttonStyle(.bordered)
                }
                .padding(8).background(Color.gray.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 6))
                .onDrop(of: [.audio, .fileURL, .wav], isTargeted: nil) { providers in
                    handleDrop(providers: providers)
                }
            }.padding(8)
        }
    }

    private var textInputSection: some View {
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

    private var emotionSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Emotion", systemImage: "face.smiling").font(.headline)
                Picker("Emotion", selection: $vm.selectedEmotion) {
                    ForEach(IndexTTS2ViewModel.EmotionOption.allCases) { e in
                        Text(e.displayName).tag(e)
                    }
                }
                .pickerStyle(.menu).frame(width: 220)
                if vm.selectedEmotion != .none {
                    VStack(alignment: .leading) {
                        Text("Weight: \(vm.emotionWeight, format: .number.precision(.fractionLength(2)))").font(.caption)
                        Slider(value: $vm.emotionWeight, in: 0...1, step: 0.05)
                    }
                }
            }.padding(8)
        }
    }

    private var settingsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Settings", systemImage: "slider.horizontal.3").font(.headline)
                VStack(alignment: .leading) {
                    Text("Speaking Rate: \(vm.speakingRate, format: .number.precision(.fractionLength(2)))").font(.caption)
                    Slider(value: $vm.speakingRate, in: 0.5...1.5, step: 0.05)
                }
                Toggle("Compress long pauses", isOn: $vm.enablePauseCompression)
                if vm.enablePauseCompression {
                    VStack(alignment: .leading) {
                        Text("Max Pause: \(vm.maxPauseDuration, format: .number.precision(.fractionLength(1)))s").font(.caption)
                        Slider(value: $vm.maxPauseDuration, in: 0.05...2.0, step: 0.05)
                    }.padding(.leading, 20)
                }
            }.padding(8)
        }
    }

    private var synthesizeSection: some View {
        VStack(spacing: 12) {
            if vm.isSynthesizing {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(vm.synthesisStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 16) {
                Button(action: { Task { await vm.synthesize() } }) {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("Synthesize & Play")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(vm.isSynthesizing || vm.referenceAudioURL == nil)
                if vm.playbackManager.isActive {
                    Button(action: { vm.playbackManager.stop() }) {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                }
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
        if let error = vm.errorMessage {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(error).font(.caption).foregroundStyle(.red)
            }
            .padding(8).background(Color.red.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private func selectReferenceAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .mp3, .mpeg4Audio, .aiff, .audio]
        panel.allowsMultipleSelection = false
        panel.message = "Select reference audio (2-15s) for voice cloning"
        panel.begin { response in
            if response == .OK, let url = panel.url { vm.referenceAudioURL = url }
        }
    }

    private func saveAudio() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = "indextts2-output.wav"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                do { try vm.saveAudio(to: url) }
                catch { vm.errorMessage = "Save failed: \(error.localizedDescription)" }
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            if let data = item as? Data,
               let url = URL(dataRepresentation: data, relativeTo: nil) {
                DispatchQueue.main.async { vm.referenceAudioURL = url }
            }
        }
        return true
    }
}
