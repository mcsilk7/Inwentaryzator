import Foundation
import CADCore

/// Lightweight project summary returned when listing persisted `.inwentaryzator` project bundles.
public struct ProjectBundleSummary: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let name: String
    public let modifiedAt: Date
    public let roomCount: Int
    public let totalAreaSqM: Double
    public let bundleURL: URL

    public init(
        id: UUID,
        name: String,
        modifiedAt: Date,
        roomCount: Int,
        totalAreaSqM: Double,
        bundleURL: URL
    ) {
        self.id = id
        self.name = name
        self.modifiedAt = modifiedAt
        self.roomCount = roomCount
        self.totalAreaSqM = totalAreaSqM
        self.bundleURL = bundleURL
    }
}

/// Manages versioned `.inwentaryzator` document package directories on disk (`document.json` + `history.json` + `Photos/`).
public final class ProjectBundleStore: Sendable {
    public let rootDirectory: URL

    public init(rootDirectory: URL? = nil) {
        if let rootDirectory {
            self.rootDirectory = rootDirectory
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.rootDirectory = docs.appendingPathComponent("InwentaryzatorProjects", isDirectory: true)
        }
    }

    public func bundleURL(for id: UUID) -> URL {
        rootDirectory.appendingPathComponent("\(id.uuidString).inwentaryzator", isDirectory: true)
    }

    public func photosDirectory(for id: UUID) -> URL {
        bundleURL(for: id).appendingPathComponent("Photos", isDirectory: true)
    }

    /// Saves a `CADDocument` (and optional `CommandStack`) atomically inside its project package.
    public func save(document: CADDocument, commandStack: CommandStack? = nil) throws {
        let fm = FileManager.default
        let bundle = bundleURL(for: document.id)
        try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
        try fm.createDirectory(at: photosDirectory(for: document.id), withIntermediateDirectories: true)

        var stamped = document
        stamped.modifiedAt = Date()
        let docData = try stamped.encodeJSON()
        try docData.write(to: bundle.appendingPathComponent("document.json"), options: .atomic)

        if let commandStack {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let stackData = try encoder.encode(commandStack)
            try stackData.write(to: bundle.appendingPathComponent("history.json"), options: .atomic)
        }
    }

    /// Loads a `CADDocument` and its optional `CommandStack` from disk.
    public func load(id: UUID) throws -> (document: CADDocument, commandStack: CommandStack) {
        let bundle = bundleURL(for: id)
        let docData = try Data(contentsOf: bundle.appendingPathComponent("document.json"))
        let doc = try CADDocument.decodeJSON(from: docData)

        let historyURL = bundle.appendingPathComponent("history.json")
        let stack: CommandStack
        if FileManager.default.fileExists(atPath: historyURL.path),
           let stackData = try? Data(contentsOf: historyURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            stack = (try? decoder.decode(CommandStack.self, from: stackData)) ?? CommandStack()
        } else {
            stack = CommandStack()
        }

        return (doc, stack)
    }

    /// Lists all persisted projects sorted by most recently modified first.
    public func listProjects() -> [ProjectBundleSummary] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var summaries: [ProjectBundleSummary] = []
        for url in entries where url.pathExtension == "inwentaryzator" {
            let docURL = url.appendingPathComponent("document.json")
            guard let data = try? Data(contentsOf: docURL),
                  let doc = try? CADDocument.decodeJSON(from: data) else { continue }
            let area = doc.graph.rooms.values.reduce(0.0) { $0 + $1.area }
            summaries.append(
                ProjectBundleSummary(
                    id: doc.id,
                    name: doc.name,
                    modifiedAt: doc.modifiedAt,
                    roomCount: doc.graph.rooms.count,
                    totalAreaSqM: area,
                    bundleURL: url
                )
            )
        }

        return summaries.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    public func delete(id: UUID) throws {
        let url = bundleURL(for: id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Stores a photo attachment inside the project package's `Photos/` folder and returns its filename.
    @discardableResult
    public func savePhoto(data: Data, filename: String = "\(UUID().uuidString).jpg", forProjectID id: UUID) throws -> String {
        let dir = photosDirectory(for: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent(filename), options: .atomic)
        return filename
    }

    public func loadPhoto(filename: String, forProjectID id: UUID) throws -> Data {
        try Data(contentsOf: photosDirectory(for: id).appendingPathComponent(filename))
    }
}
