// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import Foundation

/// 从视频流里的直播卡片进入直播间时，把预览正在使用的播放器交给直播间。
/// 这样点进去画面不重拉、不黑屏，直播间里的弹幕和操作再异步加载。
@MainActor
final class LivePreviewHandoff {
    static let shared = LivePreviewHandoff()

    private var player: LivePlayer?
    private weak var pool: PlayerPool?
    private var roomID: String?

    private init() {}

    func prepare(room: LiveRoom, pool: PlayerPool) {
        finish()
        guard let player = pool.handOffLivePreview(for: room) else { return }
        self.player = player
        self.pool = pool
        roomID = room.id
    }

    func player(for roomID: String) -> LivePlayer? {
        self.roomID == roomID ? player : nil
    }

    func finish() {
        pool?.finishLivePreviewHandoff()
        pool = nil
        player = nil
        roomID = nil
    }
}
