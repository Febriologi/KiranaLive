import SwiftUI
import AVFoundation
import CoreImage
import UIKit
import WebKit
import HaishinKit

// MARK: - Overlay Video Effect (Logo + WebView)
final class OverlayVideoEffect: VideoEffect {
    var logoImage: CIImage?
    var webOverlayImage: CIImage?
    var showLogo: Bool = false
    var showWebOverlay: Bool = true
    
    override func execute(_ image: CIImage, info: CMSampleBuffer?) -> CIImage {
        var output = image
        let extent = image.extent
        
        // 1. Tempelkan overlay WebView (full screen 9:16)
        if showWebOverlay, let webImg = webOverlayImage, webImg.extent.width > 0, webImg.extent.height > 0 {
            let scaleX = extent.width / webImg.extent.width
            let scaleY = extent.height / webImg.extent.height
            let scaledWeb = webImg.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            output = scaledWeb.composited(over: output)
        }
        
        // 2. Tempelkan logo statis (jika diaktifkan & gambar tersedia)
        if showLogo, let logo = logoImage, logo.extent.width > 0 {
            let targetWidth = extent.width * 0.22
            let scale = targetWidth / logo.extent.width
            let scaledLogo = logo.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let padding: CGFloat = 24
            let posY = extent.height - scaledLogo.extent.height - padding
            let positionedLogo = scaledLogo.transformed(
                by: CGAffineTransform(translationX: padding, y: posY)
            )
            output = positionedLogo.composited(over: output)
        }
        
        return output
    }
}

// MARK: - Stream Manager (RTMP + Camera + Audio)
final class StreamManager: ObservableObject {
    @Published var isStreaming = false
    @Published var statusText = "Standby"
    @Published var isMuted = false
    @Published var isUsingBackCamera = true
    
    @Published var rtmpURL: String = UserDefaults.standard.string(forKey: "rtmp_url") ?? "rtmp://push.tiktok.com/live/" {
        didSet { UserDefaults.standard.set(rtmpURL, forKey: "rtmp_url") }
    }
    @Published var streamKey: String = UserDefaults.standard.string(forKey: "stream_key") ?? "" {
        didSet { UserDefaults.standard.set(streamKey, forKey: "stream_key") }
    }
    @Published var overlayURL: String = UserDefaults.standard.string(forKey: "overlay_url") ?? "https://example.com/?overlay=1" {
        didSet { UserDefaults.standard.set(overlayURL, forKey: "overlay_url") }
    }
    @Published var is1080p: Bool = false
    
    let rtmpConnection = RTMPConnection()
    let rtmpStream: RTMPStream
    let overlayEffect = OverlayVideoEffect()
    
    init() {
        rtmpStream = RTMPStream(connection: rtmpConnection)
        configureAudioSession()
        configureStreamSettings()
        _ = rtmpStream.registerVideoEffect(overlayEffect)
    }
    
    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
    }
    
    func configureStreamSettings() {
        let width: CGFloat = is1080p ? 1080 : 720
        let height: CGFloat = is1080p ? 1920 : 1280
        let bitrate: UInt32 = is1080p ? 3800 * 1000 : 2500 * 1000
        
        rtmpStream.frameRate = 30
        rtmpStream.videoSettings.videoSize = CGSize(width: width, height: height)
        rtmpStream.videoSettings.bitRate = Int(bitrate)
        rtmpStream.audioSettings.bitRate = 128 * 1000
        
        rtmpStream.attachAudio(AVCaptureDevice.default(for: .audio))
        attachCamera()
    }
    
    func attachCamera() {
        let position: AVCaptureDevice.Position = isUsingBackCamera ? .back : .front
        if let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) {
            rtmpStream.attachCamera(camera)
        }
    }
    
    func flipCamera() {
        isUsingBackCamera.toggle()
        attachCamera()
    }
    
    func toggleMute() {
        isMuted.toggle()
        rtmpStream.hasAudio = !isMuted
    }
    
    func startStream() {
        guard !streamKey.isEmpty else {
            statusText = "Stream Key kosong"
            return
        }
        statusText = "LIVE"
        rtmpConnection.connect(rtmpURL)
        rtmpStream.publish(streamKey)
        isStreaming = true
    }
    
    func stopStream() {
        rtmpStream.close()
        rtmpConnection.close()
        isStreaming = false
        statusText = "Standby"
    }
}

// MARK: - Camera Preview (Metal)
struct CameraPreviewView: UIViewRepresentable {
    let stream: RTMPStream
    
    func makeUIView(context: Context) -> MTHKView {
        let view = MTHKView(frame: .zero)
        view.videoGravity = .resizeAspectFill
        view.attachStream(stream)
        return view
    }
    
    func updateUIView(_ uiView: MTHKView, context: Context) {}
}

// MARK: - Transparent WebView Overlay
struct WebOverlayView: UIViewRepresentable {
    let urlString: String
    let isVisible: Bool
    let onSnapshot: (CIImage?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSnapshot: onSnapshot)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        context.coordinator.startCapturing(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.isHidden = !isVisible
        if let url = URL(string: urlString), uiView.url?.absoluteString != urlString {
            uiView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopCapturing()
    }

    final class Coordinator: NSObject {
        let onSnapshot: (CIImage?) -> Void
        private var timer: Timer?

        init(onSnapshot: @escaping (CIImage?) -> Void) {
            self.onSnapshot = onSnapshot
        }

        func startCapturing(webView: WKWebView) {
            stopCapturing()
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak webView, weak self] _ in
                guard let webView = webView, let self = self, !webView.isHidden else { return }
                let config = WKSnapshotConfiguration()
                webView.takeSnapshot(with: config) { image, _ in
                    if let cgImage = image?.cgImage {
                        self.onSnapshot(CIImage(cgImage: cgImage))
                    }
                }
            }
        }

        func stopCapturing() {
            timer?.invalidate()
            timer = nil
        }
    }
}
```[cite: 8]

### Yang sudah beres di kode di atas
* `Int(bitrate)` sudah sesuai dengan tipe data `Int` pada `HaishinKit 1.9.9`[cite: 7, 8].
* `rtmpStream.hasAudio = !isMuted` menggantikan `audioSettings.muted`[cite: 7, 8].
* `_ = rtmpStream.registerVideoEffect(overlayEffect)` menghilangkan *warning* hasil tidak terpakai[cite: 7, 8].
* `struct WebOverlayView` sudah lengkap dengan `makeCoordinator()`, `makeUIView()`, `updateUIView()`, `dismantleUIView()`, dan `Coordinator` untuk mengambil snapshot overlay setiap 0,25 detik.

Jika sebelumnya di bagian bawah `StreamManager.swift` asli Anda tidak ada `struct ContentView`, tinggal *commit & push* file ini ke repo lalu jalankan ulang build di Codemagic. Kalau masih ada `struct` lain (seperti `ContentView` dengan `NavigationStack`) di file terpisah, pastikan `NavigationStack` diubah menjadi `NavigationView` agar cocok dengan target iOS 15.0[cite: 7].
