#if os(iOS)
import AVFoundation
import Foundation
import InglenookCore

/// Makes and keeps the spoken clips a check-in's voice steps play as their notification sound.
/// They sit in `Library/Sounds`, outside the vault, because iOS plays them while Inglenook is
/// locked (rule 10). What a clip says follows the briefing level: `CheckInPlanner.clipText`.
/// Made on the device with the system voice. Nothing is sent anywhere.
@MainActor
enum CheckInClipStore {
    static var folder: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds", isDirectory: true)
    }

    private static var existing: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(CheckInPlanner.clipPrefix) }
    }

    /// Brings the folder in line with the clips wanted: removes the rest, which is how a clip is
    /// deleted with its check-in, and makes those missing. Returns the names of the files there.
    static func sync(_ wanted: [CheckInClip], voice: AVSpeechSynthesisVoice?) async -> Set<String> {
        let files = FileManager.default
        let names = Set(wanted.map(\.file))
        for name in existing where !names.contains(name) {
            try? files.removeItem(at: folder.appendingPathComponent(name))
        }
        var have = Set(existing)
        // Clips made before they were marked are marked now.
        for name in have { BackupExclusion.exclude(folder.appendingPathComponent(name)) }
        for clip in wanted where !have.contains(clip.file) {
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(clip.file)
            if await render(clip.text, voice: voice, to: url) {
                // Library/Sounds is backed up unless a file says otherwise. A clip is for this
                // phone's notifications only.
                BackupExclusion.exclude(url)
                have.insert(clip.file)
            } else {
                try? files.removeItem(at: url)
            }
        }
        return have
    }

    static func eraseAll() {
        for name in existing { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    }

    /// Speaks the words into a file. False when nothing was made, or the clip would run longer
    /// than iOS plays a notification sound.
    private static func render(_ text: String, voice: AVSpeechSynthesisVoice?, to url: URL) async -> Bool {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let synthesizer = AVSpeechSynthesizer()
        let writer = ClipWriter(url: url)
        let seconds: TimeInterval = await withCheckedContinuation { continuation in
            writer.done = { continuation.resume(returning: $0) }
            synthesizer.write(utterance) { buffer in writer.take(buffer) }
            // A voice that never answers must not hold the unlock up.
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) { writer.finish(failed: true) }
        }
        guard CheckInPlanner.clipFits(seconds: seconds) else { return false }
        // Readable after the phone's first unlock, so iOS can play it while Inglenook is locked.
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: url.path)
        return true
    }
}

/// Collects the synthesiser's buffers into one sound file, on the synthesiser's own queue.
private final class ClipWriter: @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var seconds: TimeInterval = 0
    private var finished = false
    var done: ((TimeInterval) -> Void)?

    init(url: URL) {
        self.url = url
    }

    func take(_ buffer: AVAudioBuffer) {
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        // The empty buffer ends the utterance.
        guard pcm.frameLength > 0 else { return finish(failed: false) }
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        do {
            if file == nil {
                // 16-bit linear PCM in a CAF, one of the formats iOS plays as a notification sound.
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVSampleRateKey: pcm.format.sampleRate,
                    AVNumberOfChannelsKey: pcm.format.channelCount,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false
                ]
                file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: pcm.format.commonFormat,
                                       interleaved: pcm.format.isInterleaved)
            }
            try file?.write(from: pcm)
            seconds += Double(pcm.frameLength) / pcm.format.sampleRate
        } catch {
            seconds = 0
            finished = true
            file = nil
            let done = self.done
            self.done = nil
            done?(0)
        }
    }

    func finish(failed: Bool) {
        lock.lock()
        guard !finished else { return lock.unlock() }
        finished = true
        // Closes the file.
        file = nil
        let result = failed ? 0 : seconds
        let done = self.done
        self.done = nil
        lock.unlock()
        done?(result)
    }
}
#endif
