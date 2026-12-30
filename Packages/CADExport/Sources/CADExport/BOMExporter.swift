import Foundation
import CADCore

/// Exports Bill of Materials (Takeoffs) to RFC 4180 CSV with optional UTF-8 BOM for Excel.
public enum BOMExporter {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func exportCSV(
        summary: TakeoffSummary,
        projectName: String = "",
        includeUTF8BOM: Bool = false
    ) -> String {
        var rows: [String] = []
        rows.append("Category,Item,Quantity,Unit,Unit Price,Total Price,Currency")

        for item in summary.items {
            let cols = [
                csvEscape(item.category.rawValue),
                csvEscape(item.name),
                String(format: "%.2f", locale: posixLocale, item.quantity),
                csvEscape(item.unit),
                String(format: "%.2f", locale: posixLocale, item.unitPrice),
                String(format: "%.2f", locale: posixLocale, item.totalPrice),
                csvEscape(summary.currencyCode)
            ]
            rows.append(cols.joined(separator: ","))
        }

        rows.append("")
        if !projectName.isEmpty {
            rows.append("Summary,Project,\(csvEscape(projectName)),,,,")
        }
        rows.append(
            String(
                format: "Summary,Total Floor Area,%.2f,m2,,,",
                locale: posixLocale,
                summary.totalFloorAreaSqM
            )
        )
        rows.append(
            String(
                format: "Summary,Total Wall Length,%.2f,m,,,",
                locale: posixLocale,
                summary.totalWallLengthMeters
            )
        )
        rows.append(
            String(
                format: "Summary,Net Wall Surface (2 sides),%.2f,m2,,,",
                locale: posixLocale,
                summary.totalWallSurfaceAreaSqM
            )
        )
        rows.append(
            String(
                format: "Summary,Grand Total Cost,,,,%.2f,%@",
                locale: posixLocale,
                summary.grandTotalCost,
                csvEscape(summary.currencyCode)
            )
        )

        let body = rows.joined(separator: "\r\n") + "\r\n"
        return includeUTF8BOM ? "\u{FEFF}" + body : body
    }

    public static func exportCSVData(
        summary: TakeoffSummary,
        projectName: String = "",
        includeUTF8BOM: Bool = true
    ) -> Data {
        Data(exportCSV(summary: summary, projectName: projectName, includeUTF8BOM: includeUTF8BOM).utf8)
    }

    private static func csvEscape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }
}
