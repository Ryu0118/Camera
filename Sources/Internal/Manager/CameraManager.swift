//
//  CameraManager.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.

import AVKit
import SwiftUI

@MainActor
public class CameraManager: NSObject, ObservableObject {
    @Published var attributes: CameraManagerAttributes = .init()
    @Published var sceneLuminance: CGFloat = 0.5

    /// Indicates whether the camera is ready to capture
    public var isReady: Bool { attributes.isReady }

    // MARK: Input

    private(set) var captureSession: any CaptureSession
    private(set) var frontCameraInput: (any CaptureDeviceInput)?
    private(set) var backCameraInput: (any CaptureDeviceInput)?

    // MARK: Output

    private(set) var photoOutput: CameraManagerPhotoOutput = .init()
    private(set) var videoOutput: CameraManagerVideoOutput = .init()

    // MARK: UI Elements

    private(set) var cameraView: UIView!
    private(set) var cameraLayer: AVCaptureVideoPreviewLayer = .init()
    private(set) var cameraMetalView: CameraMetalView = .init()
    private(set) var cameraGridView: CameraGridView = .init()

    // MARK: Others

    private(set) var permissionsManager: CameraManagerPermissionsManager = .init()
    private(set) var motionManager: CameraManagerMotionManager = .init()
    private(set) var notificationCenterManager: CameraManagerNotificationCenter = .init()

    // MARK: Initializer

    init<CDI: CaptureDeviceInput>(captureSession: some CaptureSession, captureDeviceInputType: CDI.Type) {
        self.captureSession = captureSession
        self.frontCameraInput = CDI.get(mediaType: .video, position: .front)
        self.backCameraInput = CDI.get(mediaType: .video, position: .back)
    }
}

// MARK: Initialize

extension CameraManager {
    func initialize(in view: UIView) {
        let previousView = cameraView
        cameraView = view

        // If camera was already set up, move existing subviews to the new view
        if attributes.isReady, let previousView {
            // Move cameraMetalView to new parent
            cameraMetalView.removeFromSuperview()
            cameraMetalView.addToParent(view)

            // Move cameraGridView to new parent
            cameraGridView.removeFromSuperview()
            cameraGridView.addToParent(view)

            // Move cameraLayer to new parent
            cameraLayer.removeFromSuperlayer()
            view.layer.addSublayer(cameraLayer)

            // Ensure the view is visible (entrance animation already happened)
            view.alpha = 1
        }
    }
}

// MARK: Setup

extension CameraManager {
    func setup() async throws(MCameraError) {
        // If already ready, just ensure session is running
        if attributes.isReady {
            return
        }

        #if targetEnvironment(simulator)
            // On Simulator, skip camera setup and show mock preview
            try cameraMetalView.setup(parent: self)
            cameraGridView.setup(parent: self)
            attributes.isReady = true
        #else
            try await setupLiveCaptureSession()
        #endif
    }

    /// Resumes the camera session after it was cancelled (e.g., returning from fullScreenCover)
    func resume() async throws(MCameraError) {
        guard !attributes.isReady else { return }

        #if targetEnvironment(simulator)
            // On Simulator, skip camera setup and show mock preview
            try cameraMetalView.setup(parent: self)
            cameraGridView.setup(parent: self)
            attributes.isReady = true
        #else
            try await setupLiveCaptureSession()
        #endif
    }

    private func setupLiveCaptureSession() async throws(MCameraError) {
        try await permissionsManager.requestAccess(parent: self)

        setupCameraLayer()
        try setupDeviceInputs()
        try setupDeviceOutput()
        try setupFrameRecorder()
        notificationCenterManager.setup(parent: self)
        motionManager.setup(parent: self)
        try cameraMetalView.setup(parent: self)
        cameraGridView.setup(parent: self)

        startSession()
    }
}

extension CameraManager {
    private func setupCameraLayer() {
        captureSession.sessionPreset = initialSessionPreset()

        cameraLayer.session = captureSession as? AVCaptureSession
        cameraLayer.videoGravity = .resizeAspectFill
        cameraLayer.isHidden = true
        cameraView.layer.addSublayer(cameraLayer)
    }

    private func initialSessionPreset() -> AVCaptureSession.Preset {
        switch attributes.outputType {
        case .photo: .photo
        case .video: attributes.resolution
        }
    }

    private func setupDeviceInputs() throws(MCameraError) {
        try captureSession.add(input: getCameraInput())
        if let audioInput = getAudioInput() { try captureSession.add(input: audioInput) }
    }

