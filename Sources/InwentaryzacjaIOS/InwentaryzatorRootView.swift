#if canImport(SwiftUI) && canImport(RoomPlan) && os(iOS)
import SwiftUI
import InwentaryzacjaCore

/// Root navigation view for the iOS room inventory application.
public struct InwentaryzatorRootView: View {
    @State private var rooms: [Room] = []
    @State private var showingScanner = false

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("Akcje") {
                    Button {
                        showingScanner = true
                    } label: {
                        Label("Skanuj pomieszczenie (LiDAR)", systemImage: "camera.metering.matrix")
                    }

                    Button {
                        rooms.insert(Self.makeDemoRoom(), at: 0)
                    } label: {
                        Label("Dodaj przykładowy rzut (Demo)", systemImage: "square.dashed")
                    }
                }

                Section("Zeskanowane pomieszczenia (\(rooms.count))") {
                    if rooms.isEmpty {
                        Text("Brak pomieszczeń. Rozpocznij skanowanie LiDAR lub dodaj rzut demo.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(rooms) { room in
                            NavigationLink {
                                FloorPlanCanvasView(room: room)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(room.name)
                                        .font(.headline)
                                    Text(String(format: "%.2f m² • %d ścian", room.area(), room.walls.count))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { offsets in
                            rooms.remove(atOffsets: offsets)
                        }
                    }
                }
            }
            .navigationTitle("Inwentaryzator")
            .fullScreenCover(isPresented: $showingScanner) {
                RoomScannerView(roomName: "Pomieszczenie \(rooms.count + 1)") { newRoom in
                    rooms.insert(newRoom, at: 0)
                }
            }
        }
    }

    private static func makeDemoRoom() -> Room {
        let door = Opening(kind: .door, offsetFromStart: 1.4, width: 0.9, height: 2.05)
        let window = Opening(kind: .window, offsetFromStart: 4.2, width: 1.8, height: 1.4, sillHeight: 0.85)

        return Room(
            name: "Salon (Demo)",
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 6, y: 0), openings: [door, window]),
                Wall(start: Point2D(x: 6, y: 0), end: Point2D(x: 6, y: 2.5)),
                Wall(start: Point2D(x: 6, y: 2.5), end: Point2D(x: 3.5, y: 2.5)),
                Wall(start: Point2D(x: 3.5, y: 2.5), end: Point2D(x: 3.5, y: 4.5)),
                Wall(start: Point2D(x: 3.5, y: 4.5), end: Point2D(x: 0, y: 4.5)),
                Wall(start: Point2D(x: 0, y: 4.5), end: Point2D(x: 0, y: 0))
            ]
        )
    }
}
#endif
