//
//  CameraManager+NotificationCenter.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.

import Foundation

@MainActor
class CameraManagerNotificationCenter {
    private(set) var parent: CameraManager!
}

// MARK: Setup

extension CameraManagerNotificationCenter {
    func setup(parent: CameraManager) {
        self.parent = parent
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSessionWasInterrupted),
            name: .AVCaptureSessionWasInterrupted,
            object: parent.captureSession
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSessionInterruptionEnded),
            name: .AVCaptureSessionInterruptionEnded,
            object: parent.captureSession
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSessionRuntimeError),
            name: .AVCaptureSessionRuntimeError,
            object: parent.captureSession
        )
    }
}

extension CameraManagerNotificationCenter {
    @objc
    private func handleSessionWasInterrupted() {
        parent.attributes.lightMode = .off
        parent.videoOutput.reset()
    }

    /// 中断（通話・Siri・広告SDK等）が終わったら、止まったままの入力（マイク含む）を動かし直す。
    @objc
    private func handleSessionInterruptionEnded() {
        parent.restartSessionIfStopped()
    }

    /// 実行時エラーで止まったセッションは自動では戻らないので、動かし直す。
    @objc
    private func handleSessionRuntimeError() {
        parent.restartSessionIfStopped()
    }
}

// MARK: Reset

extension CameraManagerNotificationCenter {
    func reset() {
        // cancel()がcaptureSessionを差し替えた後でも確実に外せるよう、objectを指定せず全て外す
        NotificationCenter.default.removeObserver(self)
    }
}
