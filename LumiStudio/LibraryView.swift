import SwiftUI
import Photos
import PhotosUI

struct LibraryView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @State private var selectedItem: PhotosPickerItem?
    @State private var importError: String?

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                if library.photos.isEmpty {
                    ContentUnavailableView("观片台还是空的", systemImage: "photo.on.rectangle.angled",
                                           description: Text("拍摄照片，或从系统照片图库导入。"))
                        .padding(.top, 70)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(library.photos) { photo in
                            NavigationLink {
                                PhotoDetailView(photoID: photo.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .topTrailing) {
                                        if let image = library.image(for: photo) {
                                            Image(uiImage: image)
                                                .resizable().scaledToFill()
                                                .frame(height: 170).clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                        } else {
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(.gray.opacity(0.2)).frame(height: 170)
                                                .overlay(Image(systemName: "photo"))
                                        }
                                        if photo.isFavorite {
                                            Image(systemName: "heart.fill")
                                                .foregroundStyle(.white)
                                                .padding(8)
                                                .background(.black.opacity(0.45), in: Circle())
                                                .padding(8)
                                        }
                                    }
                                    HStack {
                                        Text(photo.createdAt, style: .date)
                                        Spacer(minLength: 4)
                                        Text(photo.originalFilename.components(separatedBy: ".").last?.uppercased() ?? "IMG")
                                    }
                                    .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("观片台")
            .toolbar {
                PhotosPicker(selection: $selectedItem, matching: .images) {
                    Label("导入", systemImage: "plus")
                }
            }
            .onChange(of: selectedItem) { _, item in
                Task {
                    guard let item else { return }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw PhotoStoreError.invalidImage
                        }
                        try library.importImageData(data)
                    } catch { importError = error.localizedDescription }
                    selectedItem = nil
                }
            }
            .alert("导入失败", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("好", role: .cancel) { importError = nil }
            } message: { Text(importError ?? "") }
        }
    }
}

struct PhotoDetailView: View {
    @EnvironmentObject private var library: PhotoLibraryStore
    @Environment(\.dismiss) private var dismiss
    let photoID: UUID
    @State private var errorMessage: String?
    @State private var showingDeleteConfirmation = false
    @State private var showOriginal = false

    private var photo: FilmPhoto? { library.photos.first(where: { $0.id == photoID }) }

    var body: some View {
        Group {
            if let photo {
                VStack(spacing: 14) {
                    Picker("版本", selection: $showOriginal) {
                        Text("成片").tag(false)
                        Text("底片（原片）").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if let image = showOriginal ? library.originalImage(for: photo) : library.image(for: photo) {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        ContentUnavailableView("照片文件不可用", systemImage: "photo.badge.exclamationmark")
                    }
                    Text(photo.originalFilename)
                        .font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    HStack(spacing: 24) {
                        Button {
                            do { try library.toggleFavorite(photoID: photoID) }
                            catch { errorMessage = error.localizedDescription }
                        } label: {
                            Label(photo.isFavorite ? "取消收藏" : "收藏",
                                  systemImage: photo.isFavorite ? "heart.slash" : "heart")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            saveToSystemAlbum(photo: photo)
                        } label: {
                            Label("存到系统相册", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)

                        Button(role: .destructive) { showingDeleteConfirmation = true } label: {
                            Label("删除", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            } else {
                ContentUnavailableView("照片已不存在", systemImage: "photo")
            }
        }
        .navigationTitle("照片详情")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("删除这张照片？", isPresented: $showingDeleteConfirmation, titleVisibility: .visible) {
            Button("删除照片", role: .destructive) {
                do { try library.remove(photoID: photoID); dismiss() }
                catch { errorMessage = error.localizedDescription }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("原始文件和显影成片都会从 LumiStudio 本地照片库中移除。")
        }
        .alert("提示", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private func saveToSystemAlbum(photo: FilmPhoto) {
        guard let image = showOriginal ? library.originalImage(for: photo) : library.image(for: photo) else {
            errorMessage = "照片文件不可用，无法保存。"
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in errorMessage = "没有系统相册写入权限，请在系统设置中允许。" }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, error in
                Task { @MainActor in
                    errorMessage = success ? "已保存到系统相册。" : "保存失败：\(error?.localizedDescription ?? "未知错误")"
                }
            }
        }
    }
}
