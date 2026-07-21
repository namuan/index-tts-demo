import AVFoundation
import Foundation

/// Manages audio playback of synthesized speech samples using AVAudioEngine.
@Observable
final class AudioPlaybackManager {
    private let engine = AVAudioEngine()
    private var playerNode: AVAudioPlayerNode?
    private var isPlaying = false

    var playbackProgress: Double = 0
    var playbackError: String?

    init() {
        LogDebug("AudioPlaybackManager initialized")
    }

    deinit {
        LogDebug("AudioPlaybackManager deallocated")
    }

    /// Play float audio samples at the given sample rate.
    func play(samples: [Float], sampleRate: Int) throws {
        LogInfo("━━━ Playback Start ━━━")
        LogInfo("Samples: \(samples.count), sampleRate: \(sampleRate) Hz")
        LogInfo("Duration: \(String(format: "%.2f", TimeInterval(samples.count) / TimeInterval(sampleRate)))s")

        stop()

        guard samples.count > 0 else {
            LogError("Playback aborted: empty samples array")
            throw PlaybackError.emptySamples
        }

        let audioFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(sampleRate),
            channels: 1,
            interleaved: false
        )!

        let frameLength = AVAudioFrameCount(samples.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frameLength) else {
            LogError("Failed to create AVAudioPCMBuffer (capacity: \(frameLength))")
            throw PlaybackError.bufferCreationFailed
        }
        buffer.frameLength = frameLength

        samples.withUnsafeBufferPointer { ptr in
            buffer.floatChannelData?.pointee.update(from: ptr.baseAddress!, count: samples.count)
        }
        LogDebug("Audio buffer filled: \(frameLength) frames")

        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: audioFormat)

        // Start engine if needed
        if !engine.isRunning {
            LogDebug("Starting AVAudioEngine (was not running)")
            do {
                try engine.start()
                LogDebug("AVAudioEngine started successfully")
            } catch {
                LogError("Failed to start AVAudioEngine: \(error.localizedDescription)")
                engine.detach(player)
                throw PlaybackError.engineStartFailed(error.localizedDescription)
            }
        } else {
            LogDebug("AVAudioEngine already running")
        }

        player.scheduleBuffer(buffer) { [weak self] in
            LogDebug("Playback buffer finished (callback)")
            DispatchQueue.main.async {
                self?.isPlaying = false
                self?.playbackProgress = 1.0
                LogInfo("Playback completed naturally")
            }
        }

        player.play()
        self.playerNode = player
        isPlaying = true
        playbackProgress = 0
        playbackError = nil
        LogInfo("Playback is now active")
    }

    func stop() {
        guard isPlaying || playerNode != nil else {
            LogDebug("stop() called but nothing is playing — no-op")
            return
        }
        LogInfo("Stopping playback")
        playerNode?.stop()
        if let node = playerNode {
            engine.detach(node)
        }
        playerNode = nil
        isPlaying = false
        playbackProgress = 1.0
        LogDebug("Playback stopped, engine still alive")
    }

    var isActive: Bool { isPlaying }

    enum PlaybackError: LocalizedError {
        case bufferCreationFailed
        case emptySamples
        case engineStartFailed(String)

        var errorDescription: String? {
            switch self {
            case .bufferCreationFailed: return "Could not create audio buffer for playback."
            case .emptySamples: return "No audio samples to play."
            case .engineStartFailed(let detail): return "Audio engine failed to start: \(detail)"
            }
        }
    }
}
