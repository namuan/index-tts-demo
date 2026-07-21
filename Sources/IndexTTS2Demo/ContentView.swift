import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var vm = TTSViewModel()

    var body: some View {
        TabView {
            SynthesizeView(vm: vm)
                .tabItem {
                    Label("Synthesize", systemImage: "speaker.wave.2.fill")
                }

            LogsView()
                .tabItem {
                    Label("Logs", systemImage: "doc.text.magnifyingglass")
                }

            AboutView()
                .tabItem {
                    Label("About", systemImage: "info.circle.fill")
                }
        }
        #if os(macOS)
        .frame(minWidth: 700, minHeight: 600)
        #endif
    }
}

// MARK: - Synthesize Tab

struct SynthesizeView: View {
    @Bindable var vm: TTSViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                headerSection

                // Model loading
                modelSection

                if vm.isModelLoaded {
                    // Reference audio
                    referenceAudioSection

                    // Text input
                    textInputSection

                    // Emotion control
                    emotionSection

                    // Synthesis settings
                    settingsSection

                    // Synthesize button
                    synthesizeSection

                    // Results
                    resultsSection

                    // Error
                    errorSection
                }
            }
            .padding()
        }
        #if os(macOS)
        .frame(minWidth: 640, minHeight: 600)
        #endif
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("IndexTTS2 Voice Cloning Demo")
                .font(.largeTitle)
                .fontWeight(.bold)

            Text("Zero-shot voice cloning with Apple Silicon MLX")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Model

    private var modelSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Model", systemImage: "cpu")
                        .font(.headline)
                    Spacer()
                    if vm.isModelLoaded {
                        Label("Loaded", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                if vm.isLoadingModel {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: 0.5)
                            .progressViewStyle(.linear)
                        Text(vm.loadingStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if !vm.isModelLoaded {
                    Button(vm.isLoadingModel ? "Loading..." : "Load IndexTTS2 Model") {
                        Task { await vm.loadModel() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isLoadingModel)
                    .help("Downloads the IndexTTS2 model bundle (~3.5 GB) on first run")

                    if vm.isLoadingModel {
                        Text("Downloading model files from HuggingFace (~3.5 GB total).\nProgress updates only after each file completes — large files (gpt.safetensors ~1 GB) may appear stuck for several minutes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Error + cache reset
                if let error = vm.errorMessage, !vm.isModelLoaded {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }

                        HStack(spacing: 12) {
                            Button("Retry Load") {
                                Task { await vm.loadModel() }
                            }
                            .buttonStyle(.bordered)

                            Button("Clear Cache & Retry") {
                                vm.clearCache()
                                Task { await vm.loadModel() }
                            }
                            .buttonStyle(.bordered)
                            .foregroundStyle(.red)
                            .help("Deletes all partially-downloaded files and starts fresh")
                        }
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                if vm.loadingStatus.hasPrefix("Model loaded") {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(vm.loadingStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Reference Audio

    private var referenceAudioSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Reference Audio", systemImage: "waveform")
                    .font(.headline)

                Text("Select a short WAV or MP3 audio sample (2-15 seconds) of the voice you want to clone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Image(systemName: "doc.audiovisual")
                        .foregroundStyle(.secondary)
                    Text(vm.referenceAudioLabel)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Browse...") {
                        selectReferenceAudio()
                    }
                    .buttonStyle(.bordered)
                }
                .padding(8)
                .background(Color.gray.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .onDrop(of: [.audio, .fileURL, .wav], isTargeted: nil) { providers in
                    handleDrop(providers: providers)
                }
            }
            .padding(8)
        }
    }

    // MARK: - Text Input

    private var textInputSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Text to Synthesize", systemImage: "text.quote")
                    .font(.headline)

                TextEditor(text: $vm.text)
                    .font(.body)
                    .frame(minHeight: 80)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.3))
                    )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(vm.exampleTexts, id: \.self) { example in
                            Button(example.prefix(40) + "...") {
                                vm.text = example
                            }
                            .buttonStyle(.bordered)
                            .font(.caption)
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Emotion

    private var emotionSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Emotion Control", systemImage: "face.smiling")
                    .font(.headline)

                Picker("Emotion", selection: $vm.selectedEmotion) {
                    ForEach(TTSViewModel.EmotionOption.allCases) { emotion in
                        Text(emotion.displayName).tag(emotion)
                    }
                }
                #if os(macOS)
                .pickerStyle(.menu)
                .frame(width: 220)
                #else
                .pickerStyle(.menu)
                #endif

                if vm.selectedEmotion != .none {
                    VStack(alignment: .leading) {
                        Text("Emotion Weight: \(vm.emotionWeight, format: .number.precision(.fractionLength(2)))")
                            .font(.caption)
                        Slider(value: $vm.emotionWeight, in: 0...1, step: 0.05)
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Settings

    private var settingsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Synthesis Settings", systemImage: "slider.horizontal.3")
                    .font(.headline)

                VStack(alignment: .leading) {
                    Text("Speaking Rate: \(vm.speakingRate, format: .number.precision(.fractionLength(2)))")
                        .font(.caption)
                    Slider(value: $vm.speakingRate, in: 0.5...1.5, step: 0.05)
                }

                Toggle("Compress long pauses", isOn: $vm.enablePauseCompression)

                if vm.enablePauseCompression {
                    VStack(alignment: .leading) {
                        Text("Max Pause Duration: \(vm.maxPauseDuration, format: .number.precision(.fractionLength(1)))s")
                            .font(.caption)
                        Slider(value: $vm.maxPauseDuration, in: 0.05...2.0, step: 0.05)
                    }
                    .padding(.leading, 20)
                }
            }
            .padding(8)
        }
    }

    // MARK: - Synthesize

    private var synthesizeSection: some View {
        VStack(spacing: 12) {
            if vm.isSynthesizing {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(vm.synthesisStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(vm.isSynthesizing || vm.referenceAudioURL == nil)

                if vm.playbackManager.isActive {
                    Button(action: { vm.playbackManager.stop() }) {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
    }

    // MARK: - Results

    private var resultsSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                if !vm.synthesisStatus.isEmpty {
                    Label("Result", systemImage: "checkmark.circle")
                        .font(.headline)
                    Text(vm.synthesisStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !vm.generatedSamples.isEmpty {
                    HStack(spacing: 12) {
                        Button("Save as WAV...") {
                            saveAudioFile()
                        }
                        .buttonStyle(.bordered)

                        Button("Play Again") {
                            try? vm.playbackManager.play(
                                samples: vm.generatedSamples,
                                sampleRate: vm.generatedSampleRate)
                        }
                        .buttonStyle(.bordered)
                        .disabled(vm.playbackManager.isActive)
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Error

    private var errorSection: some View {
        Group {
            if let error = vm.errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .padding(8)
                .background(Color.red.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - File access

    private func selectReferenceAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.wav, .mp3, .mpeg4Audio, .aiff, .audio]
        panel.allowsMultipleSelection = false
        panel.message = "Select a reference audio sample (2-15s) for voice cloning"

        panel.begin { response in
            if response == .OK, let url = panel.url {
                vm.referenceAudioURL = url
            }
        }
    }

    private func saveAudioFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = "synthesized-speech.wav"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                do {
                    try vm.saveAudio(to: url)
                } catch {
                    vm.errorMessage = "Save failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            if let data = item as? Data,
               let url = URL(dataRepresentation: data, relativeTo: nil) {
                DispatchQueue.main.async {
                    vm.referenceAudioURL = url
                }
            }
        }
        return true
    }
}

// MARK: - About Tab

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("About IndexTTS2 Demo")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                VStack(alignment: .leading, spacing: 12) {
                    Label("What is IndexTTS2?", systemImage: "questionmark.circle")
                        .font(.headline)
                    Text("IndexTTS2 is a zero-shot voice cloning TTS model from IndexTeam/IndexTTS-2. This Swift/MLX port runs entirely on Apple Silicon — no cloud, no API keys.")
                        .font(.body)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Label("How to Use", systemImage: "list.bullet")
                        .font(.headline)
                    Text("1. Load the model (downloads ~3.5 GB on first run)")
                    Text("2. Select a reference audio file (WAV/MP3, 2-15 seconds)")
                    Text("3. Enter text or choose an example")
                    Text("4. Optionally adjust emotion and speaking rate")
                    Text("5. Click Synthesize & Play")
                }
                .font(.body)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Requirements", systemImage: "macbook.gen1")
                        .font(.headline)
                    Text("• macOS 15+ (Sequoia)")
                    Text("• Apple Silicon (M1/M2/M3/M4)")
                    Text("• Xcode 16+ with Metal toolchain")
                    Text("• ~5 GB free disk for model + aux models")
                    Text("• ~6 GB RAM for inference")
                }
                .font(.body)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Reference Audio Tips", systemImage: "waveform.path")
                        .font(.headline)
                    Text("• Use a clean recording with minimal background noise")
                    Text("• 2-15 seconds is ideal — longer clips are truncated")
                    Text("• The voice should be clear and consistent")
                    Text("• WAV format at 16-48 kHz works best")
                }
                .font(.body)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Model Details", systemImage: "info.circle")
                        .font(.headline)
                    Text("• Backend: MLX (Apple GPU)")
                    Text("• Parameters: 1.5B-class")
                    Text("• Sample rate: 22.05 kHz output")
                    Text("• Pipeline: Reference conditioning → Semantic GPT → S2Mel flow → BigVGAN vocoder")
                    Text("• Languages: English & Chinese")
                }
                .font(.body)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Links", systemImage: "link")
                        .font(.headline)
                    Text("• Speech-Swift: github.com/soniqo/speech-swift")
                    Text("• IndexTTS2: github.com/IndexTeam/IndexTTS-2")
                    Text("• Model bundle: huggingface.co/aufklarer/IndexTTS2-MLX-fp16")
                }
                .font(.body)

                Spacer()
            }
            .padding()
        }
    }
}

// MARK: - Logs Tab

struct LogsView: View {
    @State private var logLines: [String] = []
    @State private var autoRefresh = true
    @State private var searchText = ""
    @State private var selectedLevel: LogLevelFilter = .all
    @State private var scrollProxy: ScrollViewProxy?

    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    enum LogLevelFilter: String, CaseIterable {
        case all = "All"
        case info = "INFO"
        case warn = "WARN"
        case error = "ERROR"
        case debug = "DEBUG"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Text("Application Logs")
                    .font(.headline)
                Spacer()

                Picker("Level", selection: $selectedLevel) {
                    ForEach(LogLevelFilter.allCases, id: \.self) { level in
                        Text(level.rawValue).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)

                Spacer()

                Toggle("Auto-refresh", isOn: $autoRefresh)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Button("Refresh") {
                    refreshLogs()
                }
                .buttonStyle(.bordered)
                .font(.caption)

                Button("Open Log Folder") {
                    openLogFolder()
                }
                .buttonStyle(.bordered)
                .font(.caption)
            }
            .padding(8)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // Search bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter logs…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            // Log lines
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(filteredLogs.enumerated()), id: \.offset) { _, line in
                            LogLineView(line: line)
                                .id(line)
                        }
                    }
                    .font(.system(.caption, design: .monospaced))
                }
                .onChange(of: filteredLogs.count) { _, _ in
                    if autoRefresh, let last = filteredLogs.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
        .onAppear { refreshLogs() }
        .onReceive(refreshTimer) { _ in
            if autoRefresh { refreshLogs() }
        }
    }

    private var filteredLogs: [String] {
        var lines = logLines

        // Filter by level
        if selectedLevel != .all {
            lines = lines.filter { line in
                let levelTag = "[\(selectedLevel.rawValue)]"
                return line.contains(levelTag)
            }
        }

        // Filter by search text
        if !searchText.isEmpty {
            lines = lines.filter { $0.localizedCaseInsensitiveContains(searchText) }
        }

        return lines
    }

    private func refreshLogs() {
        logLines = AppLogger.shared.recentLines(500)
    }

    private func openLogFolder() {
        let logDir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs/IndexTTS2Demo")
        NSWorkspace.shared.open(logDir)
    }
}

struct LogLineView: View {
    let line: String

    var body: some View {
        HStack(spacing: 0) {
            // Color coding by level
            Rectangle()
                .fill(levelColor)
                .frame(width: 3)

            Text(displayText)
                .textSelection(.enabled)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .foregroundStyle(levelColor)

            Spacer(minLength: 0)
        }
        .background(levelColor.opacity(0.05))
    }

    /// Extract the level tag like [INFO], [ERROR], etc.
    private var levelTag: String {
        if let start = line.range(of: "["),
           let end = line.range(of: "]", range: start.upperBound..<line.endIndex) {
            return String(line[start.upperBound..<end.lowerBound])
        }
        return "INFO"
    }

    private var levelColor: Color {
        switch levelTag {
        case "ERROR": return .red
        case "WARN":  return .orange
        case "DEBUG": return .secondary
        case "INFO":  return .primary
        default:      return .primary
        }
    }

    /// Strips the leading timestamp+level for a cleaner display (but we keep it
    /// all — the user can tap to select the full line).
    private var displayText: String {
        line
    }
}
