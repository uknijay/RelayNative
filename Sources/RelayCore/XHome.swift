import Foundation

public enum XHomeError: Error, Equatable {
    case discoveryFailed(String,String)
    case invalidEndpoint
    case invalidSession
    case invalidToken
    case malformedReply(String)
    case invalidResponse
    case httpStatus(Int)
    case exchangeTimedOut
}

public struct XHomeConsole: Decodable, Equatable, Sendable, Identifiable {
    public let serverId: String
    public let name: String
    public let consoleType: String?
    public let powerState: String?
    public var id: String { serverId }
    private enum Keys: String, CodingKey { case serverId, id, name, deviceName, consoleType, powerState }
    public init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: Keys.self)
        guard let key = (try? row.decode(String.self, forKey: .serverId)) ?? (try? row.decode(String.self, forKey: .id)),
              !key.isEmpty else { throw XHomeError.invalidResponse }
        serverId = key
        consoleType = try? row.decode(String.self, forKey: .consoleType)
        powerState = try? row.decode(String.self, forKey: .powerState)
        let label = (try? row.decode(String.self, forKey: .name)) ?? (try? row.decode(String.self, forKey: .deviceName))
        name = label ?? consoleType ?? "Xbox"
    }
}

public struct XHomeICECandidate: Codable, Equatable, Sendable {
    public let candidate: String
    public let sdpMid: String?
    public let sdpMLineIndex: Int32?

    public init(candidate: String, sdpMid: String?, sdpMLineIndex: Int32?) {
        self.candidate = candidate
        self.sdpMid = sdpMid
        self.sdpMLineIndex = sdpMLineIndex
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        candidate = try values.decode(String.self, forKey: .candidate)
        sdpMid = try values.decodeIfPresent(String.self, forKey: .sdpMid)
        if let string = try? values.decode(String.self, forKey: .sdpMLineIndex) {
            guard let index = Int32(string), index >= 0 else { throw XHomeError.invalidResponse }
            sdpMLineIndex = index
        } else {
            sdpMLineIndex = try values.decodeIfPresent(Int32.self, forKey: .sdpMLineIndex)
            if let sdpMLineIndex, sdpMLineIndex < 0 { throw XHomeError.invalidResponse }
        }
    }
}

/// HTTPS signaling for an already authorized Remote Play account.
public actor XboxProfile {
    public private(set) var gamertag: String?
    func update(_ name: String?) { gamertag = name }
}

public struct XHomeService: HomeService {
    public let profile = XboxProfile()
    public typealias TokenProvider = @Sendable () async throws -> String
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private static let root = "/v5/sessions/home"
    var accountList: (@Sendable () async throws -> [XHomeConsole])? = nil
    private let baseURL: URL
    private let locale: String
    private let streamingToken: TokenProvider
    private let userToken: TokenProvider
    private let transport: Transport
    private let exchangeAttempts: Int
    private let exchangeInterval: Duration

