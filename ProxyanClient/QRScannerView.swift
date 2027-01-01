import AVFoundation
import SwiftUI

struct QRScannerView: UIViewControllerRepresentable {
    var onCodeScanned: (String) -> Void
    @Environment(\.presentationMode) var presentationMode

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = ScannerViewController()
        vc.coordinator = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: UIViewController, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let parent: QRScannerView
        var session: AVCaptureSession?
        private var didScan = false
        private let sessionQueue = DispatchQueue(label: "com.proxyan.client.qr.session")

        init(parent: QRScannerView) {
            self.parent = parent
        }

        func stop() {
            guard let session = session else { return }
            self.session = nil
            sessionQueue.async {
                if session.isRunning {
                    session.stopRunning()
                }
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !didScan,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue, !code.isEmpty else {
                return
            }
            didScan = true
            stop()
            parent.onCodeScanned(code)
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}

private final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private final class ScannerViewController: UIViewController {
    weak var coordinator: QRScannerView.Coordinator?
    private let previewView = PreviewContainerView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupPreviewLayer()
        checkPermissionAndStart()
    }

    private func setupPreviewLayer() {
        previewView.frame = view.bounds
        previewView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        previewView.previewLayer.videoGravity = .resizeAspectFill
        view.addSubview(previewView)

        // Guide frame overlay
        let guide = UIView()
        guide.layer.borderColor = UIColor(red: 0.22, green: 0.75, blue: 0.98, alpha: 0.9).cgColor
        guide.layer.borderWidth = 2.5
        guide.layer.cornerRadius = 18
        guide.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guide)

        let hint = UILabel()
        hint.text = "Đưa mã QR cấu hình vào khung"
        hint.textColor = .white
        hint.font = .systemFont(ofSize: 14, weight: .semibold)
        hint.textAlignment = .center
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        NSLayoutConstraint.activate([
            guide.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            guide.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            guide.widthAnchor.constraint(equalToConstant: 240),
            guide.heightAnchor.constraint(equalToConstant: 240),
            hint.topAnchor.constraint(equalTo: guide.bottomAnchor, constant: 18),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20)
        ])
    }

    private func showMessage(_ text: String) {
        view.subviews.forEach { $0.removeFromSuperview() }
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])
    }

    private func checkPermissionAndStart() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureAndStartSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureAndStartSession()
                    } else {
                        self?.showMessage("Chưa cấp quyền Camera.\nVào Cài đặt > Proxyan > Camera để bật.")
                    }
                }
            }
        case .denied, .restricted:
            showMessage("Camera bị tắt.\nVào Cài đặt > Proxyan > Camera để cấp quyền.")
        @unknown default:
            showMessage("Không thể truy cập Camera.")
        }
    }

    private func configureAndStartSession() {
        guard let coordinator = coordinator else { return }
        let session = AVCaptureSession()
        session.beginConfiguration()
        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            showMessage("Không tìm thấy Camera khả dụng.")
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            showMessage("Không thể khởi tạo bộ quét QR.")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(coordinator, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
            output.metadataObjectTypes = [.qr]
        }
        session.commitConfiguration()

        coordinator.session = session
        previewView.previewLayer.session = session
        coordinator.sessionQueue.async {
            if !session.isRunning {
                session.startRunning()
            }
        }
    }
}
