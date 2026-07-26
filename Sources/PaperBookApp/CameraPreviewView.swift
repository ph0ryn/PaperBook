import AppKit
@preconcurrency import AVFoundation
import PaperBookCamera
import SwiftUI

struct CameraPreviewView: NSViewRepresentable {
    let source: any CameraPreviewSource

    func makeNSView(context _: Context) -> CameraPreviewNSView {
        let view = CameraPreviewNSView()
        source.connect(to: view)
        return view
    }

    func updateNSView(_ nsView: CameraPreviewNSView, context _: Context) {
        source.connect(to: nsView)
    }
}

@MainActor
final class CameraPreviewNSView: NSView, CameraPreviewTarget {
    private let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = previewLayer
        layer?.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    nonisolated func setSession(_ session: AVCaptureSession) {
        Task { @MainActor [weak self] in
            self?.previewLayer.session = session
        }
    }
}
