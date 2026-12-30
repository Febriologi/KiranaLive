import SwiftUI

struct ContentView: View {
    @StateObject private var streamManager = StreamManager()
    @State private var showOverlay = true
    @State private var showSettings = false

    var body: some View {
        ZStack {
            // 1. Preview Kamera (Full Screen)
            CameraPreviewView(stream: streamManager.rtmpStream)
                .ignoresSafeArea()

            // 2. Web Overlay Transparan
            WebOverlayView(
                urlString: streamManager.overlayURL,
                isVisible: showOverlay
            ) { image in
                streamManager.overlayEffect.webOverlayImage = image
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // 3. Kontrol UI
            VStack {
                // Bar Atas: Status & Pengaturan
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(streamManager.isStreaming ? Color.red : Color.gray)
                            .frame(width: 10, height: 10)
                        Text(streamManager.statusText)
                            .font(.caption.bold())
                            .foregroundColor(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.6))
                    .clipShape(Capsule())

                    Spacer()

                    Button {
                        showOverlay.toggle()
                        streamManager.overlayEffect.showWebOverlay = showOverlay
                    } label: {
                        Image(systemName: showOverlay ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle.slash")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)

                Spacer()

                // Bar Bawah: Mute, Live/Stop, Flip Kamera
                HStack(spacing: 36) {
                    Button {
                        streamManager.toggleMute()
                    } label: {
                        Image(systemName: streamManager.isMuted ? "mic.slash.fill" : "mic.fill")
                            .font(.title2)
                            .foregroundColor(streamManager.isMuted ? .red : .white)
                            .frame(width: 56, height: 56)
                            .background(Color.black.opacity(0.65))
                            .clipShape(Circle())
                    }

                    Button {
                        if streamManager.isStreaming {
                            streamManager.stopStream()
                        } else {
                            streamManager.startStream()
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 4)
                                .frame(width: 76, height: 76)
                            RoundedRectangle(cornerRadius: streamManager.isStreaming ? 8 : 34)
                                .fill(Color.red)
                                .frame(
                                    width: streamManager.isStreaming ? 32 : 62,
                                    height: streamManager.isStreaming ? 32 : 62
                                )
                        }
                    }

                    Button {
                        streamManager.flipCamera()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                            .font(.title2)
                            .foregroundColor(.white)
                            .frame(width: 56, height: 56)
                            .background(Color.black.opacity(0.65))
                            .clipShape(Circle())
                    }
                }
                .padding(.bottom, 28)
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationView {
                Form {
                    Section(header: Text("Server RTMP")) {
                        TextField("RTMP URL", text: $streamManager.rtmpURL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("Stream Key", text: $streamManager.streamKey)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }

                    Section(header: Text("Web Overlay")) {
                        TextField("https://...", text: $streamManager.overlayURL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Toggle("Tampilkan Overlay", isOn: $showOverlay)
                            .onChange(of: showOverlay) { newValue in
                                streamManager.overlayEffect.showWebOverlay = newValue
                            }
                    }

                    Section(header: Text("Kualitas Video")) {
                        Toggle("1080p (3800 kbps)", isOn: $streamManager.is1080p)
                            .onChange(of: streamManager.is1080p) { _ in
                                streamManager.configureStreamSettings()
                            }
                    }
                }
                .navigationTitle("Pengaturan Stream")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Selesai") {
                            showSettings = false
                        }
                    }
                }
            }
        }
    }
}
