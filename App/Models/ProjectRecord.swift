import Foundation
import SwiftData

/// SwiftData metadata index entry paired with a `.inwentaryzator` JSON+Photos bundle on disk.
@Model
final class ProjectRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var clientName: String
    var projectAddress: String
    var roomCount: Int
    var totalAreaSqM: Double
    var modifiedAt: Date

    init(
        id: UUID,
        name: String,
        clientName: String = "",
        projectAddress: String = "",
        roomCount: Int = 0,
        totalAreaSqM: Double = 0,
        modifiedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.clientName = clientName
        self.projectAddress = projectAddress
        self.roomCount = roomCount
        self.totalAreaSqM = totalAreaSqM
        self.modifiedAt = modifiedAt
    }
}
