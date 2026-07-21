import SwiftUI

@main
struct IndexTTS2DemoApp: App {
    init() {
        LogInfo("═══════════════════════════════════════════════")
        LogInfo("  IndexTTS2Demo launching")
        LogInfo("  macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        LogInfo("  Architecture: \(ProcessInfo.processInfo.machineHardwareName ?? "unknown")")
        LogInfo("  Process ID: \(ProcessInfo.processInfo.processIdentifier)")
        LogInfo("═══════════════════════════════════════════════")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    LogInfo("ContentView appeared — app is ready for interaction")
                }
        }
        #if os(macOS)
        .windowResizability(.contentSize)
        #endif
    }
}

extension ProcessInfo {
    /// Returns the machine hardware name (e.g. "arm64", "x86_64").
    var machineHardwareName: String? {
        var sysinfo = utsname()
        guard uname(&sysinfo) == 0 else { return nil }
        return withUnsafePointer(to: &sysinfo.machine) { ptr in
            String(cString: UnsafeRawPointer(ptr).assumingMemoryBound(to: CChar.self))
        }
    }
}
