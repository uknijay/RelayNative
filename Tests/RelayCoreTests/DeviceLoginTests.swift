import Foundation
import Testing
@testable import RelayCore

private actor LoginMock {
    var delays = [Int]()
    var index = 0
    func wait(_ delay:Int) { delays.append(delay) }
    func send(_ request:URLRequest) -> (Data,Int) {
        let replies = [#"{"user_code":"TEST","device_code":"a+b","expires_in":90,"interval":3}"#,
                       #"{"error":"authorization_pending"}"#, #"{"error":"slow_down"}"#,
                       #"{"access_token":"access","refresh_token":"refresh"}"#]
        defer { index += 1 }
        guard index < replies.count else { return (Data(),500) }
        if index > 0 {
            #expect(String(decoding:request.httpBody!,as:UTF8.self).contains("device_code=a%2Bb"))
        }
        return (Data(replies[index].utf8),[200,400,400,200][index])
    }
}

@Test func loginPolling() async throws {
    let mock = LoginMock()
    let login = DeviceLogin(clientID:UUID(),transport:{ await mock.send($0) },pause:{ await mock.wait($0) })
    let pair = try await login.authorize { code in #expect(code == "TEST") }
    #expect(pair.0 == "access")
    #expect(await mock.delays == [3,3,8])
}

@Test func registrationFailure() async {
    let login = DeviceLogin(clientID:UUID(),transport:{ _ in (Data(#"{"error":"invalid_client"}"#.utf8),400) },pause:{ _ in })
    await #expect(throws:LoginFailure.registration) { _ = try await login.authorize { _ in } }
}

@Test func refreshRotatesSavedCredential() async throws {
    let login = DeviceLogin(clientID:UUID(),transport:{ request in
        #expect(request.url?.host == "login.microsoftonline.com")
        #expect(String(decoding:request.httpBody!,as:UTF8.self).contains("refresh_token=test%2Bvalue"))
        return (Data(#"{"access_token":"access","refresh_token":"rotated"}"#.utf8),200)
    },pause:{ _ in })
    let pair = try await login.renew("test+value")
    #expect(pair.1 == "rotated")
}
