import AVFoundation
import Foundation
import UIKit

@MainActor
final class CameraService: NSObject, ObservableObject {
    @Published private(set) var permissionGranted = false
    @Published private(set) var isConfigured = false
    @Published private(set) var isConfiguring = false
    @Published private(set) var isCapturing = false
    @Published private(set) var isFrontCamera = false
    @Published var errorMessage: String?

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "LumiStudio.CameraSession", qos: .userInitiated)
    private var videoInput: AVCaptureDeviceInput?
    private var captureCompletion: ((Data?, String?) -> Void)?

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
                  self.session.canAddOutput(self.output) else {
                self.session.commitConfiguration()
                Task { @MainActor in
                    self.isConfiguring = false
                    self.errorMessage = "无法初始化后置相机。请检查设备相机状态后重试。"
                }
                return
            }

            self.session.addInput(input)
            self.session.addOutput(self.output)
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