    private func setupDeviceOutput() throws(MCameraError) {
        try photoOutput.setup(parent: self)
        try videoOutput.setup(parent: self)
    }

    private func setupFrameRecorder() throws(MCameraError) {
        let captureVideoOutput = AVCaptureVideoDataOutput()
        captureVideoOutput.setSampleBufferDelegate(cameraMetalView, queue: .main)

        try captureSession.add(output: captureVideoOutput)
    }

    private func startSession() { Task {
        guard let device = getCameraInput()?.device else { return }

        try await startCaptureSession()
        try setupDevice(device)
        resetAttributes(device: device)
        cameraMetalView.performCameraEntranceAnimation()
        // Re-apply any pending photo dimensions now that the session is running and the
        // photo output has a non-nil activeFormat. Earlier setPhotoMaxDimensions calls
        // (made before connection was established) only cached the value into attributes.
        if let pending = attributes.photoMaxDimensions {
            attributes.photoMaxDimensions = nil
            setPhotoMaxDimensions(pending)
        }
        attributes.isReady = true
    }}
}

extension CameraManager {
    private func getAudioInput() -> (any CaptureDeviceInput)? {
        guard attributes.isAudioSourceAvailable,
              let deviceInput = frontCameraInput ?? backCameraInput
        else { return nil }

        let captureDeviceInputType = type(of: deviceInput)
        let audioInput = captureDeviceInputType.get(mediaType: .audio, position: .unspecified)
        return audioInput
    }

    private nonisolated func startCaptureSession() async throws {
        await captureSession.startRunning()
    }

    /// 中断・実行時エラーで止まったセッションを動かし直す。準備前（`isReady == false`）や取り消し後は触らない。
    func restartSessionIfStopped() { Task {
        guard attributes.isReady, !captureSession.isRunning else { return }
        try? await startCaptureSession()
        // 待っている間にcancel()された場合は、動かしたセッションを止め直す
        if !attributes.isReady { _ = captureSession.stopRunningAndReturnNewInstance() }
    }}

    private func setupDevice(_ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setExposureMode(
            attributes.cameraExposure.mode,
            duration: attributes.cameraExposure.duration,
            iso: attributes.cameraExposure.iso
        )
        device.setExposureTargetBias(attributes.cameraExposure.targetBias)
        device.setFrameRate(attributes.frameRate)
        device.setZoomFactor(attributes.zoomFactor)
        device.setLightMode(attributes.lightMode)
        device.hdrMode = attributes.hdrMode
        device.unlockForConfiguration()
    }
}

// MARK: Cancel

extension CameraManager {
    func cancel() {
        attributes.isReady = false
        notificationCenterManager.reset()
        captureSession = captureSession.stopRunningAndReturnNewInstance()
        motionManager.reset()
        videoOutput.reset()
    }
}

// MARK: - LIVE ACTIONS

// MARK: Capture Output

extension CameraManager {
    func captureOutput() {
        guard !isChanging else { return }

        switch attributes.outputType {
        case .photo: photoOutput.capture(parent: self)
        case .video: videoOutput.toggleRecording(parent: self)
        }
    }
}

// MARK: Set Captured Media

extension CameraManager {
    func setCapturedMedia(_ capturedMedia: MCameraMedia?) { withAnimation(.mSpring) {
        attributes.capturedMedia = capturedMedia
    }}
}

// MARK: Set Camera Output

extension CameraManager {
    func setOutputType(_ outputType: CameraOutputType) {
        guard outputType != attributes.outputType,
              !isChanging,
              !videoOutput.output.isRecording
        else { return }
        attributes.outputType = outputType
        applySessionPresetForOutputType()
    }

    private func applySessionPresetForOutputType() {
        let targetPreset: AVCaptureSession.Preset = switch attributes.outputType {
        case .photo: .photo
        case .video: attributes.resolution
        }
        guard captureSession.sessionPreset != targetPreset else { return }
        captureSession.sessionPreset = targetPreset
    }
}

// MARK: Set Camera Position

extension CameraManager {
    func setCameraPosition(_ position: CameraPosition) async throws {
        guard position != attributes.cameraPosition, !isChanging else { return }

        await cameraMetalView.beginCameraFlipAnimation()
        try changeCameraInput(position)
        resetAttributesWhenChangingCamera(position)
        await cameraMetalView.finishCameraFlipAnimation()
    }
}

extension CameraManager {
    private func changeCameraInput(_ position: CameraPosition) throws {
        if let input = getCameraInput() { captureSession.remove(input: input) }
        try captureSession.add(input: getCameraInput(position))
    }

