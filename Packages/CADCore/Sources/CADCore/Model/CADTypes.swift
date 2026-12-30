import Foundation

/// Platform-independent RGBA color (components in `[0, 1]`).
public struct CADColor: Codable, Sendable, Hashable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let black = CADColor(r: 0.10, g: 0.12, b: 0.16, a: 1.0)
    public static let wallFill = CADColor(r: 0.22, g: 0.26, b: 0.32, a: 1.0)
    public static let doorGreen = CADColor(r: 0.09, g: 0.64, b: 0.29, a: 1.0)
    public static let windowBlue = CADColor(r: 0.15, g: 0.39, b: 0.92, a: 1.0)
    public static let electricalAmber = CADColor(r: 0.85, g: 0.47, b: 0.02, a: 1.0)
    public static let plumbingCyan = CADColor(r: 0.03, g: 0.57, b: 0.70, a: 1.0)
    public static let furnitureSlate = CADColor(r: 0.39, g: 0.45, b: 0.55, a: 1.0)
    public static let annotationRed = CADColor(r: 0.86, g: 0.15, b: 0.15, a: 1.0)
    public static let roomTint = CADColor(r: 0.23, g: 0.51, b: 0.96, a: 0.10)
}

/// Display & export unit system. Internal CADCore geometry always remains in meters.
public enum UnitSystem: String, Codable, Sendable, Hashable, CaseIterable {
    case meters
    case centimeters
    case millimeters

    public var scaleFromMeters: Double {
        switch self {
        case .meters: return 1.0
        case .centimeters: return 100.0
        case .millimeters: return 1000.0
        }
    }

    public var suffix: String {
        switch self {
        case .meters: return "m"
        case .centimeters: return "cm"
        case .millimeters: return "mm"
        }
    }

    public func formatLength(_ meters: Double) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        switch self {
        case .meters:
            return String(format: "%.2f m", locale: locale, meters)
        case .centimeters:
            return String(format: "%.1f cm", locale: locale, meters * 100.0)
        case .millimeters:
            return String(format: "%.0f mm", locale: locale, meters * 1000.0)
        }
    }

    public func formatArea(_ squareMeters: Double) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        return String(format: "%.2f m²", locale: locale, squareMeters)
    }
}

/// Drawing metadata shown in PDF title blocks and project lists.
public struct DrawingMetadata: Codable, Sendable, Hashable {
    public var clientName: String
    public var projectAddress: String
    public var authorName: String
    public var scaleLabel: String
    public var notes: String

    public init(
        clientName: String = "",
        projectAddress: String = "",
        authorName: String = "",
        scaleLabel: String = "1:50",
        notes: String = ""
    ) {
        self.clientName = clientName
        self.projectAddress = projectAddress
        self.authorName = authorName
        self.scaleLabel = scaleLabel
        self.notes = notes
    }
}
