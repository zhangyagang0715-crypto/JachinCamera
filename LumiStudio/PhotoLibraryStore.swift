import Foundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class PhotoLibraryStore: ObservableObject {
    @Published private(set) var photos: [FilmPhoto] = []
    private let indexName = "library-index.json"
    private let renderer = FilmRenderer()

    init() { loadIndex() }

    var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func fileURL(for name: String) -> URL { documentsURL.appendingPathComponent(name) }

    /// The imported/captured file is the retained original negative; it is
    /// never overwritten. Developed results are separate files.
    @discardableResult
    func importImageData(_ data: Data, fileExtension: String? = nil,
                         settings: FilmSettings = FilmSettings()) throws -> UUID {
        guard !data.isEmpty else { throw PhotoStoreError.invalidImage }
        let resolvedExtension = fileExtension ?? Self.fileExtension(for: data)
        let name = "original-\(UUID().uuidString).\(resolvedExtension)"
        let destination = fileURL(for: name)
        try data.write(to: destination, options: .atomic)
        var photo = FilmPhoto(originalFilename: name)
        photo.settings = settings
        var updated = photos
        updated.insert(photo, at: 0)
        do { try saveIndex(updated); photos = updated }
        catch { try? FileManager.default.removeItem(at: destination); throw error }
        return photo.id
    }

    func originalImage(for photo: FilmPhoto) -> UIImage? {
        UIImage(contentsOfFile: fileURL(for: photo.originalFilename).path)
    }

    func addCapturedFile(_ data: Data, fileExtension: String) throws {
        try importImageData(data, fileExtension: fileExtension)
    }

    func developedImage(for photo: FilmPhoto) -> UIImage? {
        guard let source = UIImage(contentsOfFile: fileURL(for: photo.originalFilename).path) else { return nil }
        return renderer.render(source, settings: photo.settings)
    }

    func develop(photoID: UUID) throws {
        guard let index = photos.firstIndex(where: { $0.id == photoID }),
              let source = UIImage(contentsOfFile: fileURL(for: photos[index].originalFilename).path),
              let rendered = renderer.render(source, settings: photos[index].settings),
              let data = renderer.jpegData(rendered) else { throw PhotoStoreError.developFailed }
        let name = "developed-\(photoID.uuidString).jpg"
        let destination = fileURL(for: name)
        try data.write(to: destination, options: .atomic)
        var updated = photos
        updated[index].developedFilename = name
        do { try saveIndex(updated); photos = updated }
        catch { try? FileManager.default.removeItem(at: destination); throw error }
    }

    /// Develop a selected group in sequence to keep memory use predictable.
    /// The library index is committed once after all rendered files are written.
    func developBatch(photoIDs: Set<UUID>, settings: FilmSettings) throws -> (successCount: Int, failedIDs: [UUID]) {
        let selected = photos.filter { photoIDs.contains($0.id) }
        guard !selected.isEmpty else { throw PhotoStoreError.photoNotFound }

        var updated = photos
        var createdFiles: [URL] = []
        var failedIDs: [UUID] = []
        var successCount = 0

        for photo in selected {
            guard let index = updated.firstIndex(where: { $0.id == photo.id }),
                  let source = UIImage(contentsOfFile: fileURL(for: photo.originalFilename).path),
                  let rendered = renderer.render(source, settings: settings),
                  let data = renderer.jpegData(rendered) else {
                failedIDs.append(photo.id)
                continue
            }

            let name = "developed-\(photo.id.uuidString)-\(UUID().uuidString).jpg"
            let destination = fileURL(for: name)
            do {
                try data.write(to: destination, options: .atomic)
                createdFiles.append(destination)
                updated[index].settings = settings
                updated[index].developedFilename = name
                successCount += 1
            } catch {
                failedIDs.append(photo.id)
            }
        }

        guard successCount > 0 else { return (0, failedIDs) }
        do {
            try saveIndex(updated)
            photos = updated
        } catch {
            for url in createdFiles { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        return (successCount, failedIDs)
    }

    func exportTIFF(photoID: UUID) throws -> URL {
        guard let photo = photos.first(where: { $0.id == photoID }),
              let source = UIImage(contentsOfFile: fileURL(for: photo.originalFilename).path),
              let rendered = renderer.render(source, settings: photo.settings) else {
            throw PhotoStoreError.developFailed
        }
        let url = documentsURL.appendingPathComponent("LumiStudio-\(photoID.uuidString).tiff")
        try renderer.writeTIFF(rendered, to: url)
        return url
    }

    private static func fileExtension(for data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { return "jpg" }
        let identifier = type as String
        if identifier == UTType.heic.identifier || identifier == UTType.heif.identifier { return "heic" }
        if identifier == UTType.png.identifier { return "png" }
        if identifier == UTType.tiff.identifier { return "tiff" }
        if let utType = UTType(identifier), utType.conforms(to: .rawImage) { return "dng" }
        if identifier == UTType.jpeg.identifier { return "jpg" }
        return "img"
    }

    func image(for photo: FilmPhoto) -> UIImage? {
        let displayName = photo.developedFilename ?? photo.originalFilename
        return UIImage(contentsOfFile: fileURL(for: displayName).path)
    }

    func updateSettings(photoID: UUID, settings: FilmSettings) throws {
        guard let index = photos.firstIndex(where: { $0.id == photoID }) else { throw PhotoStoreError.photoNotFound }
        var updated = photos
        updated[index].settings = settings
        try saveIndex(updated)
        photos = updated
    }

    func toggleFavorite(photoID: UUID) throws {
        guard let index = photos.firstIndex(where: { $0.id == photoID }) else { throw PhotoStoreError.photoNotFound }
        var updated = photos
        updated[index].isFavorite.toggle()
        try saveIndex(updated)
        photos = updated
    }

    func remove(photoID: UUID) throws {
        guard let index = photos.firstIndex(where: { $0.id == photoID }) else { throw PhotoStoreError.photoNotFound }
        let photo = photos[index]
        var updated = photos
        updated.remove(at: index)
        try saveIndex(updated)
        photos = updated

        var cleanupErrors: [Error] = []
        for name in [photo.originalFilename, photo.developedFilename].compactMap({ $0 }) {
            do { try FileManager.default.removeItem(at: fileURL(for: name)) }
            catch where (error as NSError).code == NSFileNoSuchFileError { continue }
            catch { cleanupErrors.append(error) }
        }
        if !cleanupErrors.isEmpty { throw PhotoStoreError.cleanupFailed }
    }

    private func loadIndex() {
        let url = fileURL(for: indexName)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([FilmPhoto].self, from: data) else { return }
        photos = decoded
    }

    private func saveIndex(_ value: [FilmPhoto]) throws {
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: fileURL(for: indexName), options: .atomic)
        } catch { throw PhotoStoreError.indexSaveFailed(error.localizedDescription) }
    }
}

enum PhotoStoreError: LocalizedError {
    case developFailed
    case invalidImage
    case photoNotFound
    case cleanupFailed
    case indexSaveFailed(String)

    var errorDescription: String? {
        switch self {
        case .developFailed: return "照片显影失败，请检查原始文件是否完整。"
        case .invalidImage: return "文件内容为空，无法导入。"
        case .photoNotFound: return "找不到这张照片，请刷新照片库后重试。"
        case .cleanupFailed: return "照片已从图库移除，但部分旧文件未能清理；可稍后检查存储空间。"
        case .indexSaveFailed(let detail): return "照片库索引保存失败：\(detail)"
        }
    }
}
