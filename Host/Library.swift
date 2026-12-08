import AppKit
import CryptoKit
import Foundation
import WidgetKit

/// Signs in, finds the server, and keeps the widget's feed and posters up to date.
@MainActor
final class NextUpLibrary: ObservableObject {
    static let shared = NextUpLibrary()

    enum OpenTarget: String, CaseIterable, Identifiable {
        case web, app
        var id: String { rawValue }
        var label: String { self == .web ? "Plex Web" : "Plex app" }
        static var `default`: OpenTarget { PlexApp.location == nil ? .web : .app }
    }

    @Published private(set) var signedIn = false
    @Published private(set) var userName: String?
    @Published private(set) var servers: [PlexResource] = []
    @Published private(set) var serverName: String?
    @Published private(set) var connectionKind: String?
    @Published private(set) var onDeck: [FeedItem] = []
    @Published private(set) var recent: [FeedItem] = []
    @Published private(set) var lastError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var notice: String?

    // Sign-in state
    @Published private(set) var pinCode: String?
    @Published private(set) var signInStatus: String?

    @Published var openTarget: OpenTarget = OpenTarget(rawValue: UserDefaults.standard.string(forKey: "openTarget") ?? "") ?? .default {
        didSet { UserDefaults.standard.set(openTarget.rawValue, forKey: "openTarget") }
    }

    private var token: String?          // account token, held in memory; stored only in the Keychain
    private var serverToken: String?
    private var base: URL?
    private var machineID: String? {
        get { UserDefaults.standard.string(forKey: "machineIdentifier") }
        set { UserDefaults.standard.set(newValue, forKey: "machineIdentifier") }
    }
    private var preferredServer: String? {
        get { UserDefaults.standard.string(forKey: "serverIdentifier") }
        set { UserDefaults.standard.set(newValue, forKey: "serverIdentifier") }
    }
    private var timer: Timer?
    private var signInTask: Task<Void, Never>?
    private let api = PlexAPI.shared

    func start() {
        if let feed = FeedStore.load(), feed.signedIn {
            onDeck = feed.onDeck
            recent = feed.recent
            serverName = feed.serverName
            lastUpdated = feed.updated
        }
        token = TokenStore.read()
        signedIn = token != nil
        if signedIn {
            refresh()
        } else {
            writeFeed(message: nil)
            SignInWindow.show()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 10 * 60, repeats: true) { _ in
            Task { @MainActor in NextUpLibrary.shared.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in NextUpLibrary.shared.refresh() }
        }
    }

    func handle(url: URL) {
        guard url.scheme == NextUpURL.scheme else { return }
        switch url.host {
        case "open":
            if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value {
                open(id: id)
            }
        case "signin":
            SignInWindow.show()
        default:
            refresh()
        }
    }

    // MARK: Sign-in

