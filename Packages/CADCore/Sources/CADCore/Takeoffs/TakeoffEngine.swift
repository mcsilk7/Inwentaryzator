import Foundation

/// Configurable unit pricing catalog for takeoff/BOM estimation.
public struct PricingCatalog: Codable, Sendable, Hashable {
    public var currencyCode: String
    /// Price per square meter of floor area, keyed by `Room.floorMaterial`.
    public var floorPricePerSqM: [String: Double]
    /// Default floor price per m^2 if material is not listed.
    public var defaultFloorPricePerSqM: Double
    /// Price per linear meter of wall, keyed by `Wall.materialName`.
    public var wallPricePerMeter: [String: Double]
    /// Default wall price per linear meter if material is not listed.
    public var defaultWallPricePerMeter: Double
    /// Price per opening unit, keyed by `Opening.Kind.rawValue`.
    public var openingUnitPrice: [String: Double]
    /// Price per symbol unit, keyed by `Symbol.Kind.rawValue`.
    public var symbolUnitPrice: [String: Double]

    public init(
        currencyCode: String = "PLN",
        floorPricePerSqM: [String: Double] = [
            "Hardwood": 180.0,
            "Tile": 150.0,
            "Carpet": 90.0
        ],
        defaultFloorPricePerSqM: Double = 140.0,
        wallPricePerMeter: [String: Double] = [
            "Drywall": 220.0,
            "Brick": 340.0,
            "Concrete": 410.0
        ],
        defaultWallPricePerMeter: Double = 220.0,
        openingUnitPrice: [String: Double] = [
            Opening.Kind.singleDoor.rawValue: 1200.0,
            Opening.Kind.doubleDoor.rawValue: 2200.0,
            Opening.Kind.slidingDoor.rawValue: 1850.0,
            Opening.Kind.window.rawValue: 1600.0,
            Opening.Kind.floorToCeilingWindow.rawValue: 2800.0,
            Opening.Kind.archway.rawValue: 450.0
        ],
        symbolUnitPrice: [String: Double] = [
            Symbol.Kind.powerOutlet.rawValue: 120.0,
            Symbol.Kind.doubleOutlet.rawValue: 160.0,
            Symbol.Kind.lightSwitch.rawValue: 110.0,
            Symbol.Kind.ceilingLight.rawValue: 250.0,
            Symbol.Kind.distributionPanel.rawValue: 1500.0,
            Symbol.Kind.sink.rawValue: 850.0,
            Symbol.Kind.toilet.rawValue: 950.0,
            Symbol.Kind.shower.rawValue: 1900.0,
            Symbol.Kind.bathtub.rawValue: 2400.0,
            Symbol.Kind.radiator.rawValue: 750.0
        ]
    ) {
        self.currencyCode = currencyCode
        self.floorPricePerSqM = floorPricePerSqM
        self.defaultFloorPricePerSqM = defaultFloorPricePerSqM
        self.wallPricePerMeter = wallPricePerMeter
        self.defaultWallPricePerMeter = defaultWallPricePerMeter
        self.openingUnitPrice = openingUnitPrice
        self.symbolUnitPrice = symbolUnitPrice
    }
}

/// Single line item in an inventory Bill of Materials (BOM).
public struct TakeoffLineItem: Identifiable, Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, Hashable {
        case flooring = "Flooring"
        case walls = "Walls"
        case openings = "Openings"
        case symbols = "Symbols & MEP"
    }

    public var id: String
    public var category: Category
    public var name: String
    public var quantity: Double
    public var unit: String
    public var unitPrice: Double

    public var totalPrice: Double {
        quantity * unitPrice
    }

    public init(
        id: String,
        category: Category,
        name: String,
        quantity: Double,
        unit: String,
        unitPrice: Double
    ) {
        self.id = id
        self.category = category
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.unitPrice = unitPrice
    }
}

/// Aggregated BOM summary for a `CADDocument` or `CADGraph`.
public struct TakeoffSummary: Codable, Sendable, Hashable {
    public var currencyCode: String
    public var totalFloorAreaSqM: Double
    public var totalWallLengthMeters: Double
    public var totalWallSurfaceAreaSqM: Double
    public var items: [TakeoffLineItem]

