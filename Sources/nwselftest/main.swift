import CryptoKit
import Foundation
import NightWorkerCore

var failed = 0
func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok    " : "FAIL  ") + what)
    if !ok { failed += 1 }
}

// DDC packets: brightness 50 is a known-good packet from the DDC/CI spec.
check(DDC.writePacket(vcp: 0x10, value: 50) == [0x84, 0x03, 0x10, 0x00, 0x32, 0x9A], "DDC write packet")
check(DDC.readRequestPacket(vcp: 0x10) == [0x82, 0x01, 0x10, 0xAC], "DDC read request packet")
var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32]
reply.append(reply.reduce(UInt8(0x50), ^))
let parsed = DDC.parseReply(reply, vcp: 0x10)
check(parsed?.current == 50 && parsed?.max == 100, "DDC reply parsed")
reply[10] ^= 1
check(DDC.parseReply(reply, vcp: 0x10) == nil, "DDC reply with bad checksum rejected")

// License keys
let key = Curve25519.Signing.PrivateKey()
let pub = key.publicKey.rawRepresentation.base64EncodedString()
let info = LicenseInfo(email: "a@example.com", edition: "pro", issued: Date(timeIntervalSince1970: 1_800_000_000))
let text = try License.sign(info, privateKey: key.rawRepresentation.base64EncodedString())
check(License.verify(text, publicKey: pub) == info, "license round trip")
check(License.verify(text) == nil, "license signed by another key rejected")
check(License.verify(text.replacingOccurrences(of: "NW1.", with: "NW1.x"), publicKey: pub) == nil, "edited license rejected")
check(License.verify("garbage", publicKey: pub) == nil, "garbage license rejected")

// Settings written by an older version still load.
let old = try JSONDecoder().decode(Settings.self, from: Data(#"{"quitApps":["com.x"]}"#.utf8))
check(old.quitApps == ["com.x"] && old.turnOffExternal && old.hotkey == .standard, "old settings file loads with defaults")

print(failed == 0 ? "All checks passed" : "\(failed) check(s) failed")
exit(failed == 0 ? 0 : 1)
