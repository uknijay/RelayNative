import Foundation

public enum LoginFailure: Error, Sendable {
    case registration, expired, refused, service, malformed
}

public struct DeviceLogin: Sendable {
    private let client: String
    private let transport: XHomeService.Transport
    private let pause: @Sendable (Int) async throws -> Void

    public init(clientID: UUID) {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: RefuseRedirects(), delegateQueue: nil)
        self.init(clientID: clientID, transport: { req in
            let (data,response) = try await session.data(for:req)
            return (data,(response as? HTTPURLResponse)?.statusCode ?? 0)
        }, pause: { try await Task.sleep(for:.seconds($0)) })
    }

    init(clientID: UUID, transport: @escaping XHomeService.Transport,
         pause: @escaping @Sendable (Int) async throws -> Void) {
        client = clientID.uuidString.lowercased()
        self.transport = transport
        self.pause = pause
    }

    private enum Endpoint: String {
        case device = "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode"
        case poll = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
        case transfer = "https://login.live.com/oauth20_token.srf"
    }
    private struct Response: Decodable {
        var user_code, device_code, access_token, refresh_token, error: String?
        var expires_in, interval: Int?
    }
    private func post(_ endpoint: Endpoint, _ fields: [String:String]) async throws -> Response {
        try Task.checkCancellation()
        var req = URLRequest(url:URL(string:endpoint.rawValue)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        let form = fields.merging(["client_id":client]) { _,new in new }
        req.httpBody = Data(form.map { key,value in
            key + "=" + value.addingPercentEncoding(withAllowedCharacters:.alphanumerics)!
        }.joined(separator:"&").utf8)
        let (data,status) = try await transport(req)
        try Task.checkCancellation()
        guard [200,400,401].contains(status),
              let result = try? JSONDecoder().decode(Response.self,from:data),
              status == 200 || result.error != nil else { throw LoginFailure.service }
        switch result.error {
        case nil: break
        case "invalid_client","unauthorized_client","invalid_scope": throw LoginFailure.registration
        case "authorization_pending","slow_down": guard endpoint == .poll else { throw LoginFailure.service }
        case "expired_token": throw LoginFailure.expired
        default: throw LoginFailure.refused
        }
        return result
    }

    func authorize(show: @Sendable (String) async -> Void) async throws -> (String,String) {
        let request = try await post(.device,["scope":"XboxLive.signin offline_access"])
        guard let code = request.user_code, !code.isEmpty, code.count <= 32,
              let device = request.device_code, !device.isEmpty,
              let ttl = request.expires_in, (1...3600).contains(ttl) else { throw LoginFailure.malformed }
        let deadline = ContinuousClock.now.advanced(by:.seconds(ttl))
        var seconds = max(1,request.interval ?? 5)
        await show(code)
        while seconds <= ttl {
            try Task.checkCancellation()
            try await pause(seconds)
            guard ContinuousClock.now < deadline else { break }
            let result = try await post(.poll,["device_code":device,"grant_type":"urn:ietf:params:oauth:grant-type:device_code"])
            if result.error == "slow_down" { seconds += 5; continue }
            if result.error == "authorization_pending" { continue }
            guard let access = result.access_token, !access.isEmpty,
                  let refresh = result.refresh_token, !refresh.isEmpty else { throw LoginFailure.malformed }
            return (access,refresh)
        }
        throw LoginFailure.expired
    }

    func renew(_ token:String) async throws -> (String,String) {
        let result = try await post(.poll,["grant_type":"refresh_token","refresh_token":token])
        guard let access = result.access_token, !access.isEmpty else { throw LoginFailure.refused }
        let next = result.refresh_token ?? token
        guard !next.isEmpty else { throw LoginFailure.malformed }
        return (access,next)
    }

    public func signIn(saved:String? = nil, save:(@Sendable (String) throws -> Void)? = nil, show: @Sendable (String) async -> Void) async throws -> XHomeService {
        let (access,refresh): (String,String)
        if let saved { (access,refresh) = try await renew(saved) }
        else { (access,refresh) = try await authorize(show:show) }
        try Task.checkCancellation()
        try save?(refresh)
        return try await XboxExchange.service(accessToken:access) {
            let reply = try await post(.transfer,[
                "grant_type":"refresh_token","refresh_token":refresh,
                "scope":"service::http://Passport.NET/purpose::PURPOSE_XBOX_CLOUD_CONSOLE_TRANSFER_TOKEN"])
            guard let token = reply.access_token, !token.isEmpty else { throw LoginFailure.malformed }
            return token
        }
    }
}
