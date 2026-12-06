import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// A little background time for work that must finish as the app leaves.
/// Ended once, by whichever comes first: `end()`, or the system saying time
/// is up (an iPhone app that leaves a task running past that is ended by iOS).
/// On a Mac, an activity token keeps the app from being napped or quit
/// automatically meanwhile.
final class BackgroundTask {
    #if canImport(UIKit)
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: Self.expiration(for: self))
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }

    /// Called on the main thread; built nonisolated, as the handler isn't
    /// main-actor isolated (see `SystemNowPlaying.makeArtwork`). The task is
    /// main-actor isolated, so it can be captured here and used only there.
    nonisolated private static func expiration(for task: BackgroundTask) -> @Sendable () -> Void {
        return { MainActor.assumeIsolated { task.end() } }
    }
    #else
    private var activity: (any NSObjectProtocol)?

    init(name: String) {
        activity = ProcessInfo.processInfo.beginActivity(options: [.automaticTerminationDisabled, .suddenTerminationDisabled], reason: name)
    }

    func end() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
    }
    #endif
}
