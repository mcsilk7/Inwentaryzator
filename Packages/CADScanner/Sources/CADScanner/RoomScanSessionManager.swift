#if canImport(RoomPlan) && canImport(SwiftUI) && os(iOS)
import Foundation
import SwiftUI
import RoomPlan
import simd
import CADCore

/// Wrapper for safely transferring non-Sendable RoomPlan objects across concurrency boundaries.
private struct SendableBox<T>: @unchecked Sendable {
    let value: T
}

/// Manages single-room (`RoomCaptureSession`) and multi-room (`StructureBuilder`, iOS 17+)
/// RoomPlan scanning sessions with automatic fallback to synthetic demo scans on non-LiDAR devices.
@MainActor
public final class RoomScanSessionManager: ObservableObject {
    public enum ScanState: Equatable {
        case idle
        case scanning(roomCount: Int)
        case processing
        case completed(CADGraph)
        case failed(String)
    }

    @Published public private(set) var state: ScanState = .idle
    @Published public private(set) var capturedRoomsCount: Int = 0

    private var capturedRooms: [CapturedRoom] = []

    public static var isLiDARSupported: Bool {
        RoomCaptureSession.isSupported
    }

    public init() {}

    public func reset() {
        capturedRooms.removeAll()
        capturedRoomsCount = 0
        state = .idle
    }

    /// Loads a realistic synthetic two-room apartment scan (useful on Simulator or non-LiDAR devices).
    public func loadDemoApartmentScan(options: RoomPlanConverter.Options = .init()) -> CADGraph {
        let demo = SampleScanFactory.makeDemoTwoRoomApartment()
        let graph = RoomPlanConverter.convert(structure: demo, options: options)
        state = .completed(graph)
        return graph
    }

    /// Appends a completed `CapturedRoom` (from `RoomBuilder`) for multi-room stitching via `StructureBuilder`.
    public func appendCapturedRoom(_ room: CapturedRoom) {
        capturedRooms.append(room)
        capturedRoomsCount = capturedRooms.count
    }

    /// Finalizes all scanned rooms into a unified `CADGraph` using `StructureBuilder` (when > 1 room)
    /// or direct conversion (when 1 room).
    public func finalizeFloorplan(options: RoomPlanConverter.Options = .init()) async -> CADGraph? {
        guard !capturedRooms.isEmpty else {
            state = .failed("No rooms captured yet.")
            return nil
        }

        state = .processing
        let roomsBox = SendableBox(value: capturedRooms)

        do {
            let rawStructure = try await Self.buildRawStructure(from: roomsBox)
            let graph = RoomPlanConverter.convert(structure: rawStructure, options: options)
            state = .completed(graph)
            return graph
        } catch {
            state = .failed(error.localizedDescription)
            return nil
        }
    }

    // MARK: - RoomPlan -> RawCapturedStructure Mapping

    private nonisolated static func buildRawStructure(
        from roomsBox: SendableBox<[CapturedRoom]>
    ) async throws -> RawCapturedStructure {
        let rooms = roomsBox.value
        if rooms.count == 1, let single = rooms.first {
            return makeRawStructure(from: single, roomIndex: 0)
        }

        let structureBuilder = StructureBuilder(options: [])
        let capturedStructure = try await structureBuilder.capturedStructure(from: rooms)
        return makeRawStructure(from: capturedStructure)
    }

    public nonisolated static func makeRawStructure(
        from capturedRoom: CapturedRoom,
        name: String = "Scanned Room",
        roomIndex: Int = 0
    ) -> RawCapturedStructure {
        var surfaces: [RawCapturedSurface] = []
        surfaces.append(contentsOf: capturedRoom.walls.map { mapSurface($0, category: .wall, roomIndex: roomIndex) })
        surfaces.append(contentsOf: capturedRoom.doors.map { mapSurface($0, category: .door, roomIndex: roomIndex) })
        surfaces.append(contentsOf: capturedRoom.windows.map { mapSurface($0, category: .window, roomIndex: roomIndex) })
        surfaces.append(contentsOf: capturedRoom.openings.map { mapSurface($0, category: .opening, roomIndex: roomIndex) })

        let objects = capturedRoom.objects.map { mapObject($0) }
        return RawCapturedStructure(name: name, surfaces: surfaces, objects: objects)
    }

