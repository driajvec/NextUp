import AppKit
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { NextUpLibrary.shared.start() }
    }

    // Clicks in the widget arrive here as nextup:// links.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls { NextUpLibrary.shared.handle(url: url) }
        }
    }
}

@main
struct NextUpApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var library = NextUpLibrary.shared

    var body: some Scene {
        MenuBarExtra {
            PanelView(library: library)
        } label: {
            Image(nsImage: MenuBarGlyph.image)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - Menu bar glyph (the brand's stacked cards, drawn as a template image)

enum MenuBarGlyph {
    static let image: NSImage = {
        let size: CGFloat = 18
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            func rect(_ r: CGRect) -> NSRect {
                NSRect(x: r.minX * size, y: r.minY * size, width: r.width * size, height: r.height * size)
            }
            let radius = Glyph.cornerRadius * size
            NSColor.black.setStroke()
            let back = NSBezierPath(roundedRect: rect(Glyph.backCard).insetBy(dx: 0.75, dy: 0.75), xRadius: radius, yRadius: radius)
            back.lineWidth = 1.5
            back.stroke()
            let front = NSBezierPath(roundedRect: rect(Glyph.frontCard), xRadius: radius, yRadius: radius)
            let play = NSBezierPath()
            play.move(to: NSPoint(x: Glyph.play[0].x * size, y: Glyph.play[0].y * size))
            for p in Glyph.play.dropFirst() { play.line(to: NSPoint(x: p.x * size, y: p.y * size)) }
            play.close()
            front.append(play)
            front.windingRule = .evenOdd
            NSColor.black.setFill()
            front.fill()
            return true
        }
        img.isTemplate = true
        return img
    }()
}

// MARK: - Panel

struct PanelView: View {
    @ObservedObject var library: NextUpLibrary
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Wordmark(size: 17)
                Spacer()
                if library.signedIn {
                    Button { library.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .disabled(library.refreshing)
                    .help("Refresh")
                    .keyboardShortcut("r")
                }
            }

            if library.signedIn {
                status
                section("Continue Watching", library.onDeck)
                section("Recently Added", library.recent)
            } else {
                SignInView(library: library)
            }

            if let err = library.lastError {
                Text(err).font(.caption).foregroundStyle(.red)
            }

            Divider()
            settings
        }
        .padding(14)
        .frame(width: 320)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let user = library.userName { Text("Signed in as \(user)").font(.caption) }
            HStack(spacing: 4) {
                Circle().fill(library.connectionKind == nil ? Color.secondary : Brand.mint).frame(width: 6, height: 6)
                Text(serverLine).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var serverLine: String {
        guard let name = library.serverName else { return library.refreshing ? "Looking for your server…" : "No server yet" }
        let kind = library.connectionKind.map { " · \($0)" } ?? ""
        let time = library.lastUpdated.map { " · updated \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        return name + kind + time
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [FeedItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Brand.violet)
            if items.isEmpty {
                Text("Nothing here").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(items.prefix(5)) { item in
                Button { library.open(item) } label: {
                    HStack(spacing: 8) {
                        PosterThumb(item: item).frame(width: 24, height: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            if !item.subtitle.isEmpty {
                                Text(item.subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Open items in", selection: $library.openTarget) {
                ForEach(NextUpLibrary.OpenTarget.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .font(.caption)
            if library.openTarget == .app {
                Text("Plex restarts on the title you click. While Plex is playing, titles open in Plex Web instead so nothing is interrupted.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice = library.notice {
                Text(notice).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if library.servers.count > 1 {
                Menu("Server: \(library.serverName ?? "choose")") {
                    ForEach(library.servers, id: \.clientIdentifier) { server in
                        Button(server.name) { library.choose(server: server) }
                    }
                }
                .font(.caption)
            }
            Toggle("Open at login", isOn: $launchAtLogin)
                .font(.caption)
                .onChange(of: launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }
                }
            HStack {
                if library.signedIn {
                    Button("Sign Out") { library.signOut() }
                }
                Spacer()
                Button("Quit NextUp") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .font(.caption)
        }
    }
}

struct PosterThumb: View {
    let item: FeedItem
    var body: some View {
        Group {
            if let file = item.posterFile,
               let img = NSImage(contentsOf: FeedPaths.postersDir.appendingPathComponent(file)) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else {
                Brand.dusk
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

// MARK: - Sign-in

struct SignInView: View {
    @ObservedObject var library: NextUpLibrary
    var onDone: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if library.signedIn {
                Text("You're signed in\(library.userName.map { " as \($0)" } ?? "").")
                    .font(.system(size: 13, weight: .semibold))
                if let onDone { Button("Done", action: onDone).keyboardShortcut(.defaultAction) }
            } else if let code = library.pinCode {
                Text("Sign in with your Plex account: go to plex.tv/link and enter this code.")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Text(code)
                    .font(.system(size: 34, weight: .heavy, design: .monospaced))
                    .tracking(6)
                    .foregroundStyle(Brand.gradient)
                    .textSelection(.enabled)
                Button("Open plex.tv/link") { NSWorkspace.shared.open(URL(string: "https://plex.tv/link")!) }
                    .keyboardShortcut(.defaultAction)
                Text("NextUp finishes on its own once you've entered the code. Your sign-in is kept in your Keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("NextUp shows Continue Watching and Recently Added from your Plex server.")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Sign In with Plex…") { library.beginSignIn() }
                    .keyboardShortcut(.defaultAction)
            }
            if let status = library.signInStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
enum SignInWindow {
    private static var window: NSWindow?

    static func show() {
        let library = NextUpLibrary.shared
        if window == nil {
            let root = VStack(alignment: .leading, spacing: 14) {
                Wordmark(size: 20)
                SignInView(library: library, onDone: { SignInWindow.close() })
            }
            .padding(22)
            .frame(width: 360)
            let w = NSWindow(contentViewController: NSHostingController(rootView: root))
            w.title = "NextUp"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            window = w
        }
        if !library.signedIn && library.pinCode == nil { library.beginSignIn() }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    static func close() { window?.close() }
}
