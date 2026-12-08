import Foundation

// MARK: - plex.tv and server responses (only the fields NextUp uses)

struct PlexPin: Decodable {
    let id: Int
    let code: String
    let authToken: String?
    let expiresIn: Int?
}

struct PlexUser: Decodable {
    let username: String?
    let title: String?
}

struct PlexConnection: Decodable {
    let uri: String
    let address: String
    let port: Int
    let local: Bool
    let relay: Bool

    enum CodingKeys: String, CodingKey { case uri, address, port, local, relay }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uri = try c.decode(String.self, forKey: .uri)
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 32400
        local = try c.decodeIfPresent(Bool.self, forKey: .local) ?? false
        relay = try c.decodeIfPresent(Bool.self, forKey: .relay) ?? false
    }
}

struct PlexResource: Decodable {
    let name: String
    let provides: String
    let clientIdentifier: String
    let accessToken: String?
    let owned: Bool?
    let connections: [PlexConnection]?

    var isServer: Bool { provides.split(separator: ",").contains("server") }
}

struct PlexItem: Decodable {
    let ratingKey: String
    let type: String
    let title: String
    let grandparentTitle: String?
    let parentTitle: String?
    let index: Int?
    let parentIndex: Int?
    let year: Int?
    let thumb: String?
    let parentThumb: String?
    let grandparentThumb: String?
    let viewOffset: Int?
    let duration: Int?
}

private struct ContainerResponse: Decodable {
    struct Container: Decodable {
        let Metadata: [PlexItem]?
        let machineIdentifier: String?
    }
    let MediaContainer: Container
}

enum PlexError: LocalizedError {
    case signedOut
    case http(Int, String)
    case noServer
    case unreachable(String)

    var errorDescription: String? {
        switch self {
        case .signedOut: return "Plex sign-in is no longer valid. Sign in again."
        case .http(let code, let what): return "\(what) answered with HTTP \(code)."
        case .noServer: return "No Plex Media Server found on this Plex account."
        case .unreachable(let name): return "Couldn't reach \(name) on any of its addresses."
        }
    }
}

// MARK: - Client

/// Talks to plex.tv and the server. Tokens only ever travel in the X-Plex-Token header,
/// never in a URL, and the session keeps no cache or cookies on disk.
final class PlexAPI {
    static let shared = PlexAPI()

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    /// A random id for this install, which plex.tv lists under Authorized Devices.
    static let clientIdentifier: String = {
        let key = "plexClientIdentifier"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    private func request(_ url: URL, token: String?, method: String = "GET", timeout: TimeInterval = 15) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("NextUp", forHTTPHeaderField: "X-Plex-Product")
        r.setValue("1.0", forHTTPHeaderField: "X-Plex-Version")
        r.setValue("macOS", forHTTPHeaderField: "X-Plex-Platform")
        r.setValue("NextUp widget", forHTTPHeaderField: "X-Plex-Device-Name")
        r.setValue(Self.clientIdentifier, forHTTPHeaderField: "X-Plex-Client-Identifier")
        if let token { r.setValue(token, forHTTPHeaderField: "X-Plex-Token") }
        return r
    }

    private func data(_ r: URLRequest, what: String, plexTV: Bool) async throws -> Data {
        let (data, response) = try await session.data(for: r)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && plexTV { throw PlexError.signedOut }
        guard (200..<300).contains(code) else { throw PlexError.http(code, what) }
        return data
    }

    private func decode<T: Decodable>(_ r: URLRequest, what: String, plexTV: Bool = false) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await data(r, what: what, plexTV: plexTV))
    }

    // MARK: Sign-in with a plex.tv/link code

    func createPin() async throws -> PlexPin {
        var r = request(URL(string: "https://plex.tv/api/v2/pins")!, token: nil, method: "POST")
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("strong=false".utf8)
        return try await decode(r, what: "plex.tv")
    }

    func checkPin(_ id: Int) async throws -> PlexPin {
        try await decode(request(URL(string: "https://plex.tv/api/v2/pins/\(id)")!, token: nil), what: "plex.tv")
    }

    func user(token: String) async throws -> PlexUser {
        try await decode(request(URL(string: "https://plex.tv/api/v2/user")!, token: token), what: "plex.tv", plexTV: true)
    }

    func servers(token: String) async throws -> [PlexResource] {
        let url = URL(string: "https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1")!
        let all: [PlexResource] = try await decode(request(url, token: token), what: "plex.tv", plexTV: true)
        return all.filter(\.isServer)
    }

    // MARK: Server

    /// Returns the server's machine identifier if it answers at this address.
    func probe(_ base: URL, token: String) async -> String? {
        let r = request(base.appendingPathComponent("identity"), token: token, timeout: 4)
        guard let d = try? await data(r, what: "server", plexTV: false),
              let c = try? JSONDecoder().decode(ContainerResponse.self, from: d) else { return nil }
        return c.MediaContainer.machineIdentifier ?? ""
    }

    func items(_ base: URL, path: String, size: Int, token: String) async throws -> [PlexItem] {
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.path = path
        var r = request(c.url!, token: token)
        r.setValue("0", forHTTPHeaderField: "X-Plex-Container-Start")
        r.setValue(String(size), forHTTPHeaderField: "X-Plex-Container-Size")
        let resp: ContainerResponse = try await decode(r, what: "Plex server")
        return resp.MediaContainer.Metadata ?? []
    }

    /// A poster scaled down by the server.
    func poster(_ base: URL, thumb: String, token: String) async throws -> Data {
        let encoded = thumb.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? thumb
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.path = "/photo/:/transcode"
        c.percentEncodedQuery = "width=300&height=450&minSize=1&upscale=1&url=\(encoded)"
        return try await data(request(c.url!, token: token), what: "Plex server", plexTV: false)
    }
}