    public nonisolated static func makeRawStructure(
        from capturedStructure: CapturedStructure,
        name: String = "Scanned Apartment"
    ) -> RawCapturedStructure {
        var surfaces: [RawCapturedSurface] = []
        surfaces.append(contentsOf: capturedStructure.walls.map { mapSurface($0, category: .wall, roomIndex: 0) })
        surfaces.append(contentsOf: capturedStructure.doors.map { mapSurface($0, category: .door, roomIndex: 0) })
        surfaces.append(contentsOf: capturedStructure.windows.map { mapSurface($0, category: .window, roomIndex: 0) })
        surfaces.append(contentsOf: capturedStructure.openings.map { mapSurface($0, category: .opening, roomIndex: 0) })

        let objects = capturedStructure.objects.map { mapObject($0) }
        return RawCapturedStructure(name: name, surfaces: surfaces, objects: objects)
    }

    private nonisolated static func mapSurface(
        _ s: CapturedRoom.Surface,
        category: RawCapturedSurface.Category,
        roomIndex: Int
    ) -> RawCapturedSurface {
        RawCapturedSurface(
            id: s.identifier,
            category: category,
            transform: mapMatrix(s.transform),
            dimensions: ScanPoint3D(x: Double(s.dimensions.x), y: Double(s.dimensions.y), z: Double(s.dimensions.z)),
            roomIndex: roomIndex
        )
    }

    private nonisolated static func mapObject(_ o: CapturedRoom.Object) -> RawCapturedObject {
        let cat: RawCapturedObject.Category
        switch o.category {
        case .bed: cat = .bed
        case .sofa: cat = .sofa
        case .table: cat = .table
        case .chair: cat = .chair
        case .storage: cat = .storage
        case .refrigerator: cat = .refrigerator
        case .stove: cat = .stove
        case .washerDryer: cat = .washerDryer
        case .bathtub: cat = .bathtub
        case .toilet: cat = .toilet
        case .sink: cat = .sink
        case .fireplace: cat = .fireplace
        case .television: cat = .television
        case .dishwasher: cat = .dishwasher
        case .oven: cat = .oven
        @unknown default: cat = .unknown
        }

        return RawCapturedObject(
            id: o.identifier,
            category: cat,
            transform: mapMatrix(o.transform),
            dimensions: ScanPoint3D(x: Double(o.dimensions.x), y: Double(o.dimensions.y), z: Double(o.dimensions.z))
        )
    }

    private nonisolated static func mapMatrix(_ m: simd_float4x4) -> ScanTransform3D {
        ScanTransform3D(columns: [
            [Double(m.columns.0.x), Double(m.columns.0.y), Double(m.columns.0.z), Double(m.columns.0.w)],
            [Double(m.columns.1.x), Double(m.columns.1.y), Double(m.columns.1.z), Double(m.columns.1.w)],
            [Double(m.columns.2.x), Double(m.columns.2.y), Double(m.columns.2.z), Double(m.columns.2.w)],
            [Double(m.columns.3.x), Double(m.columns.3.y), Double(m.columns.3.z), Double(m.columns.3.w)]
        ])
    }
}

