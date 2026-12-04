// Writes one code-signing identity (certificate + private key), found by name in the login
// keychain, to a PKCS#12 file encrypted with $P12_PASS. macOS asks you to allow the export.
// usage: swift scripts/export-identity.swift "<name>" <out.p12>
import Foundation
import Security

let args = CommandLine.arguments
guard args.count == 3, let pass = ProcessInfo.processInfo.environment["P12_PASS"], !pass.isEmpty else {
    FileHandle.standardError.write("usage: P12_PASS=… export-identity.swift <name> <out.p12>\n".data(using: .utf8)!); exit(2)
}
var login: SecKeychain?
SecKeychainOpen(NSHomeDirectory() + "/Library/Keychains/login.keychain-db", &login)
var found: CFTypeRef?
let q: [String: Any] = [kSecClass as String: kSecClassIdentity, kSecAttrLabel as String: args[1],
                        kSecMatchSearchList as String: [login!], kSecMatchLimit as String: kSecMatchLimitAll,
                        kSecReturnRef as String: true]
guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let ids = found as? [SecIdentity], ids.count == 1 else {
    FileHandle.standardError.write("expected exactly one identity named \(args[1]) in the login keychain\n".data(using: .utf8)!); exit(1)
}
var params = SecItemImportExportKeyParameters()
params.version = UInt32(SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION)
params.passphrase = Unmanaged.passRetained(pass as CFString)
var data: CFData?
let status = SecItemExport(ids[0], .formatPKCS12, [], &params, &data)
guard status == errSecSuccess, let data else {
    FileHandle.standardError.write("export failed: \(status)\n".data(using: .utf8)!); exit(1)
}
FileManager.default.createFile(atPath: args[2], contents: data as Data, attributes: [.posixPermissions: 0o600])
