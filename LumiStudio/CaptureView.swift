import SwiftUI

struct CaptureView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @StateObject private var camera = CameraService()
    @State private var useRAW = false
    @State private var status = "准备相机…"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.isConfigured {
                CameraPreview(session: camera.session).ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.system(size: 44))
                    Text(camera.errorMessage ?? status)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 28)
                    if !camera.permissionGranted && camera.errorMessage != nil {
                        Button("重新检查权限") { camera.requestAccessAndConfigure() }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                    }
                }
            }

            VStack {
                HStack {
                    Text("LUMI STUDIO").font(.headline).tracking(2)
                    Spacer()
                    Toggle("RAW", isOn: $useRAW)
                        .labelsHidden()
                        .tint(.orange)
                    Text(useRAW ? "RAW" : "HEIF")
                        .font(.caption.monospaced())
                }
                .padding()

                Spacer()

                HStack(alignment: .center) {
                    Button {
                        camera.switchCamera()
                    } label: {
                        Image(systemName: "camera.rotate.fill")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(.black.opacity(0.35), in: Circle())
                    }
                    .disabled(!camera.isConfigured || camera.isCapturing)
                    .opacity(camera.isConfigured ? 1 : 0.4)

                    Spacer()

                    Button {
                        camera.capture(useRAW: useRAW) { data, error in
                            guard let data else {
                                status = error ?? "拍摄失败"
                                return
                            }
                            do {
                                try library.importImageData(data)
                                status = "已保存到观片台"
                            } catch {
                                status = "保存失败：\(error.localizedDescription)"
                            }
                        }
                    } label: {
                        ZStack {
                            Circle().fill(.white).frame(width: 76, height: 76)
                            Circle().stroke(.black.opacity(0.25), lineWidth: 3).padding(7)
                            if camera.isCapturing {
                                ProgressView().tint(.black)
                            }
                        }
                    }
                    .disabled(!camera.isConfigured || camera.isCapturing)
                    .opacity(camera.isConfigured ? 1 : 0.45)

                    Spacer()

                    Image(systemName: camera.isFrontCamera ? "person.crop.circle" : "camera.metering.center.weighted")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                }
                Text(camera.isCapturing ? "正在处理照片…" : status)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(.top, 10)
            }
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .task { camera.requestAccessAndConfigure() }
        .onAppear { camera.startSession() }
        .onDisappear { camera.stopSession() }
        .onChange(of: camera.isConfigured) { _, ready in
            if ready { status = "相机已就绪" }
        }
        .onChange(of: camera.errorMessage) { _, message in
            if let message { status = message }
        }
    }
}