/// Full-screen SwiftUI scanner supporting multi-room RoomPlan scanning + Simulator/non-LiDAR Demo fallback.
public struct MultiRoomScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var manager = RoomScanSessionManager()
    @State private var isScanningRoom = true
    @State private var isBuildingRoom = false
    @State private var errorMessage: String?

    private let onFinished: (CADGraph) -> Void

    public init(onFinished: @escaping (CADGraph) -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            if RoomScanSessionManager.isLiDARSupported {
                ScannerCaptureRepresentable(
                    isScanning: $isScanningRoom,
                    onRoomBuilt: { capturedRoom in
                        isBuildingRoom = false
                        manager.appendCapturedRoom(capturedRoom)
                    },
                    onError: { msg in
                        isBuildingRoom = false
                        errorMessage = msg
                    }
                )
                .ignoresSafeArea()

                VStack {
                    HStack {
                        Button("Anuluj") {
                            isScanningRoom = false
                            dismiss()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())

                        Spacer()

                        Text("Zeskanowane pokoje: \(manager.capturedRoomsCount)")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding()

                    Spacer()

                    if isBuildingRoom {
                        ProgressView("Przetwarzanie pokoju...")
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }

                    HStack(spacing: 12) {
                        Button {
                            isBuildingRoom = true
                            isScanningRoom = false
                        } label: {
                            Text(manager.capturedRoomsCount == 0 ? "Zapisz pokój" : "Dodaj pokój")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                        }
                        .disabled(isBuildingRoom)

                        if manager.capturedRoomsCount > 0 {
                            Button {
                                Task {
                                    if let graph = await manager.finalizeFloorplan() {
                                        onFinished(graph)
                                        dismiss()
                                    }
                                }
                            } label: {
                                Text("Zakończ (\(manager.capturedRoomsCount))")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding()
                                    .background(Color.green, in: RoundedRectangle(cornerRadius: 14))
                                    .foregroundStyle(.white)
                            }
                            .disabled(isBuildingRoom)
                        }
                    }
                    .padding()
                }
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "viewfinder.rectangular")
                        .font(.system(size: 52))
                        .foregroundStyle(.secondary)
                    Text("Brak skanera LiDAR")
                        .font(.title2.bold())
                    Text("Urządzenie nie obsługuje RoomPlan. Możesz załadować realistyczny syntetyczny skan dwupokojowego mieszkania.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)

                    Button("Załaduj skan Demo (2 pokoje)") {
                        let graph = manager.loadDemoApartmentScan()
                        onFinished(graph)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Zamknij") { dismiss() }
                        .buttonStyle(.bordered)
                }
                .padding()
            }
        }
    }
}

private struct ScannerCaptureRepresentable: UIViewRepresentable {
    @Binding var isScanning: Bool
    let onRoomBuilt: (CapturedRoom) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero)
        view.captureSession.delegate = context.coordinator
        context.coordinator.start(on: view)
        return view
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {
        context.coordinator.parent = self
        if !isScanning {
            context.coordinator.stop(on: uiView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, RoomCaptureSessionDelegate {
        var parent: ScannerCaptureRepresentable
        private var stopped = false

        init(parent: ScannerCaptureRepresentable) {
            self.parent = parent
        }

        func start(on view: RoomCaptureView) {
            stopped = false
            view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        }

        func stop(on view: RoomCaptureView) {
            guard !stopped else { return }
            stopped = true
            view.captureSession.stop()
        }

        nonisolated func captureSession(
            _ session: RoomCaptureSession,
            didEndWith data: CapturedRoomData,
            error: (any Error)?
        ) {
            let box = SendableBox(value: data)
            let errMsg = error?.localizedDescription
            Task { @MainActor in
                if let errMsg {
                    self.parent.onError(errMsg)
                    return
                }
                do {
                    let roomBox = try await Self.buildCapturedRoom(from: box)
                    self.parent.onRoomBuilt(roomBox.value)
                } catch {
                    self.parent.onError(error.localizedDescription)
                }
            }
        }

        private nonisolated static func buildCapturedRoom(
            from dataBox: SendableBox<CapturedRoomData>
        ) async throws -> SendableBox<CapturedRoom> {
            let builder = RoomBuilder(options: [])
            let room = try await builder.capturedRoom(from: dataBox.value)
            return SendableBox(value: room)
        }
    }
}
#endif
