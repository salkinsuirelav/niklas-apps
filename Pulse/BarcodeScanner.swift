// BarcodeScanner.swift – Kamera, die EAN/UPC-Barcodes erkennt (AVFoundation)
//
// Braucht in den Projekteinstellungen den Kamera-Hinweis (NSCameraUsageDescription).

import SwiftUI
import UIKit
import AVFoundation

struct BarcodeScanner: UIViewRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        context.coordinator.start(in: v)
        return v
    }
    func updateUIView(_ v: PreviewView, context: Context) {}
    static func dismantleUIView(_ v: PreviewView, coordinator: Coordinator) { coordinator.stop() }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let parent: BarcodeScanner
        let session = AVCaptureSession()
        var found = false
        init(_ p: BarcodeScanner) { parent = p }

        func start(in view: PreviewView) {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: configure(view)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { ok in
                    Task { @MainActor in ok ? self.configure(view) : self.parent.onError("Kein Kamerazugriff. In den iPhone-Einstellungen erlauben oder Nummer eintippen.") }
                }
            default: parent.onError("Kein Kamerazugriff. In den iPhone-Einstellungen erlauben oder Nummer eintippen.")
            }
        }

        private func configure(_ view: PreviewView) {
            guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else {
                parent.onError("Kamera nicht verfügbar. Nummer unten eintippen.")
                return
            }
            session.addInput(input)
            let out = AVCaptureMetadataOutput()
            guard session.canAddOutput(out) else { return }
            session.addOutput(out)
            out.setMetadataObjectsDelegate(self, queue: .main)
            out.metadataObjectTypes = [.ean13, .ean8, .upce, .code128].filter { out.availableMetadataObjectTypes.contains($0) }
            view.preview.session = session
            view.preview.videoGravity = .resizeAspectFill
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        }

        func stop() {
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !found, let code = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            found = true
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            stop()
            parent.onCode(code)
        }
    }
}
