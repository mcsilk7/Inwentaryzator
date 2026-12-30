import Foundation

/// Versioned root document persisted as a JSON file inside a `.inwentaryzator` project package.
public struct CADDocument: Identifiable, Codable, Sendable, Hashable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var unitSystem: UnitSystem
    public var metadata: DrawingMetadata
    public var graph: CADGraph
    public var pricingCatalog: PricingCatalog

    public init(
        schemaVersion: Int = CADDocument.currentSchemaVersion,
        id: UUID = UUID(),
        name: String = "Untitled Project",
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        unitSystem: UnitSystem = .meters,
        metadata: DrawingMetadata = DrawingMetadata(),
        graph: CADGraph = CADGraph(),
        pricingCatalog: PricingCatalog = PricingCatalog()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.unitSystem = unitSystem
        self.metadata = metadata
        self.graph = graph
        self.pricingCatalog = pricingCatalog
    }

    public func encodeJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decodeJSON(from data: Data) throws -> CADDocument {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CADDocument.self, from: data)
    }
}
