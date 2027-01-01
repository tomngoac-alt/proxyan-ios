import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI
import UIKit

// MARK: - QR Image Detection & Generation Helper (Low-RAM, iOS 15+)

enum QRCodeHelper {
    /// Decodes QR code strings from any `UIImage` (downscaled & orientation-normalized to avoid RAM spikes on iPhone 7 Plus).
    static func detectQRCodes(in image: UIImage) -> [String] {
        let maxSide: CGFloat = 1600
        let origSize = image.size
        guard origSize.width > 0, origSize.height > 0 else { return [] }

        let scaleFactor = min(1.0, maxSide / max(origSize.width, origSize.height))
        let targetSize = CGSize(
            width: max(1, floor(origSize.width * scaleFactor)),
            height: max(1, floor(origSize.height * scaleFactor))
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let normalized = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        guard let ciImage = CIImage(image: normalized),
              let detector = CIDetector(
                  ofType: CIDetectorTypeQRCode,
                  context: nil,
                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
              ) else {
            return []
        }

        var found: [String] = []
        for feature in detector.features(in: ciImage) {
            if let qr = feature as? CIQRCodeFeature,
               let msg = qr.messageString?.trimmingCharacters(in: .whitespacesAndNewlines),
               !msg.isEmpty,
               !found.contains(msg) {
                found.append(msg)
            }
        }
        return found
    }

    /// Generates a sharp, quiet-zone-padded `UIImage` (backed by real `CGImage`) for sharing or scanning.
    static func generateQRImage(from string: String, scale: CGFloat = 9) -> UIImage? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        let pad: CGFloat = 20
        let qrW = CGFloat(cgImage.width)
        let qrH = CGFloat(cgImage.height)
        let totalSize = CGSize(width: qrW + pad * 2, height: qrH + pad * 2)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))
            UIImage(cgImage: cgImage).draw(in: CGRect(x: pad, y: pad, width: qrW, height: qrH))
        }
    }

    /// Presents iOS system Share Sheet (`UIActivityViewController`) safely over any active modal sheet.
    static func shareItems(_ items: [Any]) {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
                ?? UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
                ?? scene.windows.first?.rootViewController else {
            return
        }
        var topVC = root
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activityVC.popoverPresentationController {
            pop.sourceView = topVC.view
            pop.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        topVC.present(activityVC, animated: true)
    }
}

// MARK: - Camera + Photo Library QR Scanner View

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
        let sessionQueue = DispatchQueue(label: "com.proxyan.client.qr.session")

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

        func deliverScannedCode(_ code: String) {
            guard !didScan, !code.isEmpty else { return }
            didScan = true
            stop()
            parent.onCodeScanned(code)
            parent.presentationMode.wrappedValue.dismiss()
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
            deliverScannedCode(code)
        }
    }
}

