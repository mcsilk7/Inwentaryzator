#if canImport(SwiftUI) && canImport(RoomPlan) && os(iOS)
import SwiftUI
import RoomPlan
import InwentaryzacjaCore

/// Full-screen LiDAR room scanner backed by Apple's `RoomCaptureView`.
public struct RoomScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isScanning = true
    @State private var isProcessing = false
    @State private var errorMessage: String?

    private let roomName: String
    private let onComplete: (Room) -> Void

    public init(roomName: String = "Nowe pomieszczenie", onComplete: @escaping (Room) -> Void) {
        self.roomName = roomName
        self.onComplete = onComplete
    }

    public var body: some View {
        ZStack {
            if RoomCaptureSession.isSupported {
                RoomCaptureViewRepresentable(
                    roomName: roomName,
                    isScanning: $isScanning,
                    isProcessing: $isProcessing,
                    errorMessage: $errorMessage,
                    onComplete: { room in
                        onComplete(room)
                        dismiss()
                    }
                )
                .ignoresSafeArea()

                VStack {
                    HStack {
                        Button("Anuluj") {
                            isScanning = false
                            dismiss()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())

                        Spacer()
                    }
                    .padding()

                    Spacer()

                    if isProcessing {
                        ProgressView("Przetwarzanie rzutu 2D...")
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    } else if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding()
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        isProcessing = true
                        isScanning = false
                    } label: {
                        Text("Zakończ skan")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.white)
                    }
                    .disabled(isProcessing)
                    .padding()
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "lidar.scanner")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text("Brak skanera LiDAR")
                        .font(.title2.bold())
                    Text("RoomPlan wymaga iPhone'a Pro lub iPada Pro z sensorem LiDAR.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                    Button("Zamknij") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

private struct RoomCaptureViewRepresentable: UIViewRepresentable {
    let roomName: String
    @Binding var isScanning: Bool
    @Binding var isProcessing: Bool
    @Binding var errorMessage: String?
    let onComplete: (Room) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            roomName: roomName,
            onProcessingChange: { value in isProcessing = value },
            onError: { message in errorMessage = message },
            onComplete: onComplete
        )
    }

    func makeUIView(context: Context) -> RoomCaptureView {
        let captureView = RoomCaptureView(frame: .zero)
        captureView.captureSession.delegate = context.coordinator
        context.coordinator.startSession(on: captureView)
        return captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {
        if !isScanning {
            context.coordinator.stopSession(on: uiView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, RoomCaptureSessionDelegate {
        private let roomName: String
        private let onProcessingChange: @MainActor (Bool) -> Void
        private let onError: @MainActor (String) -> Void
        private let onComplete: @MainActor (Room) -> Void
        private var hasStopped = false

        init(
            roomName: String,
            onProcessingChange: @escaping @MainActor (Bool) -> Void,
            onError: @escaping @MainActor (String) -> Void,
            onComplete: @escaping @MainActor (Room) -> Void
        ) {
            self.roomName = roomName
            self.onProcessingChange = onProcessingChange
            self.onError = onError
            self.onComplete = onComplete
        }

        func startSession(on view: RoomCaptureView) {
            hasStopped = false
            let config = RoomCaptureSession.Configuration()
            view.captureSession.run(configuration: config)
        }

        func stopSession(on view: RoomCaptureView) {
            guard !hasStopped else { return }
            hasStopped = true
            view.captureSession.stop()
        }

        nonisolated func captureSession(
            _ session: RoomCaptureSession,
            didEndWith data: CapturedRoomData,
            error: (any Error)?
        ) {
            if let error {
                Task { @MainActor in
                    onProcessingChange(false)
                    onError(error.localizedDescription)
                }
                return
            }

            let name = self.roomName
            Task {
                do {
                    let builder = RoomBuilder(options: [.beautification])
                    let capturedRoom = try await builder.capturedRoom(from: data)
                    let projectedRoom = RoomPlanAdapter.makeRoom(from: capturedRoom, name: name)
                    await MainActor.run {
                        onProcessingChange(false)
                        onComplete(projectedRoom)
                    }
                } catch {
                    await MainActor.run {
                        onProcessingChange(false)
                        onError(error.localizedDescription)
                    }
                }
            }
        }
    }
}
#endif