    private func resetAttributesWhenChangingCamera(_ position: CameraPosition) {
        resetAttributes(device: getCameraInput(position)?.device)
        attributes.cameraPosition = position
    }
}

// MARK: Set Camera Zoom

extension CameraManager {
    func setCameraZoomFactor(_ zoomFactor: CGFloat) throws {
        guard let device = getCameraInput()?.device, zoomFactor != attributes.zoomFactor, !isChanging else { return }

        try setDeviceZoomFactor(zoomFactor, device)
        attributes.zoomFactor = device.videoZoomFactor
    }
}

extension CameraManager {
    private func setDeviceZoomFactor(_ zoomFactor: CGFloat, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setZoomFactor(zoomFactor)
        device.unlockForConfiguration()
    }
}

// MARK: Set Camera Focus

extension CameraManager {
    func setCameraFocus(at touchPoint: CGPoint) throws {
        guard let device = getCameraInput()?.device, !isChanging else { return }

        let focusPoint = convertTouchPointToFocusPoint(touchPoint)
        try setDeviceCameraFocus(focusPoint, device)
        cameraMetalView.performCameraFocusAnimation(touchPoint: touchPoint)
    }
}

extension CameraManager {
    private func convertTouchPointToFocusPoint(_ touchPoint: CGPoint) -> CGPoint { .init(
        x: touchPoint.y / cameraView.frame.height,
        y: 1 - touchPoint.x / cameraView.frame.width
    ) }
    private func setDeviceCameraFocus(_ focusPoint: CGPoint, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setFocusPointOfInterest(focusPoint)
        device.setExposurePointOfInterest(focusPoint)
        device.unlockForConfiguration()
    }
}

// MARK: Set Flash Mode

extension CameraManager {
    func setFlashMode(_ flashMode: CameraFlashMode) {
        guard let device = getCameraInput()?.device, device.hasFlash, flashMode != attributes.flashMode,
              !isChanging else { return }
        attributes.flashMode = flashMode
    }
}

// MARK: Set Light Mode

extension CameraManager {
    func setLightMode(_ lightMode: CameraLightMode) throws {
        guard let device = getCameraInput()?.device, device.hasTorch, lightMode != attributes.lightMode,
              !isChanging else { return }

        try setDeviceLightMode(lightMode, device)
        attributes.lightMode = device.lightMode
    }
}

extension CameraManager {
    private func setDeviceLightMode(_ lightMode: CameraLightMode, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setLightMode(lightMode)
        device.unlockForConfiguration()
    }
}

// MARK: Set Mirror Output

extension CameraManager {
    func setMirrorOutput(_ mirrorOutput: Bool) {
        guard mirrorOutput != attributes.mirrorOutput, !isChanging else { return }
        attributes.mirrorOutput = mirrorOutput
    }
}

// MARK: Set Grid Visibility

extension CameraManager {
    func setGridVisibility(_ isGridVisible: Bool) {
        guard isGridVisible != attributes.isGridVisible, !isChanging else { return }
        cameraGridView.setVisibility(isGridVisible)
    }
}

// MARK: Set Camera Filters

extension CameraManager {
    func setCameraFilters(_ cameraFilters: [CIFilter]) {
        guard cameraFilters != attributes.cameraFilters, !isChanging else { return }
        attributes.cameraFilters = cameraFilters
    }
}

// MARK: Set Exposure Mode

extension CameraManager {
    func setExposureMode(_ exposureMode: AVCaptureDevice.ExposureMode) throws {
        guard let device = getCameraInput()?.device, exposureMode != attributes.cameraExposure.mode,
              !isChanging else { return }

        try setDeviceExposureMode(exposureMode, device)
        attributes.cameraExposure.mode = device.exposureMode
    }
}

extension CameraManager {
    private func setDeviceExposureMode(
        _ exposureMode: AVCaptureDevice.ExposureMode,
        _ device: any CaptureDevice
    ) throws {
        try device.lockForConfiguration()
        device.setExposureMode(
            exposureMode,
            duration: attributes.cameraExposure.duration,
            iso: attributes.cameraExposure.iso
        )
        device.unlockForConfiguration()
    }
}

// MARK: Set Exposure Duration

extension CameraManager {
    func setExposureDuration(_ exposureDuration: CMTime) throws {
        guard let device = getCameraInput()?.device, exposureDuration != attributes.cameraExposure.duration,
              !isChanging else { return }

        try setDeviceExposureDuration(exposureDuration, device)
        attributes.cameraExposure.duration = device.exposureDuration
    }
}

