import Foundation

/// One poster in the widget: something to keep watching, or something new.
struct FeedItem: Codable, Identifiable, Hashable {
    var id: String          // the item's key on the Plex server
    var title: String
    var subtitle: String
    var posterFile: String? // file name inside the posters folder
    var progress: Double?   // 0...1 when partly watched
}

/// What the menu bar app hands to the widget. It never contains a sign-in token.
struct NextUpFeed: Codable {
    var updated: Date
    var signedIn: Bool
    var serverName: String?
    var message: String?
    var onDeck: [FeedItem]
    var recent: [FeedItem]

    static let empty = NextUpFeed(updated: .distantPast, signedIn: false, serverName: nil,
                                  message: nil, onDeck: [], recent: [])
}

enum FeedPaths {
    /// The real home folder, also from inside the widget's sandbox.
    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }
    static var supportDir: URL {
        if let override = ProcessInfo.processInfo.environment["NEXTUP_SUPPORT_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL(fileURLWithPath: realHome).appendingPathComponent("Library/Application Support/NextUp", isDirectory: true)
    }
    static var feedURL: URL { supportDir.appendingPathComponent("feed.json") }
    static var postersDir: URL { supportDir.appendingPathComponent("posters", isDirectory: true) }
}

enum FeedStore {
    static func load() -> NextUpFeed? {
        guard let data = try? Data(contentsOf: FeedPaths.feedURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(NextUpFeed.self, from: data)
    }

    static func save(_ feed: NextUpFeed) throws {
        try FileManager.default.createDirectory(at: FeedPaths.supportDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(feed).write(to: FeedPaths.feedURL, options: .atomic)
    }
}

enum NextUpURL {
    static let scheme = "nextup"
    static func open(_ item: FeedItem) -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "open"
        c.queryItems = [URLQueryItem(name: "id", value: item.id)]
        return c.url!
    }
    static let signIn = URL(string: "nextup://signin")!
    static let refresh = URL(string: "nextup://refresh")!
}

let widgetKind = "NextUpWidget"
