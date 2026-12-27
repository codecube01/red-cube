// Once per project: makes the key that signs updates, keeps it in the login keychain and prints its public half
// for Resources/Info.plist. Usage: swift scripts/update_key.swift
import CryptoKit
import Foundation

let service = "red-cube-update-key"

func security(_ arguments: [String], input: String = "") throws -> Int32 {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/security")
    process.arguments = arguments
    process.standardInput = pipe
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    pipe.fileHandleForWriting.write(Data(input.utf8))
    try pipe.fileHandleForWriting.close()
    process.waitUntilExit()
    return process.terminationStatus
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("\(text)\n".utf8))
    exit(1)
}

guard try security(["find-generic-password", "-s", service]) != 0 else {
    fail("The keychain already has \(service). Installed apps trust only that key, so it is not replaced.")
}
let key = Curve25519.Signing.PrivateKey()
// Through stdin: arguments are visible to other processes. No trusted apps, so every read asks for confirmation.
_ = try security(["-i"], input: "add-generic-password -a red-cube -s \(service) -T \"\" -w \(key.rawRepresentation.base64EncodedString())\n")
guard try security(["find-generic-password", "-s", service]) == 0 else { fail("The keychain did not take the key") }
print(key.publicKey.rawRepresentation.base64EncodedString())
