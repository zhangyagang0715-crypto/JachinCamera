import PhotosUI
import SwiftUI

/// Camera screen with an original LumiStudio plum-and-amber visual identity.
/// The live preview and still-photo development share the same FilmEngine LUT.
struct CaptureView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @StateObject private var camera = CameraService()
    @State private var useRAW = false
    @State private var selectedPresetID = "fuji_nc"
    @State private var pickerItem: PhotosPickerItem?
    @State private var status: String?
    @State private var lastThumbnail: UIImage?

    private let plum = Color(red: 0.19, green: 0.16, blue: 0.22)
    private let panel = Color(red: 0.27, green: 0.23, blue: 0.30)
    private let amber = Color(red: 1.00, green: 0.70, blue: 0.04)

    private var selectedPreset: FilmPreset? {
        FilmSettings.presets.first(where: { $0.id == selectedPresetID })
    }

    private func shortName(_ preset: FilmPreset) -> String {
        switch preset.id {
        case "neutral": return "原片"
        case "fuji_nc": return "NC · 自然柔和"
        case "fuji_cc": return "CC · 经典色彩"
        case "hasselblad_natural": return "HNCS · Natural"
        case "leica_natural": return "Leica Natural"
        case "leica_chrome": return "Leica Chrome"
        case "lumix_cinema": return "Cinelike D"
        case "lumix_cinelike_v": return "Cinelike V"
        case "ricoh_positive": return "Ricoh 正片"
        case "ricoh_negative": return "Ricoh 负片"
        default: return preset.name
        }
    }

    var body: some View {
        ZStack {
            plum.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                    .padding(.bottom, 16)

                preview
                    .padding(.horizontal, 18)
                    .frame(maxHeight: .infinity)

                presetSelector
                    .padding(.top, 14)
                    .padding(.bottom, 12)

                captureInformation
                    .padding(.horizontal, 22)
                    .padding(.vertical, 13)
                    .background(panel.opacity(0.82))

                shutterControls
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
            }
        }
        .preferredColorScheme(.dark)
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
                    status = "已导入照片 · 原片已保留"
                } catch {
                    status = "导入失败：\(error.localizedDescription)"
                }
                pickerItem = nil
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("LUMI STUDIO")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .tracking(2.4)
                    .foregroundStyle(amber)
                Text("FILM CAMERA · 01")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .tracking(2.0)
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer()
            Button { useRAW.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: useRAW ? "camera.raw" : "camera")
                    Text(useRAW ? "ProRAW" : "HEIF")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(useRAW ? plum : .white)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(useRAW ? amber : .white.opacity(0.10), in: Capsule())
            }
            .accessibilityLabel(useRAW ? "切换为 HEIF" : "切换为 ProRAW")
        }
    }

    private var preview: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Group {
                    if let frame = camera.previewFrame {
                        Image(uiImage: frame)
                            .resizable()
                            .scaledToFill()
                    } else if camera.isConfigured {
                        CameraPreview(session: camera.session)
                    } else {
                        ZStack {
                            Color.black.opacity(0.28)
                            VStack(spacing: 12) {
                                Image(systemName: "camera.aperture")
                                    .font(.system(size: 42, weight: .light))
                                    .foregroundStyle(amber)
                                Text(camera.errorMessage ?? "正在准备相机…")
                                    .font(.footnote)
                                    .foregroundStyle(.white.opacity(0.8))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)
                                if !camera.permissionGranted && camera.errorMessage != nil {
                                    Button("重新检查权限") { camera.requestAccessAndConfigure() }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(plum)
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(amber, in: Capsule())
                                }
                            }
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()

                // Subtle viewfinder guides, purely visual and not baked into photos.
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.white.opacity(0.18)).frame(height: 0.5) }
                    }
                    Spacer()
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { _ in Rectangle().fill(.white.opacity(0.18)).frame(height: 0.5) }
                    }
                }
                .padding(.vertical, geometry.size.height / 3)
                .allowsHitTesting(false)

                HStack {
                    Label("LIVE VIEW", systemImage: "circle.fill")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.black.opacity(0.38), in: Capsule())
                    Spacer()
                    Text(selectedPreset?.family.uppercased() ?? "FILM")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(amber)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.black.opacity(0.38), in: Capsule())
                }
                .padding(13)

                if let status {
                    VStack {
                        Spacer()
                        Text(status)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(.black.opacity(0.62), in: Capsule())
                            .padding(.bottom, 14)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous)
                .stroke(.white.opacity(0.13), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
        }
        .aspectRatio(0.78, contentMode: .fit)
    }

    private var presetSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("FILM SIMULATION")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.7)
                    .foregroundStyle(.white.opacity(0.58))
                Spacer()
                Text(selectedPreset?.name ?? "原片")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(amber)
                    .lineLimit(1)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(FilmSettings.presets) { preset in
                            let active = selectedPresetID == preset.id
                            Button {
                                selectedPresetID = preset.id
                                camera.livePresetID = preset.id
                            } label: {
                                Text(shortName(preset))
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? plum : .white.opacity(0.88))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(active ? amber : .white.opacity(0.10), in: Capsule())
                                    .overlay(Capsule().stroke(active ? .clear : .white.opacity(0.08), lineWidth: 1))
                            }
                            .id(preset.id)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .onChange(of: selectedPresetID) { _, id in
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private var captureInformation: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(useRAW ? "主摄 · Apple ProRAW" : "主摄 · HEIF")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                Text("LUMI FILM COLOR ENGINE")
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Circle().fill(amber).frame(width: 6, height: 6)
                Text("滤镜实时预览")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(amber)
            }
        }
    }

    private var shutterControls: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                VStack(spacing: 6) {
                    Group {
                        if let lastThumbnail {
                            Image(uiImage: lastThumbnail).resizable().scaledToFill()
                        } else {
                            Image(systemName: "rectangle.stack")
                                .font(.system(size: 23, weight: .light))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 54, height: 54)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.24), lineWidth: 1))
                    Text("观片台")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 12)

            Button(action: capture) {
                ZStack {
                    Circle().stroke(.white.opacity(0.9), lineWidth: 2).frame(width: 82, height: 82)
                    Circle().stroke(amber.opacity(0.55), lineWidth: 1).frame(width: 74, height: 74)
                    Circle().fill(amber).frame(width: 62, height: 62)
                    if camera.isCapturing { ProgressView().tint(plum) }
                }
            }
            .disabled(!camera.isConfigured || camera.isCapturing)
            .opacity(camera.isConfigured ? 1 : 0.45)
            .accessibilityLabel("拍摄")

            Spacer(minLength: 12)

            Button { camera.switchCamera() } label: {
                VStack(spacing: 6) {
                    Image(systemName: "camera.rotate")
                        .font(.system(size: 23, weight: .regular))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 54, height: 54)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.24), lineWidth: 1))
                    Text("切换镜头")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .buttonStyle(.plain)
            .disabled(!camera.isConfigured || camera.isCapturing)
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
