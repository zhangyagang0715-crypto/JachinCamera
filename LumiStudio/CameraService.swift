import AVFoundation
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import QuartzCore
import UIKit

@MainActor
final class CameraService: NSObject, ObservableObject {
    @Published private(set) var permissionGranted = false
    @Published private(set) var isConfigured = false
    @Published private(set) var isConfiguring = false
    @Published private(set) var isCapturing = false
    @Published private(set) var isFrontCamera = false
    @Published var errorMessage: String?
    /// Live filtered preview frame; nil until the first frame arrives.
    @Published private(set) var previewFrame: UIImage?
    /// Filter applied to the live preview. Set from the UI.
    var livePresetID: String = "fuji_nc" {
        didSet { previewProcessor.presetID = livePresetID }
    }

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "LumiStudio.CameraSession", qos: .userInitiated)
    private var videoInput: AVCaptureDeviceInput?
    private var captureCompletion: ((Data?, String?) -> Void)?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let previewProcessor = PreviewProcessor()

    func requestAccessAndConfigure() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permissionGranted = true
            configureIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    self.permissionGranted = granted
                    if granted {
                        self.configureIfNeeded()
                    } else {
                        self.errorMessage = "需要相机权限才能拍摄。请在系统设置中允许 LumiStudio 使用相机。"
                    }
                }
            }
        case .denied:
            permissionGranted = false
            errorMessage = "相机权限已关闭。请前往系统设置 > 隐私与安全性 > 相机开启权限。"
        case .restricted:
            permissionGranted = false
            errorMessage = "此设备当前受到限制，无法使用相机。"
        @unknown default:
            permissionGranted = false
            errorMessage = "无法确认相机权限状态。"
        }
    }

    private func configureIfNeeded() {
        guard permissionGranted else { return }
        if isConfigured {
            startSession()
            return
        }
        guard !isConfiguring else { return }
        isConfiguring = true
        errorMessage = nil

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo

            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: camera),
                  self.session.canAddInput(input),
                  self.session.canAddOutput(self.output),
                  self.session.canAddOutput(self.videoOutput) else {
                self.session.commitConfiguration()
                Task { @MainActor in
                    self.isConfiguring = false
                    self.errorMessage = "无法初始化后置相机。请检查设备相机状态后重试。"
                }
                return
            }

            self.session.addInput(input)
            self.session.addOutput(self.output)
            self.session.addOutput(self.videoOutput)
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.previewProcessor.onFrame = { [weak self] image in
                Task { @MainActor in self?.previewFrame = image }
            }
            self.videoOutput.setSampleBufferDelegate(
                self.previewProcessor,
                queue: DispatchQueue(label: "LumiStudio.PreviewFrames", qos: .userInitiated))
            // Must raise the output ceiling before requesting .quality on a
            // capture; requesting more than maxPhotoQualityPrioritization
            // throws an exception and crashes on shutter tap.
            self.output.maxPhotoQualityPrioritization = .quality
            if self.output.isLivePhotoCaptureSupported {
                self.output.isLivePhotoCaptureEnabled = false
            }
            self.videoInput = input
            self.session.commitConfiguration()
            self.session.startRunning()

            Task { @MainActor in
                self.isConfiguring = false
                self.isConfigured = true
                self.isFrontCamera = false
            }
        }
    }

    func startSession() {
        guard permissionGranted else {
            requestAccessAndConfigure()
            return
        }
        if !isConfigured {
            configureIfNeeded()
            return
        }
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func switchCamera() {
        guard isConfigured, !isCapturing else { return }
        let targetPosition: AVCaptureDevice.Position = isFrontCamera ? .back : .front

        sessionQueue.async { [weak self] in
            guard let self,
                  let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: targetPosition),
                  let newInput = try? AVCaptureDeviceInput(device: device) else {
                Task { @MainActor in self?.errorMessage = "当前设备不支持切换到该摄像头。" }
                return
            }

            self.session.beginConfiguration()
            let oldInput = self.videoInput
            if let oldInput { self.session.removeInput(oldInput) }

            guard self.session.canAddInput(newInput) else {
                if let oldInput, self.session.canAddInput(oldInput) {
                    self.session.addInput(oldInput)
                }
                self.session.commitConfiguration()
                Task { @MainActor in self.errorMessage = "切换摄像头失败，已尝试恢复原摄像头。" }
                return
            }

            self.session.addInput(newInput)
            self.videoInput = newInput
            self.session.commitConfiguration()
            Task { @MainActor in
                self.isFrontCamera = targetPosition == .front
                self.errorMessage = nil
            }
        }
    }

    func capture(useRAW: Bool, completion: @escaping (Data?, String?) -> Void) {
        guard isConfigured, session.isRunning else {
            completion(nil, "相机尚未准备好，请稍后重试。")
            return
        }
        guard !isCapturing else {
            completion(nil, "正在处理上一张照片，请稍候。")
            return
        }

        isCapturing = true
        captureCompletion = completion
        let captureRAW = useRAW && !output.availableRawPhotoPixelFormatTypes.isEmpty
        let settings: AVCapturePhotoSettings
        if captureRAW, let rawType = output.availableRawPhotoPixelFormatTypes.first {
            settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
        } else if output.availablePhotoCodecTypes.contains(.hevc) {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
        } else {
            settings = AVCapturePhotoSettings()
        }
        settings.photoQualityPrioritization = .balanced
        output.capturePhoto(with: settings, delegate: self)
    }

    private func finishCapture(data: Data?, message: String?) {
        isCapturing = false
        let completion = captureCompletion
        captureCompletion = nil
        completion?(data, message)
    }
}

extension CameraService: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        let message = error?.localizedDescription ?? (data == nil ? "相机没有返回有效照片数据。" : nil)
        Task { @MainActor in
            self.finishCapture(data: data, message: message)
        }
    }
}


/// Renders camera frames through the selected film filter for the live
/// preview. Runs on its own serial queue; throttled to ~20 fps and
/// downscaled so the preview stays smooth.
final class PreviewProcessor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let presetLock = NSLock()
    private var storedPresetID: String = "fuji_nc"
    var presetID: String {
        get {
            presetLock.lock()
            defer { presetLock.unlock() }
            return storedPresetID
        }
        set {
            presetLock.lock()
            storedPresetID = newValue
            presetLock.unlock()
        }
    }
    var onFrame: ((UIImage) -> Void)?
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private var lastFrameTime: CFTimeInterval = 0

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - lastFrameTime > 0.05 else { return }
        lastFrameTime = now
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: buffer)
        // Portrait orientation for the back/front camera feed.
        image = image.oriented(.right)
        // Downscale for preview performance.
        let scale = 720 / max(image.extent.width, 1)
        if scale < 1 {
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let activePresetID = presetID
        if let cube = FilmEngine.cubeFilter(for: activePresetID) {
            cube.setValue(image, forKey: kCIInputImageKey)
            image = cube.outputImage?.cropped(to: image.extent) ?? image
        }
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        onFrame?(UIImage(cgImage: cg))
    }
}
