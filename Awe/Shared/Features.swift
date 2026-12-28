// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 临时开关。相关功能修好后把这里打开即可。
/// 播放相关开关，设置里可关。默认都开
enum PlaybackSettings {
    static let immersiveKey = "playback.immersive"
    /// 沉浸模式：双指放大后隐藏全部界面与状态栏，双指点按或捏回退出
    static var immersive: Bool { UserDefaults.standard.object(forKey: immersiveKey) as? Bool ?? true }
}

enum Features {
    /// 私信发送、分享视频给好友——还在完善，暂时只弹提示不真发
    static let sendingEnabled = false
    static let sendingNote = "完善中，暂时不能发送"
}
