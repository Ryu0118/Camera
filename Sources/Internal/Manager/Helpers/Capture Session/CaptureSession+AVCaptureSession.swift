//
//  CaptureSession+AVCaptureSession.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.

import AVKit
import os

extension AVCaptureSession: @unchecked @retroactive Sendable {}
extension AVCaptureSession: CaptureSession {
    var deviceInputs: [any CaptureDeviceInput] { inputs as? [any CaptureDeviceInput] ?? [] }
}

// MARK: - METHODS

extension AVCaptureSession {
    func stopRunningAndReturnNewInstance() -> any CaptureSession {
        self.stopRunning()
        return AVCaptureSession()
    }
}

extension AVCaptureSession {
    func add(input: (any CaptureDeviceInput)?) throws(MCameraError) {
        guard let input = input as? AVCaptureDeviceInput else { throw .cannotSetupInput }
        guard canAddInput(input) else {
            // 音声入力が黙って外れると、録画が無音になる。原因調査のため記録だけ残す
            os_log("MijickCamera: cannot add input %{public}@", log: .default, type: .error, String(describing: input.device.localizedName))
            return
        }
        addInput(input)
    }

    func remove(input: (any CaptureDeviceInput)?) {
        guard let input = input as? AVCaptureDeviceInput else { return }
        removeInput(input)
    }
}

extension AVCaptureSession {
    func add(output: AVCaptureOutput?) throws(MCameraError) {
        guard let output else { throw .cannotSetupOutput }
        if canAddOutput(output) { addOutput(output) }
    }
}
