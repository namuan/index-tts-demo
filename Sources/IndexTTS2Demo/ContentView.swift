import SwiftUI

struct ContentView: View {
    @State private var indexttsVM = IndexTTS2ViewModel()
    @State private var kokoroVM = KokoroTTSViewModel()
    @State private var f5VM = F5TTSViewModel()
    @State private var cosyVoiceVM = CosyVoiceTTSViewModel()

    var body: some View {
        TabView {
            IndexTTS2Tab(vm: indexttsVM)
                .tabItem { Label("IndexTTS2", systemImage: "waveform.circle.fill") }

            KokoroTTSTab(vm: kokoroVM)
                .tabItem { Label("Kokoro", systemImage: "person.wave.2.fill") }

            F5TTSTab(vm: f5VM)
                .tabItem { Label("F5-TTS", systemImage: "flowchart.fill") }

            CosyVoiceTTSTab(vm: cosyVoiceVM)
                .tabItem { Label("CosyVoice", systemImage: "bubble.left.and.bubble.right.fill") }

            LogsView()
                .tabItem { Label("Logs", systemImage: "doc.text.magnifyingglass") }

            AboutView()
                .tabItem { Label("About", systemImage: "info.circle.fill") }
        }
        #if os(macOS)
        .frame(minWidth: 850, minHeight: 650)
        #endif
    }
}

// MARK: - About Tab

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("About IndexTTS2 Demo").font(.largeTitle).fontWeight(.bold)

                VStack(alignment: .leading, spacing: 12) {
                    Label("Models", systemImage: "cpu").font(.headline)
                    Text("This app demonstrates four TTS models from the speech-swift library, all running locally on Apple Silicon:")
                    VStack(alignment: .leading, spacing: 6) {
                        Text("• **IndexTTS2** — Zero-shot voice cloning, MLX GPU")
                        Text("• **Kokoro** — 82M params, 54 built-in voices, CoreML Neural Engine")
                        Text("• **F5-TTS** — Flow matching zero-shot cloning, MLX GPU")
                        Text("• **CosyVoice** — LLM + Flow + HiFiGAN pipeline, voice cloning + instruction, MLX GPU")
                    }.font(.body)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Label("Requirements", systemImage: "macbook.gen1").font(.headline)
                    Text("• macOS 15+ (Sequoia)").font(.body)
                    Text("• Apple Silicon (M1/M2/M3/M4)").font(.body)
                    Text("• Xcode 16+ with Metal toolchain").font(.body)
                    Text("• ~15 GB free disk for all models").font(.body)
                    Text("• ~8 GB RAM recommended for inference").font(.body)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Label("Links", systemImage: "link").font(.headline)
                    Text("• Speech-Swift: github.com/soniqo/speech-swift").font(.body)
                    Text("• IndexTTS2: github.com/IndexTeam/IndexTTS-2").font(.body)
                    Text("• Kokoro: huggingface.co/aufklarer/Kokoro-82M-CoreML").font(.body)
                    Text("• F5-TTS: github.com/SWivid/F5-TTS").font(.body)
                    Text("• CosyVoice: github.com/FunAudioLLM/CosyVoice").font(.body)
                }

                Spacer()
            }.padding()
        }
    }
}

// MARK: - Logs Tab

struct LogsView: View {
    @State private var logLines: [String] = []
    @State private var autoRefresh = true
    @State private var searchText = ""
    @State private var selectedLevel: LogLevelFilter = .all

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
            HStack {
                Text("Application Logs").font(.headline)
                Spacer()
                Picker("Level", selection: $selectedLevel) {
                    ForEach(LogLevelFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(width: 280)
                Spacer()
                Toggle("Auto-refresh", isOn: $autoRefresh).toggleStyle(.checkbox).font(.caption)
                Button("Refresh") { refreshLogs() }.buttonStyle(.bordered).font(.caption)
                Button("Open Log Folder") { openLogFolder() }.buttonStyle(.bordered).font(.caption)
            }.padding(8).background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
            Divider()

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter logs...", text: $searchText).textFieldStyle(.plain).font(.caption)
                if !searchText.isEmpty { Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain) }
            }.padding(.horizontal, 8).padding(.vertical, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(filteredLogs.enumerated()), id: \.offset) { _, line in
                            LogLineView(line: line).id(line)
                        }
                    }.font(.system(.caption, design: .monospaced))
                }
            }
        }
        .onAppear { refreshLogs() }
        .onReceive(refreshTimer) { _ in if autoRefresh { refreshLogs() } }
    }

    private var filteredLogs: [String] {
        var lines = logLines
        if selectedLevel != .all { lines = lines.filter { $0.contains("[\(selectedLevel.rawValue)]") } }
        if !searchText.isEmpty { lines = lines.filter { $0.localizedCaseInsensitiveContains(searchText) } }
        return lines
    }

    private func refreshLogs() { logLines = AppLogger.shared.recentLines(500) }

    private func openLogFolder() {
        NSWorkspace.shared.open(FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs/IndexTTS2Demo"))
    }
}

struct LogLineView: View {
    let line: String
    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(levelColor).frame(width: 3)
            Text(line).textSelection(.enabled).padding(.horizontal, 6).padding(.vertical, 1).foregroundStyle(levelColor)
            Spacer(minLength: 0)
        }.background(levelColor.opacity(0.05))
    }
    private var levelTag: String {
        if let start = line.range(of: "["), let end = line.range(of: "]", range: start.upperBound..<line.endIndex) { return String(line[start.upperBound..<end.lowerBound]) }
        return "INFO"
    }
    private var levelColor: Color {
        switch levelTag { case "ERROR": return .red; case "WARN": return .orange; case "DEBUG": return .secondary; default: return .primary }
    }
}
