import AudioToolbox
import Foundation

/// The sounds the line makes. Each is a sound macOS already ships, so they match the rest of the
/// system and play at the alert volume, through the device chosen for sound effects.
enum LineSound: CaseIterable, Sendable {
    /// A new screenshot hangs up on the line.
    case arrive
    /// Screenshots move to the Trash: the sound Finder makes.
    case trash
    /// Screenshots are put back from the Trash.
    case putBack

    /// Files to try in order. Finder's Trash sound lives in a system folder that isn't public API,
    /// so a standard alert sound stands in if a future macOS moves it.
    var candidates: [String] {
        switch self {
        case .arrive: return ["/System/Library/Sounds/Pop.aiff"]
        case .trash:
            return [
                "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/move to trash.aif",
                "/System/Library/Sounds/Blow.aiff",
            ]
        case .putBack: return ["/System/Library/Sounds/Bottle.aiff"]
        }
    }

    var url: URL? {
        candidates.first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
}

/// Plays line sounds when Settings and macOS allow them.
@MainActor
final class LineSoundPlayer {
    static let shared = LineSoundPlayer()
    /// The same sound again within this many seconds is skipped, so holding Delete doesn't stutter.
    nonisolated static let repeatInterval: TimeInterval = 0.12
    private var soundIDs: [LineSound: SystemSoundID] = [:]
    private var lastPlayed: [LineSound: Date] = [:]

    func play(_ sound: LineSound) {
        let now = Date()
        guard Self.systemAllowsSoundEffects,
            Self.shouldPlay(lastPlayed: lastPlayed[sound], now: now),
            let id = soundID(for: sound)
        else { return }
        lastPlayed[sound] = now
        AudioServicesPlaySystemSound(id)
    }

    nonisolated static func shouldPlay(lastPlayed: Date?, now: Date) -> Bool {
        guard let lastPlayed else { return true }
        return now.timeIntervalSince(lastPlayed) >= repeatInterval
    }

    /// System Settings → Sound → "Play user interface sound effects". Missing means on.
    nonisolated static var systemAllowsSoundEffects: Bool {
        (UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Bool) ?? true
    }

    private func soundID(for sound: LineSound) -> SystemSoundID? {
        if let id = soundIDs[sound] { return id }
        guard let url = sound.url else { return nil }
        var id: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError else { return nil }
        soundIDs[sound] = id
        return id
    }
}
