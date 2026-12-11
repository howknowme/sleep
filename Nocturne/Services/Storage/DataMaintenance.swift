import Foundation
import SwiftData

/// Housekeeping run at launch and from Settings.
@MainActor
enum DataMaintenance {
    /// Closes nights left open if the app was terminated mid-recording.
    static func closeOrphanedNights(in context: ModelContext, except activeID: UUID?) {
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.end == nil })
        guard let open = try? context.fetch(descriptor) else { return }
        for night in open where night.id != activeID {
            night.end = night.effectiveEnd
            night.endReason = .appTerminated
        }
        try? context.save()
    }

    /// Deletes non-favourite clips older than `days`, and nights left empty. `days == 0` keeps everything.
    static func applyRetention(days: Int, in context: ModelContext, now: Date = .now) {
        guard days > 0 else { return }
        let cutoff = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.start < cutoff })
        guard let old = try? context.fetch(descriptor) else { return }
        for night in old where night.end != nil {
            for event in night.events where !event.isFavorite {
                ClipStore.deleteClip(relativePath: event.clipPath)
                context.delete(event)
            }
            if night.events.allSatisfy({ !$0.isFavorite }) {
                ClipStore.deleteNightFolder(night.id)
                context.delete(night)
            }
        }
        try? context.save()
    }

    static func delete(_ event: SoundEvent, in context: ModelContext) {
        ClipStore.deleteClip(relativePath: event.clipPath)
        context.delete(event)
        try? context.save()
    }

    static func delete(_ night: Night, in context: ModelContext) {
        ClipStore.deleteNightFolder(night.id)
        context.delete(night)
        try? context.save()
    }

    static func deleteEverything(in context: ModelContext) {
        try? context.delete(model: SoundEvent.self)
        try? context.delete(model: Night.self)
        try? context.save()
        ClipStore.deleteAll()
    }
}

/// Packs all clips into a zip with readable names and a CSV index.
enum ExportService {
    struct Item: Sendable {
        let source: URL
        let name: String
        let csvLine: String
    }

    enum ExportError: LocalizedError {
        case nothingToExport
        var errorDescription: String? { L("There are no clips to export yet.") }
    }

    @MainActor
    static func items(from nights: [Night]) -> [Item] {
        let nameFormatter = DateFormatter()
        nameFormatter.locale = Locale(identifier: "en_US_POSIX")
        nameFormatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let iso = ISO8601DateFormatter()
        var items: [Item] = []
        for night in nights {
            for event in night.sortedEvents {
                guard let url = event.clipURL, FileManager.default.fileExists(atPath: url.path) else { continue }
                let name = "\(nameFormatter.string(from: event.start)) \(event.category.title).m4a"
                    .replacingOccurrences(of: "/", with: "-")
                let transcript = (event.transcript ?? "").replacingOccurrences(of: "\"", with: "\"\"")
                let line = "\"\(name)\",\(iso.string(from: event.start)),\(event.category.rawValue),"
                    + "\(String(format: "%.1f", event.duration)),\(String(format: "%.2f", event.confidence)),"
                    + "\(event.isFavorite),\"\(transcript)\""
                items.append(Item(source: url, name: name, csvLine: line))
            }
        }
        return items
    }

    /// Runs off the main actor. Returns the URL of a zip in the temporary directory.
    static func makeArchive(_ items: [Item]) async throws -> URL {
        guard !items.isEmpty else { throw ExportError.nothingToExport }
        return try await Task.detached(priority: .userInitiated) {
            try buildArchive(items)
        }.value
    }

    private static func buildArchive(_ items: [Item]) throws -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("Nocturne Export", isDirectory: true)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var used = Set<String>()
        var csv = "file,start,category,duration_s,confidence,favorite,transcript\n"
        for item in items {
            var name = item.name
            var suffix = 2
            while used.contains(name) {
                name = item.name.replacingOccurrences(of: ".m4a", with: " \(suffix).m4a")
                suffix += 1
            }
            used.insert(name)
            try fm.copyItem(at: item.source, to: staging.appendingPathComponent(name))
            csv += item.csvLine + "\n"
        }
        try csv.write(to: staging.appendingPathComponent("events.csv"), atomically: true, encoding: .utf8)

        let destination = fm.temporaryDirectory.appendingPathComponent("Nocturne-clips.zip")
        try? fm.removeItem(at: destination)

        var coordinatorError: NSError?
        var copyError: (any Error)?
        // NSFileCoordinator's `.forUploading` produces a zip of a directory — no third-party code needed.
        NSFileCoordinator().coordinate(readingItemAt: staging, options: [.forUploading], error: &coordinatorError) { zipURL in
            do { try fm.copyItem(at: zipURL, to: destination) } catch { copyError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
        return destination
    }
}