extension CameraManager {
    private func setDeviceExposureDuration(_ exposureDuration: CMTime, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setExposureMode(.custom, duration: exposureDuration, iso: attributes.cameraExposure.iso)
        device.unlockForConfiguration()
    }
}

// MARK: Set ISO

extension CameraManager {
    func setISO(_ iso: Float) throws {
        guard let device = getCameraInput()?.device, iso != attributes.cameraExposure.iso, !isChanging else { return }

        try setDeviceISO(iso, device)
        attributes.cameraExposure.iso = device.iso
    }
}

extension CameraManager {
    private func setDeviceISO(_ iso: Float, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setExposureMode(.custom, duration: attributes.cameraExposure.duration, iso: iso)
        device.unlockForConfiguration()
    }
}

// MARK: Set Exposure Target Bias

extension CameraManager {
    func setExposureTargetBias(_ exposureTargetBias: Float) throws {
        guard let device = getCameraInput()?.device, exposureTargetBias != attributes.cameraExposure.targetBias,
              !isChanging else { return }

        try setDeviceExposureTargetBias(exposureTargetBias, device)
        attributes.cameraExposure.targetBias = device.exposureTargetBias
    }
}

extension CameraManager {
    private func setDeviceExposureTargetBias(_ exposureTargetBias: Float, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setExposureTargetBias(exposureTargetBias)
        device.unlockForConfiguration()
    }
}

// MARK: Set HDR Mode

extension CameraManager {
    func setHDRMode(_ hdrMode: CameraHDRMode) throws {
        guard let device = getCameraInput()?.device, hdrMode != attributes.hdrMode, !isChanging else { return }

        try setDeviceHDRMode(hdrMode, device)
        attributes.hdrMode = hdrMode
    }
}

extension CameraManager {
    private func setDeviceHDRMode(_ hdrMode: CameraHDRMode, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.hdrMode = hdrMode
        device.unlockForConfiguration()
    }
}

// MARK: Set Resolution

extension CameraManager {
    func setResolution(_ resolution: AVCaptureSession.Preset) {
        guard resolution != attributes.resolution,
              !isChanging,
              !videoOutput.output.isRecording
        else { return }

        attributes.resolution = resolution
        if attributes.outputType == .video {
            captureSession.sessionPreset = resolution
        }
    }
}

// MARK: Set Frame Rate

extension CameraManager {
    func setFrameRate(_ frameRate: Int32) throws {
        guard let device = getCameraInput()?.device, frameRate != attributes.frameRate, !isChanging else { return }

        try setDeviceFrameRate(frameRate, device)
        attributes.frameRate = device.activeVideoMaxFrameDuration.timescale
    }
}

extension CameraManager {
    private func setDeviceFrameRate(_ frameRate: Int32, _ device: any CaptureDevice) throws {
        try device.lockForConfiguration()
        device.setFrameRate(frameRate)
        device.unlockForConfiguration()
    }
}

// MARK: - HELPERS

// MARK: Attributes

extension CameraManager {
    var hasFlash: Bool { getCameraInput()?.device.hasFlash ?? false }
    var hasLight: Bool { getCameraInput()?.device.hasTorch ?? false }
    var minZoomFactor: CGFloat { getCameraInput()?.device.minAvailableVideoZoomFactor ?? 1 }
    var maxZoomFactor: CGFloat { getCameraInput()?.device.maxAvailableVideoZoomFactor ?? 1 }
    var displayZoomFactorMultiplier: CGFloat { getCameraInput()?.device.displayVideoZoomFactorMultiplier ?? 1 }
}

extension CameraManager {
    private var isChanging: Bool { cameraMetalView.isAnimating }
}

// MARK: Methods

extension CameraManager {
    func resetAttributes(device: (any CaptureDevice)?) {
        guard let device else { return }

        var newAttributes = attributes
        newAttributes.cameraExposure.mode = device.exposureMode
        newAttributes.cameraExposure.duration = device.exposureDuration
        newAttributes.cameraExposure.iso = device.iso
        newAttributes.cameraExposure.targetBias = device.exposureTargetBias
        newAttributes.frameRate = device.activeVideoMaxFrameDuration.timescale
        newAttributes.zoomFactor = device.videoZoomFactor
        newAttributes.lightMode = device.lightMode
        newAttributes.hdrMode = device.hdrMode

        attributes = newAttributes
    }

    func getCameraInput(_ position: CameraPosition? = nil) -> (any CaptureDeviceInput)? { switch position ?? attributes
        .cameraPosition {
        case .front: frontCameraInput
        case .back: backCameraInput
        }
    }
}
