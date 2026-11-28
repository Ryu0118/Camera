//
//  FileManager++.swift of MijickCamera
//
//  Created by Tomasz Kurylik. Sending ❤️ from Kraków!
//    - Mail: tomasz.kurylik@mijick.com
//    - GitHub: https://github.com/FulcrumOne
//    - Medium: https://medium.com/@mijick
//
//  Copyright ©2024 Mijick. All rights reserved.

import SwiftUI

// MARK: Prepare Place for Video Output

extension FileManager {
    static func prepareURLForVideoOutput() -> URL? {
        guard let fileUrl = getFileUrl() else { return nil }

        clearPlaceIfTaken(fileUrl)
        return fileUrl
    }
}

extension FileManager {
    fileprivate static func getFileUrl() -> URL? {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(videoFileName)
    }

    fileprivate static func clearPlaceIfTaken(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}

extension FileManager {
    /// 録画ごとに別のファイル名にする。固定名だと、前のクリップの移動が済む前に次の録画を始めた時、前のクリップを消してしまう。
    fileprivate static var videoFileName: String { "mijick-camera-video-output-\(UUID().uuidString).mp4" }
}
