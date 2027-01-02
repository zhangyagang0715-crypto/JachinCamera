import PhotosUI
import SwiftUI

/// Camera screen modelled on the system Camera app: black top/bottom bars,
/// a mode-style filter strip above the shutter, thumbnail on the left,
/// flip-camera on the right, white ring shutter in the centre.
/// The preview is live-filtered: selecting a filter changes the preview
/// immediately, and the same filter is baked into the developed copy while
/// the original negative is retained untouched.
struct CaptureView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @StateObject private var camera = CameraService()
    @State private var useRAW = false
    @State private var selectedPresetID = "fuji_nc"
    @State private var pickerItem: PhotosPickerItem?
    @State private var status: String?
    @State private var lastThumbnail: UIImage?

    private var shortName: (FilmPreset) -> String {
        { preset in
            switch preset.id {
            case "neutral": return "原片"
            case "fuji_nc": return "NC"
            case "fuji_cc": return "CC"
            case "hasselblad_natural": return "哈苏"
            case "leica_natural": return "徕卡"
            case "leica_chrome": return "Chrome"
            case "lumix_cinema": return "Cinema"
            case "lumix_cinelike_v": return "Cinelike"
            case "ricoh_positive": return "理光正片"
            case "ricoh_negative": return "理光负片"
            default: return preset.name
            }
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Live filtered preview
            Group {
                if let frame = camera.previewFrame {
                    Image(uiImage: frame)
                        .resizable()
                        .scaledToFill()
                } else if camera.isConfigured {
                    CameraPreview(session: camera.session)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill").font(.system(size: 40))
                        Text(camera.errorMessage ?? "准备相机…")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 32)
                        if !camera.permissionGranted && camera.errorMessage != nil {
                            Button("重新检查权限") { camera.requestAccessAndConfigure() }
                                .buttonStyle(.borderedProminent)
                                .tint(.yellow)
                                .foregroundStyle(.black)
                        }
                    }
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar, like system Camera
                HStack {
                    Button {
                        useRAW.toggle()
                    } label: {
                        Text(useRAW ? "RAW" : "HEIF")
                            .font(.caption.weight(.semibold).monospaced())
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.black.opacity(0.45), in: Capsule())
                            .foregroundStyle(useRAW ? .yellow : .white)
                    }
                    Spacer()
                    Text(FilmSettings.presets.first(where: { $0.id == selectedPresetID })?.name ?? "")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .shadow(radius: 3)
                    Spacer()
                    Image(systemName: "bolt.slash.fill")
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.35), in: Circle())
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Spacer()

                if let status {
                    Text(status)
                        .font(.caption)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.55), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 10)
                }

                // Filter strip, styled like the system mode selector
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 26) {
                            ForEach(FilmSettings.presets) { preset in
                                Button(shortName(preset)) {
                                    selectedPresetID = preset.id
                                    camera.livePresetID = preset.id
                                }
                                .id(preset.id)
                                .font(.subheadline.weight(selectedPresetID == preset.id ? .bold : .medium))
                                .foregroundStyle(selectedPresetID == preset.id ? .yellow : .white)
                                .shadow(radius: 3)
                            }
                        }
                        .padding(.horizontal, 24)
                    }
                    .onChange(of: selectedPresetID) { _, id in
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                .padding(.bottom, 18)

                // Shutter row
                HStack {
                    // Album thumbnail (system album import)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Group {
                            if let lastThumbnail {
                                Image(uiImage: lastThumbnail)
                                    .resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo.on.rectangle")
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Color.white.opacity(0.15))
                            }
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white, lineWidth: 1.5))
                    }

                    Spacer()

                    // Shutter: white ring + white disc, system style
                    Button {
                        capture()
                    } label: {
                        ZStack {
                            Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72)
                            Circle().fill(.white).frame(width: 60, height: 60)
                            if camera.isCapturing {
                                ProgressView().tint(.black)
                            }
                        }
                    }
                    .disabled(!camera.isConfigured || camera.isCapturing)
                    .opacity(camera.isConfigured ? 1 : 0.4)

                    Spacer()

                    Button {
                        camera.switchCamera()
                    } label: {
                        Image(systemName: "camera.rotate.fill")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(.black.opacity(0.4), in: Circle())
                    }
                    .disabled(!camera.isConfigured || camera.isCapturing)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 14)
            }
        }
        .task {
            camera.livePresetID = selectedPresetID
            camera.requestAccessAndConfigure()
        }
        .onAppear { camera.startSession() }
        .onDisappear { camera.stopSession() }
        .onChange(of: camera.errorMessage) { _, message in
            if let message { status = message }
        }
        .onChange(of: pickerItem) { _, item in
            Task {
                guard let item else { return }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw PhotoStoreError.invalidImage
                    }
                    try importAndDevelop(data)
                    status = "已从系统相册导入 · 底片保留"
                } catch {
                    status = "导入失败：\(error.localizedDescription)"
                }
                pickerItem = nil
            }
        }
    }

    private func capture() {
        camera.capture(useRAW: useRAW) { data, error in
            guard let data else {
                status = error ?? "拍摄失败"
                return
            }
            do {
                try importAndDevelop(data)
                status = "底片已保留 · 成片已显影"
            } catch {
                status = "保存失败：\(error.localizedDescription)"
            }
        }
    }

    private func importAndDevelop(_ data: Data) throws {
        let settings = FilmSettings.defaults(for: selectedPresetID)
        let id = try library.importImageData(data, settings: settings)
        try library.develop(photoID: id)
        if let photo = library.photos.first(where: { $0.id == id }) {
            lastThumbnail = library.image(for: photo)
        }
    }
}
