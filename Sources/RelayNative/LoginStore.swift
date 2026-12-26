import Foundation
import Security

struct LoginStore: Sendable {
    let id: UUID
    enum Failure: Error { case keychain, missing }
    private var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"io.github.uknijay.relaynative.microsoft",
         kSecAttrAccount as String:id.uuidString]
    }
    func read() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary,&item)
        if status == errSecItemNotFound { throw Failure.missing }
        guard status == errSecSuccess,
              let data = item as? Data, let token = String(data:data,encoding:.utf8),
              !token.isEmpty else { throw Failure.keychain }
        return token
    }
    func save(_ value:String) throws {
        let fields = [kSecValueData as String:Data(value.utf8)]
        let status = SecItemAdd(query.merging(fields) { _,v in v } as CFDictionary,nil)
        if status == errSecSuccess { return }
        guard status == errSecDuplicateItem,
              SecItemUpdate(query as CFDictionary,fields as CFDictionary) == errSecSuccess else { throw Failure.keychain }
    }
    func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain }
    }
}
