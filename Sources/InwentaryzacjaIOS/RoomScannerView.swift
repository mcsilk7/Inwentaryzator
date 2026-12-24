#if canImport(SwiftUI) && canImport(RoomPlan) && os(iOS)
import SwiftUI
import UIKit
import RoomPlan
import InwentaryzacjaCore

/// Wrapper for passing non-Sendable RoomPlan payloads across isolation boundaries safely.
private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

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
                    Image(systemName: "viewfinder")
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
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> RoomCaptureView {
        let captureView = RoomCaptureView(frame: .zero)
        captureView.captureSession.delegate = context.coordinator
        context.coordinator.startSession(on: captureView)
        return captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {
        context.coordinator.parent = self
        if !isScanning {
            context.coordinator.stopSession(on: uiView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, RoomCaptureSessionDelegate {
        var parent: RoomCaptureViewRepresentable
        private var hasStopped = false

        init(parent: RoomCaptureViewRepresentable) {
            self.parent = parent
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
            let dataBox = UncheckedSendableBox(value: data)
            let errorMessage = error?.localizedDescription
            Task { @MainActor in
                await self.handleSessionEnd(dataBox: dataBox, errorMessage: errorMessage)
            }
        }

        private func handleSessionEnd(
            dataBox: UncheckedSendableBox<CapturedRoomData>,
            errorMessage: String?
        ) async {
            if let errorMessage {
                parent.isProcessing = false
                parent.errorMessage = errorMessage
                return
            }

            do {
                let builder = RoomBuilder(options: [.beautification])
                let capturedRoom = try await builder.capturedRoom(from: dataBox.value)
                let projectedRoom = RoomPlanAdapter.makeRoom(from: capturedRoom, name: parent.roomName)
                parent.isProcessing = false
                parent.onComplete(projectedRoom)
            } catch {
                parent.isProcessing = false
                parent.errorMessage = error.localizedDescription
            }
        }
    }
}
#endif