    public var grandTotalCost: Double {
        items.reduce(0.0) { $0 + $1.totalPrice }
    }

    public init(
        currencyCode: String,
        totalFloorAreaSqM: Double,
        totalWallLengthMeters: Double,
        totalWallSurfaceAreaSqM: Double,
        items: [TakeoffLineItem]
    ) {
        self.currencyCode = currencyCode
        self.totalFloorAreaSqM = totalFloorAreaSqM
        self.totalWallLengthMeters = totalWallLengthMeters
        self.totalWallSurfaceAreaSqM = totalWallSurfaceAreaSqM
        self.items = items
    }
}

/// Calculates quantities (m², linear meters, unit counts) and costs from a `CADGraph`.
public enum TakeoffEngine {
    public static func calculate(
        graph: CADGraph,
        catalog: PricingCatalog = PricingCatalog()
    ) -> TakeoffSummary {
        var items: [TakeoffLineItem] = []

        // 1. Floor area grouped by material.
        var floorByMaterial: [String: Double] = [:]
        var totalFloorArea = 0.0
        for room in graph.rooms.values {
            floorByMaterial[room.floorMaterial, default: 0.0] += room.area
            totalFloorArea += room.area
        }
        for (material, area) in floorByMaterial.sorted(by: { $0.key < $1.key }) where area > 1e-6 {
            let price = catalog.floorPricePerSqM[material] ?? catalog.defaultFloorPricePerSqM
            items.append(
                TakeoffLineItem(
                    id: "floor_\(material)",
                    category: .flooring,
                    name: "Flooring: \(material)",
                    quantity: area,
                    unit: "m²",
                    unitPrice: price
                )
            )
        }

        // 2. Walls grouped by material (linear meters + net surface area).
        var wallLengthByMaterial: [String: Double] = [:]
        var totalWallLen = 0.0
        var totalWallSurface = 0.0
        for wall in graph.walls.values {
            let len = graph.wallLength(wall.id)
            guard len > 1e-6 else { continue }
            wallLengthByMaterial[wall.materialName, default: 0.0] += len
            totalWallLen += len
            let openingsArea = graph.openings(onWall: wall.id).reduce(0.0) { $0 + ($1.width * $1.height) }
            let netOneSide = max(0.0, len * wall.height - openingsArea)
            totalWallSurface += netOneSide * 2.0
        }
        for (material, length) in wallLengthByMaterial.sorted(by: { $0.key < $1.key }) where length > 1e-6 {
            let price = catalog.wallPricePerMeter[material] ?? catalog.defaultWallPricePerMeter
            items.append(
                TakeoffLineItem(
                    id: "wall_\(material)",
                    category: .walls,
                    name: "Wall: \(material)",
                    quantity: length,
                    unit: "m",
                    unitPrice: price
                )
            )
        }

        // 3. Openings grouped by kind.
        var openingCounts: [Opening.Kind: Int] = [:]
        for opening in graph.openings.values {
            openingCounts[opening.kind, default: 0] += 1
        }
        for (kind, count) in openingCounts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let price = catalog.openingUnitPrice[kind.rawValue] ?? 0.0
            items.append(
                TakeoffLineItem(
                    id: "opening_\(kind.rawValue)",
                    category: .openings,
                    name: "Opening: \(kind.rawValue)",
                    quantity: Double(count),
                    unit: "pcs",
                    unitPrice: price
                )
            )
        }

        // 4. Symbols grouped by kind.
        var symbolCounts: [Symbol.Kind: Int] = [:]
        for symbol in graph.symbols.values {
            symbolCounts[symbol.kind, default: 0] += 1
        }
        for (kind, count) in symbolCounts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let price = catalog.symbolUnitPrice[kind.rawValue] ?? 0.0
            items.append(
                TakeoffLineItem(
                    id: "symbol_\(kind.rawValue)",
                    category: .symbols,
                    name: "Symbol: \(kind.rawValue)",
                    quantity: Double(count),
                    unit: "pcs",
                    unitPrice: price
                )
            )
        }

        return TakeoffSummary(
            currencyCode: catalog.currencyCode,
            totalFloorAreaSqM: totalFloorArea,
            totalWallLengthMeters: totalWallLen,
            totalWallSurfaceAreaSqM: totalWallSurface,
            items: items
        )
    }
}
