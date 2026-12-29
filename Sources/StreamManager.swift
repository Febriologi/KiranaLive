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
        rtmpStream.registerVideoEffect(overlayEffect)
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
        rtmpStream.videoSettings.bitRate = bitrate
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
        rtmpStream.audioSettings.muted = isMuted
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
        
        context.coordinator.startCapturing(webView: webView)
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }
    
    func updateUIView(_ uiView: WKWebView, context: Context) {
        uiView.isHidden = !isVisible
        if let url = URL(string: urlString), uiView.url?.absoluteString != urlString {
            uiView.load(URLRequest(url: url))
        }
    }
    
    class Coordinator: NSObject {
        let onSnapshot: (CIImage?) -> Void
        var timer: Timer?
        
        init(onSnapshot: @escaping (CIImage?) -> Void) {
            self.onSnapshot = onSnapshot
        }
        
        func startCapturing(webView: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak webView] _ in
                guard let webView = webView, !webView.isHidden else { return }
                let config = WKSnapshotConfiguration()
                webView.takeSnapshot(with: config) { image, _ in
                    if let uiImg = image {
                        self.onSnapshot(CIImage(image: uiImg))
                    }
                }
            }
        }
        
        deinit {
            timer?.invalidate()
        }
    }
}

// MARK: - Main UI (Gaya Prism Live Studio)
struct ContentView: View {
    @StateObject private var manager = StreamManager()
    @State private var showSettings = false
    @State private var showWebOverlay = true
    
    var body: some View {
        ZStack {
            CameraPreviewView(stream: manager.rtmpStream)
                .ignoresSafeArea()
            
            WebOverlayView(
                urlString: manager.overlayURL,
                isVisible: showWebOverlay
            ) { ciImage in
                manager.overlayEffect.webOverlayImage = ciImage
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            
            VStack {
                // Top Bar
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(manager.isStreaming ? Color.red : Color.gray)
                            .frame(width: 10, height: 10)
                        Text("\(manager.statusText) • \(manager.is1080p ? "1080p" : "720p") 30fps")
                            .font(.caption.bold())
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.5))
                    .clipShape(Capsule())
                    
                    Spacer()
                    
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                }
                .padding()
                
                Spacer()
                
                // Bottom Bar
                HStack(spacing: 24) {
                    Button {
                        showWebOverlay.toggle()
                        manager.overlayEffect.showWebOverlay = showWebOverlay
                    } label: {
                        Image(systemName: showWebOverlay ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                            .font(.title3)
                            .foregroundColor(showWebOverlay ? .yellow : .white)
                            .padding(12)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                    
                    Button {
                        if manager.isStreaming {
                            manager.stopStream()
                        } else {
                            manager.startStream()
                        }
                    } label: {
                        Text(manager.isStreaming ? "STOP" : "LIVE")
                            .font(.headline.bold())
                            .foregroundColor(.white)
                            .frame(width: 76, height: 76)
                            .background(manager.isStreaming ? Color.red : Color.blue)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                    }
                    
                    Button {
                        manager.toggleMute()
                    } label: {
                        Image(systemName: manager.isMuted ? "mic.slash.fill" : "mic.fill")
                            .font(.title3)
                            .foregroundColor(manager.isMuted ? .red : .white)
                            .padding(12)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                    
                    Button {
                        manager.flipCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(12)
                            .background(.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                }
                .padding(.bottom, 28)
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                Form {
                    Section("Koneksi RTMP TikTok") {
                        TextField("Server URL (rtmp://...)", text: $manager.rtmpURL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("Stream Key", text: $manager.streamKey)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                    
                    Section("Overlay") {
                        TextField("URL Web Overlay", text: $manager.overlayURL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                    
                    Section("Kualitas Video") {
                        Toggle("Resolusi 1080p (30fps)", isOn: $manager.is1080p)
                            .onChange(of: manager.is1080p) { _ in
                                manager.configureStreamSettings()
                            }
                    }
                }
                .navigationTitle("Pengaturan Stream")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Selesai") { showSettings = false }
                    }
                }
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }
}