private final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private final class ScannerViewController: UIViewController, PHPickerViewControllerDelegate {
    weak var coordinator: QRScannerView.Coordinator?
    private let previewView = PreviewContainerView()
    private let guideView = UIView()
    private let statusLabel = UILabel()
    private let photoButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupUI()
        checkPermissionAndStart()
    }

    private func setupUI() {
        previewView.frame = view.bounds
        previewView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        previewView.previewLayer.videoGravity = .resizeAspectFill
        view.addSubview(previewView)

        guideView.layer.borderColor = UIColor(red: 0.22, green: 0.75, blue: 0.98, alpha: 0.9).cgColor
        guideView.layer.borderWidth = 2.5
        guideView.layer.cornerRadius = 18
        guideView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guideView)

        statusLabel.text = "Đưa mã QR vào khung hoặc chọn ảnh chụp màn hình"
        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)

        photoButton.setTitle("🖼 Chọn ảnh QR từ Thư viện", for: .normal)
        photoButton.setTitleColor(.white, for: .normal)
        photoButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        photoButton.backgroundColor = UIColor(red: 0.18, green: 0.50, blue: 0.95, alpha: 0.95)
        photoButton.layer.cornerRadius = 12
        photoButton.contentEdgeInsets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        photoButton.translatesAutoresizingMaskIntoConstraints = false
        photoButton.addTarget(self, action: #selector(openPhotoPicker), for: .touchUpInside)
        view.addSubview(photoButton)

        NSLayoutConstraint.activate([
            guideView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            guideView.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            guideView.widthAnchor.constraint(equalToConstant: 236),
            guideView.heightAnchor.constraint(equalToConstant: 236),

            statusLabel.topAnchor.constraint(equalTo: guideView.bottomAnchor, constant: 18),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),

            photoButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            photoButton.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        ])
    }

    private func showCameraFallbackMessage(_ text: String) {
        guideView.layer.borderColor = UIColor.darkGray.cgColor
        statusLabel.text = text
        statusLabel.textColor = UIColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)
    }

    @objc private func openPhotoPicker() {
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else {
            return
        }
        statusLabel.text = "Đang đọc mã QR từ ảnh..."
        statusLabel.textColor = .white
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let img = object as? UIImage else {
                DispatchQueue.main.async {
                    self?.statusLabel.text = "⚠ Không đọc được tệp ảnh đã chọn."
                    self?.statusLabel.textColor = .systemRed
                }
                return
            }
            let codes = QRCodeHelper.detectQRCodes(in: img)
            let combined = codes.joined(separator: "\n")
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !combined.isEmpty {
                    self.coordinator?.deliverScannedCode(combined)
                } else {
                    self.statusLabel.text = "⚠ Không tìm thấy mã QR nào trong ảnh vừa chọn."
                    self.statusLabel.textColor = UIColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)
                }
            }
        }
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
                        self?.showCameraFallbackMessage("Chưa cấp quyền Camera.\nBạn vẫn có thể bấm \"Chọn ảnh QR từ Thư viện\" bên dưới.")
                    }
                }
            }
        case .denied, .restricted:
            showCameraFallbackMessage("Camera đang tắt.\nBạn vẫn có thể bấm \"Chọn ảnh QR từ Thư viện\" bên dưới.")
        @unknown default:
            showCameraFallbackMessage("Không mở được Camera — hãy chọn ảnh QR từ Thư viện bên dưới.")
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
            showCameraFallbackMessage("Không tìm thấy Camera khả dụng.\nHãy chọn ảnh QR từ Thư viện bên dưới.")
            return
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            showCameraFallbackMessage("Không thể khởi tạo bộ quét QR.")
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

// MARK: - Server QR Share Modal (Display / Copy / Share QR Code)

struct QRShareSheetView: View {
    let profile: SavedProxyProfile
    let onClose: () -> Void

    @State private var feedbackText: String?

    private var shareLink: String {
        profile.config.toShareLink(name: profile.name)
    }

    private var qrImage: UIImage? {
        QRCodeHelper.generateQRImage(from: shareLink)
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.05, blue: 0.08).ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Text("Chia sẻ mã QR máy chủ")
                        .font(.headline)
                        .foregroundColor(.white)
                    Spacer()
                    Button("Đóng", action: onClose)
                        .foregroundColor(Color(red: 0.60, green: 0.64, blue: 0.70))
                }

                VStack(spacing: 6) {
                    Text(profile.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    Text("\(profile.config.protocolType.badge) • \(profile.config.host):\(String(profile.config.port))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(Color(red: 0.22, green: 0.75, blue: 0.98))
                }

                if let img = qrImage {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 230, height: 230)
                        .cornerRadius(14)
                        .shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 4)
                } else {
                    Text("Không thể tạo mã QR cho cấu hình này")
                        .font(.system(size: 13))
                        .foregroundColor(.red)
                        .padding()
                }

                if let fb = feedbackText {
                    Text(fb)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(red: 0.06, green: 0.74, blue: 0.51))
                }

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button(action: {
                            UIPasteboard.general.string = shareLink
                            feedbackText = "✓ Đã copy link cấu hình"
                        }) {
                            Text("📋 Copy Link")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(Color(red: 0.13, green: 0.16, blue: 0.22))
                                .cornerRadius(10)
                        }

                        if let img = qrImage {
                            Button(action: {
                                UIPasteboard.general.image = img
                                feedbackText = "✓ Đã copy ảnh QR vào Clipboard"
                            }) {
                                Text("🖼 Copy Ảnh QR")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                                    .background(Color(red: 0.13, green: 0.16, blue: 0.22))
                                    .cornerRadius(10)
                            }
                        }
                    }

                    if let img = qrImage {
                        Button(action: {
                            QRCodeHelper.shareItems([img])
                        }) {
                            Text("📤 Chia sẻ / Lưu ảnh QR vào Máy")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Color(red: 0.18, green: 0.50, blue: 0.95))
                                .cornerRadius(11)
                        }
                    }
                }

                Spacer()
            }
            .padding(20)
        }
    }
}