    public init(
        baseURL: URL,
        locale: String = "en-US",
        streamingToken: @escaping TokenProvider,
        userToken: @escaping TokenProvider
    ) throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: RefuseRedirects(), delegateQueue: nil)
        try self.init(baseURL: baseURL, locale: locale, streamingToken: streamingToken, userToken: userToken) { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw XHomeError.invalidResponse }
            return (data, response.statusCode)
        }
    }

    init(
        baseURL: URL,
        locale: String = "en-US",
        streamingToken: @escaping TokenProvider,
        userToken: @escaping TokenProvider,
        exchangeAttempts: Int = 20,
        exchangeInterval: Duration = .milliseconds(750),
        transport: @escaping Transport
    ) throws {
        guard let fields = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              fields.scheme?.lowercased() == "https",
              let host = fields.host?.lowercased(),
              (host.hasSuffix(".gssv-play-prod.xboxlive.com") ||
               host.hasSuffix(".core.gssv-play-prodxhome.xboxlive.com")),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
              !host.split(separator: ".", omittingEmptySubsequences: false).contains(where: \.isEmpty),
              fields.port == nil || fields.port == 443,
              fields.user == nil, fields.password == nil, fields.query == nil, fields.fragment == nil,
              fields.percentEncodedPath.isEmpty || fields.percentEncodedPath == "/" else {
            throw XHomeError.invalidEndpoint
        }
        self.baseURL = baseURL
        self.locale = locale
        self.streamingToken = streamingToken
        self.userToken = userToken
        self.exchangeAttempts = exchangeAttempts
        self.exchangeInterval = exchangeInterval
        self.transport = transport
    }

    public func discover() async throws -> [XHomeConsole] {
        if let accountList {
            do {
                let consoles = try await accountList()
                if !consoles.isEmpty { return consoles }
            } catch {
                try Task.checkCancellation()
                do { return try await regionalList() }
                catch let regional { throw XHomeError.discoveryFailed(String(describing: error as? XboxExchangeError ?? .requestFailed), String(describing: regional as? XHomeError ?? .invalidResponse)) }
            }
        }
        return try await regionalList()
    }

    private func regionalList() async throws -> [XHomeConsole] {
        let data = try await request("GET", path: "/v6/servers/home", query: "mr=50",
                                     device: Self.playDevice)
        return try decode(ConsoleResults.self, from: data).results
    }

    public func start(console: String) async throws -> String {
        let payload = PlayRequest(serverId: console, settings: .init(locale: locale))
        let data = try await request("POST", path: Self.root + "/play",
                                     body: JSONEncoder().encode(payload), device: Self.playDevice)
        let response = try decode(PlayResponse.self, from: data)
        guard let prefix = [Self.root + "/", "v5/sessions/home/", "/sessions/home/", "sessions/home/", "/v5/sessions/"].first(where: response.sessionPath.hasPrefix) else {
            throw XHomeError.malformedReply("session path")
        }
        let id = String(response.sessionPath.dropFirst(prefix.count))
        _ = try sessionPath(id)
        return id
    }

    public func state(session: String) async throws -> String {
        let data = try await request("GET", path: sessionPath(session) + "/state")
        if data.isEmpty { return "Provisioning" }
        let response = try decode(StateResponse.self, from: data)
        if response.state == "Failed", let code = response.safeCode {
            throw ProvisionError.serviceCode(code)
        }
        return response.state
    }

    public func connect(session: String) async throws {
        let path = try sessionPath(session) + "/connect"
        let token = try await userToken()
        guard !token.isEmpty else { throw XHomeError.invalidToken }
        _ = try await request("POST", path: path, body: JSONEncoder().encode(ConnectRequest(userToken: token)))
    }

    public func keepalive(session: String) async throws {
        _ = try await request("POST", path: sessionPath(session) + "/keepalive", body: Data("{}".utf8))
    }

    public func stop(session: String) async throws {
        _ = try await request("DELETE", path: sessionPath(session))
    }

    public func exchangeSDP(session: String, offer: String) async throws -> String {
        let path = try sessionPath(session) + "/sdp"
        let answer: SDPAnswer = try await exchange(path: path, payload: SDPOffer(sdp: offer))
        guard !answer.sdp.isEmpty else { throw XHomeError.malformedReply("empty SDP") }
        return answer.sdp
    }

    public func exchangeICE(session: String, candidates: [XHomeICECandidate]) async throws -> [XHomeICECandidate] {
        try await exchange(path: sessionPath(session) + "/ice", payload: ICERequest(candidate: candidates))
    }

    private func exchange<T: Decodable>(path: String, payload: some Encodable) async throws -> T {
        _ = try await request("POST", path: path, body: JSONEncoder().encode(payload))
        for attempt in 0..<exchangeAttempts {
            let data = try await request("GET", path: path)
            if !data.isEmpty {
                let wrapper = try decode(ExchangeResponse.self, from: data)
                if let value = wrapper.exchangeResponse, !value.isEmpty {
                    return try decode(T.self, from: Data(value.utf8))
                }
            }
            if attempt + 1 < exchangeAttempts { try await Task.sleep(for: exchangeInterval) }
        }
        throw XHomeError.exchangeTimedOut
    }

    private func sessionPath(_ id: String) throws -> String {
        guard !id.isEmpty,
              id.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
              }) else { throw XHomeError.invalidSession }
        return Self.root + "/" + id
    }

    private func request(
        _ method: String,
        path: String,
        body: Data? = nil,
        query: String? = nil,
        device: String? = nil
    ) async throws -> Data {
        try Task.checkCancellation()
        let token = try await streamingToken()
        try Task.checkCancellation()
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw XHomeError.invalidToken
        }
        guard var fields = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw XHomeError.invalidEndpoint
        }
        fields.path = path
        fields.query = query
        guard let url = fields.url else { throw XHomeError.invalidEndpoint }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(device, forHTTPHeaderField: "X-MS-Device-Info")
        let (data, status) = try await transport(request)
        try Task.checkCancellation()
        guard (200..<300).contains(status) else { throw XHomeError.httpStatus(status) }
        return status == 204 ? Data() : data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) }
        catch { throw XHomeError.malformedReply(String(describing: T.self)) }
    }

    private static let deviceProfile = #"{"hw":{"make":"Microsoft","model":"unknown","sdktype":"web"},"os":{"name":"windows","ver":"22631.2715","platform":"desktop"},"displayInfo":{"dimensions":{"widthInPixels":1920,"heightInPixels":1080},"pixelDensity":{"dpiX":1,"dpiY":1}},"browser":{"browserName":"chrome","browserVersion":"130.0"}}"#
    private static let playDevice = #"{"appInfo":{"env":{"clientAppId":"www.xbox.com","clientAppType":"browser","clientAppVersion":"26.1.97","clientSdkVersion":"10.3.7","httpEnvironment":"prod","sdkInstallId":""}},"dev":\#(deviceProfile)}"#
}

