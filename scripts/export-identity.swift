// Writes one code-signing identity (certificate + private key), found by its certificate's
// SHA-1 fingerprint in the login keychain, to a PKCS#12 file encrypted with $P12_PASS.
// macOS asks you to allow the export.
// usage: swift scripts/export-identity.swift <sha1> <out.p12>
import CryptoKit
import Foundation
import Security

let args = CommandLine.arguments
guard args.count == 3, let pass = ProcessInfo.processInfo.environment["P12_PASS"], !pass.isEmpty else {
    FileHandle.standardError.write("usage: P12_PASS=… export-identity.swift <sha1> <out.p12>\n".data(using: .utf8)!); exit(2)
}
var login: SecKeychain?
SecKeychainOpen(NSHomeDirectory() + "/Library/Keychains/login.keychain-db", &login)
var found: CFTypeRef?
let q: [String: Any] = [kSecClass as String: kSecClassIdentity, kSecMatchSearchList as String: [login!],
                        kSecMatchLimit as String: kSecMatchLimitAll, kSecReturnRef as String: true]
SecItemCopyMatching(q as CFDictionary, &found)
let ids = (found as? [SecIdentity] ?? []).filter { id in
    var cert: SecCertificate?
    guard SecIdentityCopyCertificate(id, &cert) == errSecSuccess, let cert else { return false }
    let sha1 = Insecure.SHA1.hash(data: SecCertificateCopyData(cert) as Data).map { String(format: "%02X", $0) }.joined()
    return sha1 == args[1].uppercased()
}
guard ids.count == 1 else {
    FileHandle.standardError.write("no identity with certificate SHA-1 \(args[1]) in the login keychain\n".data(using: .utf8)!); exit(1)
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
