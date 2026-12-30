import SwiftUI
import CADCore

/// Layer management sheet allowing users to toggle visibility and edit locks per drawing layer.
struct LayersSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    private var sortedLayers: [Layer] {
        viewModel.document.graph.layers.values.sorted { $0.zOrder < $1.zOrder }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sortedLayers) { layer in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(Color(red: layer.color.r, green: layer.color.g, blue: layer.color.b))
                            .frame(width: 14, height: 14)

                        Text(layer.name)
                            .font(.body)

                        Spacer()

                        Button {
                            var updated = layer
                            updated.isVisible.toggle()
                            viewModel.execute(.updateLayer(before: layer, after: updated))
                        } label: {
                            Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                                .foregroundStyle(layer.isVisible ? Color.accentColor : .secondary)
                        }
                        .buttonStyle(.borderless)

                        Button {
                            var updated = layer
                            updated.isLocked.toggle()
                            viewModel.execute(.updateLayer(before: layer, after: updated))
                        } label: {
                            Image(systemName: layer.isLocked ? "lock.fill" : "lock.open")
                                .foregroundStyle(layer.isLocked ? .orange : .secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("Warstwy")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Zamknij") { dismiss() }
                }
            }
        }
    }
}
