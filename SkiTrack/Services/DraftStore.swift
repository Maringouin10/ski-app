import Foundation
import SkiCore

/// Sauvegarde régulière de la séance en cours, pour ne rien perdre si l'app
/// est fermée par le système ou plante en pleine journée.
struct DraftStore {
    private var url: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return directory.appendingPathComponent("recording-draft.json")
    }

    func save(_ points: [TrackPoint]) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? TrackCoding.encode(points).write(to: url, options: .atomic)
    }

    func load() -> [TrackPoint] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return TrackCoding.decode(data)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
