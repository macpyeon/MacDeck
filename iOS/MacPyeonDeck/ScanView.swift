import AVFoundation
import DeckCore
import SwiftUI

struct ScanView: View {
    let found: (PairingCode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed: Bool?
    @State private var wrongCode = false

    var body: some View {
        NavigationStack {
            Group {
                switch allowed {
                case true?:
                    CameraView { text in
                        if let code = PairingCode(text: text) { found(code); return true }
                        wrongCode = true
                        return false
                    }
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text(wrongCode ? "맥편해덱 연결용 코드가 아니에요" : "맥 화면의 QR 코드를 비춰 주세요")
                            .padding().background(.black.opacity(0.7), in: Capsule()).padding(.bottom, 40)
                    }
                case false?:
                    ContentUnavailableView {
                        Label("카메라를 쓸 수 없어요", systemImage: "camera")
                    } description: {
                        Text("설정에서 맥편해덱의 카메라를 허용해 주세요.")
                    } actions: {
                        Button("설정 열기") {
                            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                        }
                    }
                case nil: ProgressView()
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
    }
}

private struct CameraView: UIViewRepresentable {
    /// 맞는 코드면 true(더 읽지 않음).
    let read: (String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(read) }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.layerPreview.videoGravity = .resizeAspectFill
        context.coordinator.start(on: view.layerPreview)
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}

    static func dismantleUIView(_ view: Preview, coordinator: Coordinator) { coordinator.stop() }

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var layerPreview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "camera")
        private let read: (String) -> Bool
        private var finished = false

        init(_ read: @escaping (String) -> Bool) { self.read = read }

        func start(on layer: AVCaptureVideoPreviewLayer) {
            layer.session = session
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            queue.async { [session] in session.startRunning() }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard !finished, let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            finished = read(text)
        }
    }
}
