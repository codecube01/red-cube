// Writes the signed update.json for an archive. The secret key comes from stdin, in base64.
// Usage: … | swift scripts/sign_update.swift <RedCube.app> <archive.zip> <update.json>
import CryptoKit
import Foundation

struct Manifest: Encodable { let version, file: String; let size: Int; let sha256, minimumSystem: String }
struct Envelope: Encodable { let payload, signature: Data }

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("\(text)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 4 else { fail("Usage: sign_update.swift <app> <zip> <json>") }
let app = URL(filePath: arguments[1]), zip = URL(filePath: arguments[2])
guard let secret = readLine().flatMap({ Data(base64Encoded: $0) }),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: secret) else { fail("No signing key on stdin") }
guard let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
      let version = info["CFBundleShortVersionString"] as? String, let system = info["LSMinimumSystemVersion"] as? String else { fail("No Info.plist") }
// With another key every installed app would refuse the update.
guard info["RedCubeUpdateKey"] as? String == key.publicKey.rawRepresentation.base64EncodedString() else {
    fail("The key does not match RedCubeUpdateKey in the app")
}
let archive = try Data(contentsOf: zip)
let minimum = system.split(separator: ".").count == 2 ? "\(system).0" : system
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
let payload = try encoder.encode(Manifest(version: version, file: zip.lastPathComponent, size: archive.count,
                                          sha256: SHA256.hash(data: archive).map { String(format: "%02x", $0) }.joined(), minimumSystem: minimum))
try encoder.encode(Envelope(payload: payload, signature: try key.signature(for: payload))).write(to: URL(filePath: arguments[3]))
