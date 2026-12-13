import CryptoKit
import Foundation

public struct LicenseInfo: Codable, Equatable {
    public var email: String
    public var edition: String
    public var issued: Date
    public init(email: String, edition: String, issued: Date) {
        self.email = email
        self.edition = edition
        self.issued = issued
    }
}

/// License keys look like `NW1.<payload>.<signature>` (base64url). The payload is JSON,
/// signed with Ed25519. Checking needs only the public key, so it works offline.
public enum License {
    public static let publicKey = "GhgzCnTM3z9kUUSx8Vav6ICmGXQ4QJq4kkKqcKBNsMU="
    public static let prefix = "NW1"

    public static func verify(_ key: String, publicKey: String = License.publicKey) -> LicenseInfo? {
        let parts = key.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 3, parts[0] == prefix,
              let payload = decode(String(parts[1])), let sig = decode(String(parts[2])),
              let pkData = Data(base64Encoded: publicKey),
              let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: pkData),
              pk.isValidSignature(sig, for: payload) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(LicenseInfo.self, from: payload)
    }

    /// Used by the license tool (needs the private key, which is not in this repo).
    public static func sign(_ info: LicenseInfo, privateKey: String) throws -> String {
        guard let raw = Data(base64Encoded: privateKey.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CocoaError(.coderInvalidValue)
        }
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        let payload = try enc.encode(info)
        return "\(prefix).\(encode(payload)).\(encode(try key.signature(for: payload)))"
    }

    static func encode(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}
