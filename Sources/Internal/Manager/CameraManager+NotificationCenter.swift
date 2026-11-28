//
//  CameraManager+NotificationCenter.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.

import AVFoundation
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

    /// メディアサービスのリセットで止まったセッションは自動では戻らないので、動かし直す。
    /// 他の実行時エラーは再試行しても直らず、再起動とエラーを繰り返すので触らない。
    @objc
    private func handleSessionRuntimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
        guard error?.code == .mediaServicesWereReset else { return }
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
