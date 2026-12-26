import Foundation

public enum XboxExchangeError: Error, Equatable, Sendable {
    case invalidAccessToken
    case requestFailed
    case httpStatus(Int)
    case invalidResponse
    case missingRegion
}

public enum XboxExchange {
    /// Exchanges an authorized Microsoft user access token for an xHome session client.
    /// The separate transfer token is requested by that client only when connecting.
    public static func service(
        accessToken: String,
        transferToken: @escaping XHomeService.TokenProvider
    ) async throws -> XHomeService {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: RefuseRedirects(), delegateQueue: nil)

        return try await service(accessToken: accessToken, transferToken: transferToken) { request in
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw XboxExchangeError.invalidResponse }
            return (data, http.statusCode)
        }
    }

    static func service(
        accessToken: String,
        transferToken: @escaping XHomeService.TokenProvider,
        transport: @escaping XHomeService.Transport
    ) async throws -> XHomeService {
        guard usableToken(accessToken) else { throw XboxExchangeError.invalidAccessToken }

        let user: TokenResponse = try await post(.authenticate, UserRequest(properties: .init(rpsTicket: "d=" + accessToken)), transport)
        guard usableToken(user.token) else { throw XboxExchangeError.invalidResponse }

        let xsts: TokenResponse = try await post(.authorize, XSTSRequest(properties: .init(userTokens: [user.token])), transport)
        guard usableToken(xsts.token) else { throw XboxExchangeError.invalidResponse }

        let stream: StreamResponse = try await post(.streaming, StreamingRequest(token: xsts.token), transport)
        guard usableToken(stream.gsToken) else { throw XboxExchangeError.invalidResponse }
        guard let region = stream.offeringSettings.regions.first(where: \.isDefault) else {
            throw XboxExchangeError.missingRegion
        }
        var api = try XHomeService(baseURL: region.baseUri, streamingToken: { stream.gsToken }, userToken: transferToken)
        let profile = api.profile
        api.accountList = { try await linkedConsoles(user.token, profile:profile, transport: transport) }
        return api
    }

    private struct Linked: Decodable { let result: [XHomeConsole] }
    private struct AccountTicket: Decodable {
        struct Claims: Decodable {
            struct Identity: Decodable { let uhs: String; let gtg: String? }
            let xui: [Identity]
        }
        let Token: String
        let DisplayClaims: Claims
    }

    private static func linkedConsoles(_ user: String, profile: XboxProfile, transport: XHomeService.Transport) async throws -> [XHomeConsole] {
        let payload = XSTSRequest(properties: .init(userTokens: [user]), relyingParty: "http://xboxlive.com")
        let ticket: AccountTicket = try await post(.authorize, payload, transport)
        guard let hash = ticket.DisplayClaims.xui.first?.uhs, usableToken(hash),
              usableToken(ticket.Token) else { throw XboxExchangeError.invalidResponse }
        await profile.update(ticket.DisplayClaims.xui.first?.gtg)
        let url = URL(string: "https://xccs.xboxlive.com/lists/devices?queryCurrentDevice=false&includeStorageDevices=false")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("XBL3.0 x=\(hash);\(ticket.Token)", forHTTPHeaderField: "Authorization")
        request.setValue("RemoteManagement", forHTTPHeaderField: "skillplatform")
        request.setValue("4", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data,status) = try await transport(request)
        try Task.checkCancellation()
        guard status == 200 else { throw XboxExchangeError.httpStatus(status) }
        guard let list = try? JSONDecoder().decode(Linked.self, from: data) else { throw XboxExchangeError.invalidResponse }
        return list.result
    }

    private static func usableToken(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    private static func post<Response: Decodable>(
        _ endpoint: Endpoint,
        _ payload: some Encodable,
        _ transport: XHomeService.Transport
    ) async throws -> Response {
        try Task.checkCancellation()
        guard let url = URL(string: endpoint.rawValue) else { throw XboxExchangeError.requestFailed }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(payload)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        switch endpoint {
        case .authenticate, .authorize:
            request.setValue("1", forHTTPHeaderField: "x-xbl-contract-version")
        case .streaming:
            request.setValue("XboxComBrowser", forHTTPHeaderField: "x-gssv-client")
        }

        let data: Data
        let status: Int
        do { (data, status) = try await transport(request) }
        catch {
            try Task.checkCancellation()
            if error is CancellationError { throw CancellationError() }
            throw XboxExchangeError.requestFailed
        }
        try Task.checkCancellation()
        guard (200..<300).contains(status) else { throw XboxExchangeError.httpStatus(status) }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw XboxExchangeError.invalidResponse
        }
        return response
    }

    private enum Endpoint: String {
        case authenticate = "https://user.auth.xboxlive.com/user/authenticate"
        case authorize = "https://xsts.auth.xboxlive.com/xsts/authorize"
        case streaming = "https://xhome.gssv-play-prod.xboxlive.com/v2/login/user"
    }

    private struct UserRequest: Encodable {
        let properties: Properties
        let relyingParty = "http://auth.xboxlive.com"
        let tokenType = "JWT"

        enum CodingKeys: String, CodingKey {
            case properties = "Properties", relyingParty = "RelyingParty", tokenType = "TokenType"
        }

        struct Properties: Encodable {
            let rpsTicket: String
            let authMethod = "RPS"
            let siteName = "user.auth.xboxlive.com"
            enum CodingKeys: String, CodingKey {
                case rpsTicket = "RpsTicket", authMethod = "AuthMethod", siteName = "SiteName"
            }
        }
    }

    private struct XSTSRequest: Encodable {
        let properties: Properties
        var relyingParty = "http://gssv.xboxlive.com/"
        let tokenType = "JWT"

        enum CodingKeys: String, CodingKey {
            case properties = "Properties", relyingParty = "RelyingParty", tokenType = "TokenType"
        }

        struct Properties: Encodable {
            let userTokens: [String]
            let sandboxId = "RETAIL"
            enum CodingKeys: String, CodingKey {
                case userTokens = "UserTokens", sandboxId = "SandboxId"
            }
        }
    }

    private struct StreamingRequest: Encodable {
        let token: String
        let offeringId = "xhome"
    }

    private struct TokenResponse: Decodable {
        let token: String
        enum CodingKeys: String, CodingKey { case token = "Token" }
    }

    private struct StreamResponse: Decodable, Sendable {
        let gsToken: String
        let offeringSettings: OfferingSettings

        struct OfferingSettings: Decodable, Sendable {
            let regions: [Region]
        }

        struct Region: Decodable, Sendable {
            let baseUri: URL
            let isDefault: Bool
        }
    }
}
