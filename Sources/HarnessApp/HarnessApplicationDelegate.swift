import AppKit

@MainActor
final class HarnessApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if MainActor.assumeIsolated({ ComputerUseSelfTest.runIfRequested() }) { return }
        // The helper Mac's small model is started in the background at launch (2026-10-21): the first light job then does
        // not wait the ~25 s it takes to load.
        if HelperNode.Configuration.saved.enabled {
            Task.detached(priority: .utility) { _ = await HelperNode.shared.ensureReady() }
        }
        // 2026-11-25: Xcode's developer data kept from piling up (DeveloperDataJanitor).
        DeveloperDataSweeper.start()
        // 2026-12-16: free space watched, rem5 caches trimmed before the disk fills (Rem5StorageWatch).
        StorageWatcher.start()
        let current = NSRunningApplication.current
        guard let bundleIdentifier = current.bundleIdentifier else { return }
        let peers = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == bundleIdentifier
                && $0.processIdentifier != current.processIdentifier
        }
        guard !peers.isEmpty else { return }

        let winner = (peers + [current]).sorted(by: ranksBefore).first
        guard winner?.processIdentifier == current.processIdentifier else {
            _ = winner?.activate(options: [.activateAllWindows])
            NSApplication.shared.terminate(nil)
            return
        }

        for peer in peers {
            _ = peer.terminate()
            let processIdentifier = peer.processIdentifier
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let remaining = NSRunningApplication(
                    processIdentifier: processIdentifier
                ), !remaining.isTerminated else { return }
                _ = remaining.forceTerminate()
            }
        }
    }

    /// A Backburner server started by this App goes away with it (one started in Terminal is left running).
    func applicationWillTerminate(_ notification: Notification) {
        // The helper Mac's model is stopped too (it runs on someone else's Mac).
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await ModelRuntimes.shared.shutdown()
            await HelperNode.shared.stop()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
    }

    private func ranksBefore(
        _ lhs: NSRunningApplication,
        _ rhs: NSRunningApplication
    ) -> Bool {
        let lhsBuild = buildNumber(for: lhs)
        let rhsBuild = buildNumber(for: rhs)
        if lhsBuild != rhsBuild {
            return lhsBuild > rhsBuild
        }
        return lhs.processIdentifier < rhs.processIdentifier
    }

    private func buildNumber(for application: NSRunningApplication) -> Int {
        guard let url = application.bundleURL,
              let value = Bundle(url: url)?.object(
                forInfoDictionaryKey: "CFBundleVersion"
              ) as? String else {
            return 0
        }
        return Int(value) ?? 0
    }
}