    func beginSignIn() {
        signInTask?.cancel()
        pinCode = nil
        signInStatus = "Getting a code from Plex…"
        signInTask = Task {
            do {
                let pin = try await api.createPin()
                pinCode = pin.code
                signInStatus = "Waiting for you to enter the code…"
                let deadline = Date().addingTimeInterval(TimeInterval(pin.expiresIn ?? 900))
                while !Task.isCancelled, Date() < deadline {
                    try await Task.sleep(for: .seconds(2))
                    let check = try await api.checkPin(pin.id)
                    if let t = check.authToken, !t.isEmpty {
                        guard TokenStore.save(t) else {
                            pinCode = nil
                            signInStatus = "Plex approved it, but the Keychain wouldn't save the sign-in. Try again."
                            return
                        }
                        token = t
                        signedIn = true
                        pinCode = nil
                        signInStatus = nil
                        base = nil
                        refresh()
                        return
                    }
                }
                if !Task.isCancelled {
                    pinCode = nil
                    signInStatus = "That code expired. Get a new one to try again."
                }
            } catch is CancellationError {
            } catch {
                pinCode = nil
                signInStatus = error.localizedDescription
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        pinCode = nil
        signInStatus = nil
    }

    func signOut(message: String? = nil) {
        cancelSignIn()
        TokenStore.delete()
        token = nil
        serverToken = nil
        base = nil
        signedIn = false
        userName = nil
        servers = []
        serverName = nil
        connectionKind = nil
        onDeck = []
        recent = []
        lastError = message
        try? FileManager.default.removeItem(at: FeedPaths.postersDir)
        writeFeed(message: message)
    }

    func choose(server: PlexResource) {
        preferredServer = server.clientIdentifier
        base = nil
        refresh()
    }

    // MARK: Refresh

    func refresh() {
        guard let token else { return }
        guard !refreshing else { return }
        refreshing = true
        Task {
            defer { refreshing = false }
            do {
                if base == nil { try await connect(token: token) }
                do {
                    try await load()
                } catch {
                    // The address may have changed (left home, new IP): find the server again once.
                    try await connect(token: token)
                    try await load()
                }
                lastError = nil
            } catch PlexError.signedOut {
                signOut(message: PlexError.signedOut.errorDescription)
            } catch {
                lastError = error.localizedDescription
                writeFeed(message: lastError)
            }
        }
    }

    private func connect(token: String) async throws {
        if userName == nil {
            let user = try await api.user(token: token)
            userName = user.username ?? user.title
        }
        let found = try await api.servers(token: token)
        servers = found
        guard !found.isEmpty else { throw PlexError.noServer }
        let server = found.first { $0.clientIdentifier == preferredServer }
            ?? found.first { $0.owned == true }
            ?? found[0]
        let key = server.accessToken ?? token
        for (uri, kind) in candidates(server.connections ?? []) {
            if let id = await api.probe(uri, token: key) {
                base = uri
                serverToken = key
                serverName = server.name
                connectionKind = kind
                machineID = id.isEmpty ? server.clientIdentifier : id
                return
            }
        }
        throw PlexError.unreachable(server.name)
    }

    /// Local addresses first, then remote, then Plex's relay.
    private func candidates(_ connections: [PlexConnection]) -> [(URL, String)] {
        var out: [(URL, String)] = []
        var seen = Set<String>()
        func add(_ s: String, _ kind: String) {
            guard let u = URL(string: s), seen.insert(u.absoluteString).inserted else { return }
            out.append((u, kind))
        }
        for c in connections where c.local && !c.relay {
            add(c.uri, "Local")
            if !c.address.isEmpty { add("http://\(c.address):\(c.port)", "Local") }
        }
        for c in connections where !c.local && !c.relay { add(c.uri, "Remote") }
        for c in connections where c.relay { add(c.uri, "Relay") }
        return out
    }

    private func load() async throws {
        guard let base, let key = serverToken else { throw PlexError.noServer }
        let deckItems: [PlexItem]
        if let hub = try? await api.items(base, path: "/hubs/continueWatching/items", size: 16, token: key) {
            deckItems = hub
        } else {
            deckItems = try await api.items(base, path: "/library/onDeck", size: 16, token: key)
        }
        let videoTypes: Set<String> = ["movie", "show", "season", "episode"]
        let recentItems = try await api.items(base, path: "/library/recentlyAdded", size: 40, token: key)
            .filter { videoTypes.contains($0.type) }

        try FileManager.default.createDirectory(at: FeedPaths.postersDir, withIntermediateDirectories: true)
        var used = Set<String>()
        var deck: [FeedItem] = []
        for item in deckItems.prefix(12) { deck.append(await feedItem(item, base: base, key: key, used: &used)) }
        var fresh: [FeedItem] = []
        for item in recentItems.prefix(12) { fresh.append(await feedItem(item, base: base, key: key, used: &used)) }

        onDeck = deck
        recent = fresh
        writeFeed(message: nil)
        removePosters(except: used)
    }

    private func feedItem(_ item: PlexItem, base: URL, key: String, used: inout Set<String>) async -> FeedItem {
        let title: String
        var subtitle: String
        let thumb: String?
        switch item.type {
        case "episode":
            title = item.grandparentTitle ?? item.title
            var parts: [String] = []
            if let s = item.parentIndex, let e = item.index { parts.append("S\(s) · E\(e)") }
            parts.append(item.title)
            subtitle = parts.joined(separator: " · ")
            thumb = item.grandparentThumb ?? item.parentThumb ?? item.thumb
        case "season":
            title = item.parentTitle ?? item.title
            subtitle = item.title
            thumb = item.thumb ?? item.parentThumb
        default:
            title = item.title
            subtitle = item.year.map(String.init) ?? ""
            thumb = item.thumb
        }
        var progress: Double?
        if let offset = item.viewOffset, let duration = item.duration, duration > 0 {
            progress = min(max(Double(offset) / Double(duration), 0), 1)
            let left = max((duration - offset) / 60000, 1)
            subtitle = subtitle.isEmpty ? "\(left) min left" : subtitle
        }

        var file: String?
        if let thumb {
            let name = posterName(thumb)
            let url = FeedPaths.postersDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: url.path) {
                file = name
            } else if let data = try? await api.poster(base, thumb: thumb, token: key),
                      (try? data.write(to: url, options: .atomic)) != nil {
                file = name
            }
            if let file { used.insert(file) }
        }
        return FeedItem(id: item.ratingKey, title: title, subtitle: subtitle, posterFile: file, progress: progress)
    }

    private func posterName(_ thumb: String) -> String {
        let digest = SHA256.hash(data: Data(((machineID ?? "") + thumb).utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }

    private func removePosters(except keep: Set<String>) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: FeedPaths.postersDir.path)) ?? [] where !keep.contains(name) {
            try? fm.removeItem(at: FeedPaths.postersDir.appendingPathComponent(name))
        }
    }

    private func writeFeed(message: String?) {
        let now = Date()
        let feed = NextUpFeed(updated: now, signedIn: signedIn, serverName: serverName,
                              message: message, onDeck: onDeck, recent: recent)
        do {
            try FeedStore.save(feed)
            lastUpdated = now
        } catch {
            lastError = "Couldn't save the widget data: \(error.localizedDescription)"
        }
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    // MARK: Opening items

    func open(id: String) {
        guard openTarget == .app, let server = machineID, !server.isEmpty else {
            openInWeb(id: id)
            return
        }
        Task {
            switch await PlexApp.open(machineID: server, ratingKey: id) {
            case .opened:
                notice = nil
            case .busy:
                notice = "Plex is playing something, so that opened in Plex Web instead."
                openInWeb(id: id)
            case .notInstalled:
                notice = "The Plex app isn't installed, so that opened in Plex Web."
                openInWeb(id: id)
            case .failed:
                notice = "Couldn't restart the Plex app on that title, so it opened in Plex Web."
                openInWeb(id: id)
            }
        }
    }

    private func openInWeb(id: String) {
        let key = ("/library/metadata/" + id).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let server = machineID ?? ""
        let link = server.isEmpty
            ? "https://app.plex.tv/desktop/"
            : "https://app.plex.tv/desktop/#!/server/\(server)/details?key=\(key)"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    func open(_ item: FeedItem) { open(id: item.id) }
}
