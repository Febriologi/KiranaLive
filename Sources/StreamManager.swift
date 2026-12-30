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
    @Published var is
