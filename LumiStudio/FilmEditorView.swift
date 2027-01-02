import SwiftUI

struct FilmEditorView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @State private var settings = FilmSettings()
    @State private var selectedPhotoID: UUID?
    @State private var batchPhotoIDs: Set<UUID> = []
    @State private var previewImage: UIImage?
    @State private var exportURL: URL?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("选择照片") {
                    if library.photos.isEmpty {
                        Text("先拍摄或导入一张照片。")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("当前照片", selection: $selectedPhotoID) {
                            ForEach(library.photos) { photo in
                                Text(photo.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .tag(Optional(photo.id))
                            }
                        }
                    }
                }

                Section("批量显影") {
                    Text("选择多张照片，统一使用当前配方。原片会保留，每张照片生成独立 JPEG 成片。")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(library.photos) { photo in
                        Toggle(isOn: Binding(
                            get: { batchPhotoIDs.contains(photo.id) },
                            set: { selected in
                                if selected { batchPhotoIDs.insert(photo.id) }
                                else { batchPhotoIDs.remove(photo.id) }
                            }
                        )) {
                            Text(photo.createdAt.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                    HStack {
                        Button("全选") { batchPhotoIDs = Set(library.photos.map(\.id)) }
                        Button("清空") { batchPhotoIDs.removeAll() }
                    }
                    Button("批量应用当前配方（\(batchPhotoIDs.count) 张）") { developBatch() }
                        .disabled(batchPhotoIDs.isEmpty)
                }

                if let previewImage {
                    Section("显影预览") {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }

                Section("胶片配方") {
                    Picker("预设", selection: Binding(
                        get: { settings.presetID },
                        set: { newPreset in
                            // Each filter loads its own parameter defaults;
                            // tweaks after that belong to this photo.
                            let intensity = settings.filterIntensity
                            settings = FilmSettings.defaults(for: newPreset)
                            settings.filterIntensity = intensity
                        }
                    )) {
                        ForEach(FilmSettings.presetGroups) { group in
                            Section(group.title) {
                                ForEach(group.presets) { preset in
                                    Text(preset.name).tag(preset.id)
                                }
                            }
                        }
                    }
                    if let selectedPreset = FilmSettings.presets.first(where: { $0.id == settings.presetID }) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(selectedPreset.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Text(selectedPreset.isManufacturerMode ? "依据厂商公开风格说明独立调校 · 非官方 LUT" : "LumiStudio 独立配方")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 3)
                    }
                    slider("滤镜强度", value: $settings.filterIntensity, range: 0...1)
                    slider("曝光", value: $settings.exposure, range: -3...3)
                    slider("色温", value: $settings.temperature, range: -100...100)
                    slider("色调", value: $settings.tint, range: -100...100)
                    slider("对比度", value: $settings.contrast, range: -100...100)
                    slider("饱和度", value: $settings.saturation, range: -100...100)
                }

                Section("胶片质感") {
                    slider("颗粒强度", value: $settings.grainAmount, range: 0...1)
                    slider("颗粒尺寸", value: $settings.grainSize, range: 0...1)
                    slider("暗角", value: $settings.vignette, range: 0...1)
                    slider("柔光", value: $settings.softFocus, range: 0...1)
                }

                Section("输出") {
                    Button("生成显影预览") { refreshPreview() }
                        .disabled(selectedPhotoID == nil)
                    Button("应用显影并保存照片") { developSelectedPhoto() }
                        .disabled(selectedPhotoID == nil)
                    Button("导出 TIFF") { exportTIFF() }
                        .disabled(selectedPhotoID == nil)
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("分享 / 保存 TIFF 文件", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                if let statusMessage {
                    Section { Text(statusMessage).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("胶片显影")
            .onAppear {
                if selectedPhotoID == nil { selectedPhotoID = library.photos.first?.id }
            }
            .onChange(of: selectedPhotoID) { _, newID in
                guard let newID, let photo = library.photos.first(where: { $0.id == newID }) else { return }
                settings = photo.settings
                // Older project records may reference presets no longer shown in the curated catalog.
                // Keep the original record untouched until the user saves; show Neutral as the safe UI fallback.
                if !FilmSettings.presets.contains(where: { $0.id == settings.presetID }) {
                    settings.presetID = "neutral"
                }
                previewImage = nil
                exportURL = nil
            }
            .onChange(of: settings) { _, _ in
                if selectedPhotoID != nil { refreshPreview() }
            }
        }
    }

    private func refreshPreview() {
        guard let id = selectedPhotoID,
              let photo = library.photos.first(where: { $0.id == id }),
              let source = UIImage(contentsOfFile: library.fileURL(for: photo.originalFilename).path) else { return }
        previewImage = FilmRenderer().render(source, settings: settings)
        statusMessage = previewImage == nil ? "预览生成失败。" : "预览已生成；原始照片未被修改。"
    }

    private func developSelectedPhoto() {
        guard let id = selectedPhotoID else { return }
        do {
            try library.updateSettings(photoID: id, settings: settings)
            try library.develop(photoID: id)
            refreshPreview()
            statusMessage = "显影完成，已保存独立 JPEG 成片。原始文件仍然保留。"
        } catch { statusMessage = error.localizedDescription }
    }

    private func developBatch() {
        do {
            let result = try library.developBatch(photoIDs: batchPhotoIDs, settings: settings)
            if result.failedIDs.isEmpty {
                statusMessage = "批量显影完成：成功生成 \(result.successCount) 张照片。"
            } else {
                statusMessage = "批量显影完成：成功 \(result.successCount) 张，失败 \(result.failedIDs.count) 张。失败照片的原片均已保留。"
            }
        } catch { statusMessage = error.localizedDescription }
    }

    private func exportTIFF() {
        guard let id = selectedPhotoID else { return }
        do {
            try library.updateSettings(photoID: id, settings: settings)
            exportURL = try library.exportTIFF(photoID: id)
            statusMessage = "TIFF 文件已生成，可通过分享按钮保存到文件或其他 App。"
        } catch { statusMessage = error.localizedDescription }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
