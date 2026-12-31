// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 临时开关。相关功能修好后把这里打开即可。
/// 播放相关开关，设置里可关。默认都开
enum PlaybackSettings {
    static let immersiveKey = "playback.immersive"
    /// 沉浸模式：双指放大后隐藏全部界面与状态栏，双指点按或捏回退出
    static var immersive: Bool { UserDefaults.standard.object(forKey: immersiveKey) as? Bool ?? true }

    /// 玻璃条尺寸：设置里可调，默认等于 fork 现在的细玻璃条，升级后外观不变
    static let glassBarWidthKey = "playback.glassBarWidth"
    static let glassBarHeightKey = "playback.glassBarHeight"
    static let glassBarDefaultWidth: Double = 340
    static let glassBarDefaultHeight: Double = 44
    static let glassBarWidthRange: ClosedRange<Double> = 260...396
    static let glassBarHeightRange: ClosedRange<Double> = 36...60
    static var glassBarWidth: Double {
        let v = UserDefaults.standard.object(forKey: glassBarWidthKey) as? Double ?? glassBarDefaultWidth
        return min(max(v, glassBarWidthRange.lowerBound), glassBarWidthRange.upperBound)
    }
    static var glassBarHeight: Double {
        let v = UserDefaults.standard.object(forKey: glassBarHeightKey) as? Double ?? glassBarDefaultHeight
        return min(max(v, glassBarHeightRange.lowerBound), glassBarHeightRange.upperBound)
    }
}

enum Features {
    /// 私信发送、分享视频给好友——还在完善，暂时只弹提示不真发
    static let sendingEnabled = false
    static let sendingNote = "完善中，暂时不能发送"
}
