import Foundation
import RedCubeCore

/// Appends rounds and alerts as JSON lines when REDCUBE_LOG names a file. Used for live checks only.
@MainActor final class EventLog {
    private let handle: FileHandle

    init?(path: String?) {
        guard let path else { return nil }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let handle = FileHandle(forWritingAtPath: path) else { return nil }
        _ = try? handle.seekToEnd()
        self.handle = handle
    }

    func round(_ round: Round) {
        write(["round": round.cells.map { ["name": $0.name, "health": "\($0.outcome.health)", "text": Texts.shared.cell($0)] }])
    }

    func alert(_ alert: Texts.Alert) { write(["alert": alert.title, "body": alert.body]) }

    private func write(_ fields: [String: Any]) {
        let line = fields.merging(["time": Date().ISO8601Format()]) { a, _ in a }
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        try? handle.write(contentsOf: data + Data("\n".utf8))
    }
}
