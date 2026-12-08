import AppKit
import IOKit.pwr_mgt

/// Opens a title in the Plex Mac app (tv.plex.desktop).
///
/// The Plex app has no URL scheme, Apple events or single-instance hand-off. What it does have is
/// a launch option, `--url`, that sets the page its built-in web interface starts on. That
/// interface lives inside the app at Contents/Resources/web-client/index.html and uses the same
/// `#!/server/<id>/details?key=...` pages as Plex Web. So NextUp launches Plex with `--url`
/// pointing at the title's page.
///
/// Launch options only take effect when the app starts, so if Plex is already open it is quit
/// first and started again. NextUp never does that while Plex is playing something: Plex holds a
/// "tv.plex.player" power assertion during playback, and in that case this returns `.busy`.
enum PlexApp {
    static let bundleID = "tv.plex.desktop"

    enum Result { case opened, busy, notInstalled, failed }

    static var location: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func open(machineID: String, ratingKey: String) async -> Result {
        guard let app = location else { return .notInstalled }
        let index = app.appendingPathComponent("Contents/Resources/web-client/index.html")
        guard FileManager.default.fileExists(atPath: index.path) else { return .failed }
        let key = ("/library/metadata/" + ratingKey).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let page = index.absoluteString + "#!/server/\(machineID)/details?key=\(key)"

        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        if running.contains(where: { isPlaying(pid: $0.processIdentifier) }) { return .busy }
        if !running.isEmpty {
            running.forEach { $0.terminate() }
            // Give Plex up to 10 seconds to quit on its own.
            for _ in 0..<40 where running.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if running.contains(where: { !$0.isTerminated }) { return .failed }
        }

        let config = NSWorkspace.OpenConfiguration()
        config.arguments = ["--url", page]
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
            return .opened
        } catch {
            return .failed
        }
    }

    /// True while Plex is playing video or music (it keeps the Mac awake as "tv.plex.player").
    static func isPlaying(pid: pid_t) -> Bool {
        var out: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&out) == kIOReturnSuccess,
              let byPID = out?.takeRetainedValue() as? [NSNumber: [[String: Any]]],
              let list = byPID[NSNumber(value: pid)] else { return false }
        return list.contains { ($0[kIOPMAssertionNameKey as String] as? String) == "tv.plex.player" }
    }
}
