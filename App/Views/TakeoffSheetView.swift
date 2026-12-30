import SwiftUI
import CADCore

/// Interactive Bill of Materials (Takeoffs) & unit price editor with live total recalculation and CSV export.
struct TakeoffSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let summary = viewModel.takeoffSummary

        NavigationStack {
            List {
                Section("Podsumowanie") {
                    LabeledContent("Powierzchnia podłóg", value: String(format: "%.2f m²", summary.totalFloorAreaSqM))
                    LabeledContent("Łączna długość ścian", value: String(format: "%.2f m", summary.totalWallLengthMeters))
                    LabeledContent("Powierzchnia ścian (netto ×2)", value: String(format: "%.2f m²", summary.totalWallSurfaceAreaSqM))
                    LabeledContent("Koszt całkowity") {
                        Text(String(format: "%.2f %@", summary.grandTotalCost, summary.currencyCode))
                            .font(.headline.monospacedDigit())
                    }
                }

                Section("Pozycje kosztorysu") {
                    ForEach(summary.items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.name)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(String(format: "%.2f %@", item.totalPrice, summary.currencyCode))
                                    .font(.subheadline.bold().monospacedDigit())
                            }
                            Text(String(format: "%.2f %@ × %.2f %@", item.quantity, item.unit, item.unitPrice, summary.currencyCode))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Stawki domyślne (\(summary.currencyCode))") {
                    HStack {
                        Text("Podłoga (za m²)")
                        Spacer()
                        TextField(
                            "Cena",
                            value: $viewModel.document.pricingCatalog.defaultFloorPricePerSqM,
                            format: .number
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    }
                    HStack {
                        Text("Ściana (za mb)")
                        Spacer()
                        TextField(
                            "Cena",
                            value: $viewModel.document.pricingCatalog.defaultWallPricePerMeter,
                            format: .number
                        )
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    }
                }
            }
            .navigationTitle("Kosztorys (BOM)")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let csvURL = viewModel.exportBOMCSVURL() {
                        ShareLink(item: csvURL) {
                            Label("CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Gotowe") {
                        viewModel.persist()
                        dismiss()
                    }
                }
            }
        }
    }
}
