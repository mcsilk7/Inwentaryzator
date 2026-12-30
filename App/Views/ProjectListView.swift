import SwiftUI
import SwiftData
import CADCore
import CADScanner
import CADExport

/// Home screen managing persisted inventory projects backed by SwiftData metadata + `.inwentaryzator` bundles.
struct ProjectListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ProjectRecord.modifiedAt, order: .reverse) private var records: [ProjectRecord]

    @State private var activeEditorVM: EditorViewModel?
    @State private var showingNewScanner = false

    private let store = ProjectBundleStore()

    var body: some View {
        NavigationStack {
            List {
                Section("Nowy projekt") {
                    Button {
                        showingNewScanner = true
                    } label: {
                        Label("Skanuj pomieszczenia (LiDAR / RoomPlan)", systemImage: "camera.metering.matrix")
                    }

                    Button {
                        createAndOpenBlankProject()
                    } label: {
                        Label("Nowy pusty rzut 2D", systemImage: "square.and.pencil")
                    }

                    Button {
                        createAndOpenDemoApartment()
                    } label: {
                        Label("Załaduj przykładowy apartament (Demo 2 pokoje)", systemImage: "building.2")
                    }
                }

                Section("Zapisane projekty (\(records.count))") {
                    if records.isEmpty {
                        Text("Brak zapisanych projektów. Rozpocznij skanowanie LiDAR lub utwórz nowy rzut.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(records) { record in
                            Button {
                                openProject(record)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(record.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(String(format: "%.2f m² • %d pokoi", record.totalAreaSqM, record.roomCount))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(record.modifiedAt, style: .date)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .onDelete(perform: deleteRecords)
                    }
                }
            }
            .navigationTitle("Inwentaryzator CAD")
            .onAppear(perform: syncStoreWithSwiftData)
            .fullScreenCover(isPresented: $showingNewScanner) {
                MultiRoomScannerView { scannedGraph in
                    let doc = CADDocument(name: "Skan \(records.count + 1)", graph: scannedGraph)
                    saveNewAndOpen(doc)
                }
            }
            .navigationDestination(item: Binding(
                get: { activeEditorVM?.document.id },
                set: { if $0 == nil { activeEditorVM = nil } }
            )) { _ in
                if let vm = activeEditorVM {
                    CADEditorView(viewModel: vm)
                }
            }
        }
    }

    private func createAndOpenBlankProject() {
        let doc = CADDocument(name: "Projekt \(records.count + 1)")
        saveNewAndOpen(doc)
    }

    private func createAndOpenDemoApartment() {
        let demo = SampleScanFactory.makeDemoTwoRoomApartment()
        let graph = RoomPlanConverter.convert(structure: demo)
        let doc = CADDocument(
            name: "Apartament Demo",
            metadata: DrawingMetadata(
                clientName: "Klient Demo",
                projectAddress: "ul. Przykładowa 12",
                authorName: "Inwentaryzator"
            ),
            graph: graph
        )
        saveNewAndOpen(doc)
    }

    private func saveNewAndOpen(_ doc: CADDocument) {
        try? store.save(document: doc, commandStack: CommandStack())
        upsertRecord(for: doc)
        activeEditorVM = EditorViewModel(document: doc, store: store) { updated in
            upsertRecord(for: updated)
        }
    }

    private func openProject(_ record: ProjectRecord) {
        if let loaded = try? store.load(id: record.id) {
            activeEditorVM = EditorViewModel(
                document: loaded.document,
                commandStack: loaded.commandStack,
                store: store
            ) { updated in
                upsertRecord(for: updated)
            }
        }
    }

    private func deleteRecords(at offsets: IndexSet) {
        for idx in offsets {
            let record = records[idx]
            try? store.delete(id: record.id)
            modelContext.delete(record)
        }
    }

    private func upsertRecord(for doc: CADDocument) {
        let area = doc.graph.rooms.values.reduce(0.0) { $0 + $1.area }
        if let existing = records.first(where: { $0.id == doc.id }) {
            existing.name = doc.name
            existing.clientName = doc.metadata.clientName
            existing.projectAddress = doc.metadata.projectAddress
            existing.roomCount = doc.graph.rooms.count
            existing.totalAreaSqM = area
            existing.modifiedAt = doc.modifiedAt
        } else {
            let rec = ProjectRecord(
                id: doc.id,
                name: doc.name,
                clientName: doc.metadata.clientName,
                projectAddress: doc.metadata.projectAddress,
                roomCount: doc.graph.rooms.count,
                totalAreaSqM: area,
                modifiedAt: doc.modifiedAt
            )
            modelContext.insert(rec)
        }
    }

    private func syncStoreWithSwiftData() {
        let diskSummaries = store.listProjects()
        for summary in diskSummaries {
            if !records.contains(where: { $0.id == summary.id }) {
                let rec = ProjectRecord(
                    id: summary.id,
                    name: summary.name,
                    roomCount: summary.roomCount,
                    totalAreaSqM: summary.totalAreaSqM,
                    modifiedAt: summary.modifiedAt
                )
                modelContext.insert(rec)
            }
        }
    }
}