final class RefuseRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct ConsoleResults: Decodable { let results: [XHomeConsole] }
private struct PlayResponse: Decodable { let sessionPath: String }
private struct StateResponse: Decodable {
    let state: String
    let safeCode: String?

    private enum Keys: String, CodingKey { case state, errorDetails, code }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        state = try fields.decode(String.self, forKey: .state)
        let details = try? fields.nestedContainer(keyedBy: Keys.self, forKey: .errorDetails)
        if let number = try? details?.decode(Int.self, forKey: .code) {
            safeCode = String(number)
        } else if let code = try? details?.decode(String.self, forKey: .code),
                  code.range(of: #"^[A-Za-z0-9_.-]{1,48}$"#, options: .regularExpression) != nil {
            safeCode = code
        } else {
            safeCode = nil
        }
    }
}
private struct ConnectRequest: Encodable { let userToken: String }
private struct ExchangeResponse: Decodable { let exchangeResponse: String? }
private struct SDPAnswer: Decodable { let sdp: String }

private struct PlayRequest: Encodable {
    let serverId: String
    let settings: Settings
    let titleId = ""
    let systemUpdateGroup = ""
    let clientSessionId = ""
    let fallbackRegionNames: [String] = []

    struct Settings: Encodable {
        let locale: String
        let nanoVersion = "V3;WebrtcTransport.dll"
        let enableTextToSpeech = false
        let highContrast = 0
        let useIceConnection = false
        let timezoneOffsetMinutes = TimeZone.current.secondsFromGMT() / 60
        let sdkType = "web"
        let osName = "windows"
    }
}

private struct ICERequest: Encodable {
    let messageType = "iceCandidate"
    let candidate: [XHomeICECandidate]
}

private struct SDPOffer: Encodable {
    let messageType = "offer"
    let sdp: String
    let configuration = Configuration()

    struct Configuration: Encodable {
        let chatConfiguration = ChatConfiguration()
        let chat = Versions(maxVersion: 1)
        let control = Versions(maxVersion: 3)
        let input = Versions(maxVersion: 8)
        let message = Versions(maxVersion: 1)
    }

    struct Versions: Encodable {
        let minVersion = 1
        let maxVersion: Int
    }

    struct ChatConfiguration: Encodable {
        let bytesPerSample = 2
        let expectedClipDurationMs = 20
        let format = Format()
        let numChannels = 1
        let sampleFrequencyHz = 24_000
    }

    struct Format: Encodable {
        let codec = "opus"
        let container = "webm"
    }
}
