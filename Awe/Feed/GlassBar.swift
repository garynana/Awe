// SPDX-License-Identifier: GPL-3.0-only
import AweCore
import SwiftUI

/// 画面上唯一的一条玻璃，底部也只有这一条：工具/返回都在条的最右边。
/// 从左往右填的亮色就是播放进度，横着拖是快进，点一下或往上拉是打开作品面板。
/// 清屏时还是这一条，原地缩短，只留退出、时间、暂停和倍速；画面放大停住以后只有还原
struct GlassBar: View {
    struct Clean {
        let isZoomed: Bool
        let exit: () -> Void
        let restore: () -> Void
        /// 宽度写死，拖进度、按倍速时换了字也不跳
        func width(_ post: Post) -> CGFloat { isZoomed ? 96 : post.live != nil ? 44 : post.isGallery ? 132 : 220 }
    }
    let post: Post
    let model: FeedModel
    /// 面板停在旁边时，作者和文案都在面板里，这里只留时间
    var isCompact = false
    /// 主界面才在条上放消息键（别处点进来没有）
    var isMain = false
    var clean: Clean?
    /// 外面已经有玻璃了（宽屏上和面板共用一块），自己就不再垫
    var hasGlass = true
    /// 按住倍速时已经滑到锁定的位置
    var locksSpeed = false
    /// 工具键的手指登记。没有侧栏时工具/返回在条的最右边；有侧栏时不传，按钮在系统工具栏里
    var press: ToolPress?
    /// 工具条正开着，工具键变 ✕
    var isToolsUp = false
    /// 现在能不能按工具（面板盖着、写弹幕、拖进度时不能）
    var toolEnabled = true
    @Binding var scrub: Double?
    /// 点赞键上冒爱心，给的是「watch」里的位置
    var burst: (CGPoint) -> Void = { _ in }
    let open: () -> Void
    @AppStorage(PlaybackSettings.glassBarHeightKey) private var glassBarHeight = PlaybackSettings.glassBarDefaultHeight
    @Environment(AweClient.self) private var client
    @Environment(Router.self) private var router
    @State private var from: Double = 0
    @State private var heart = CGRect.zero
    @State private var axis: Axis?
    @State private var width: CGFloat = 1
    /// 工具键上次登记的位置，暂时藏起来又回来时照它恢复登记
    @State private var toolFrame = CGRect.zero

    private var canScrub: Bool { post.live == nil && !post.isGallery }
    /// 正在横着拖，一张张翻图
    @State private var flips = false
    private var canFlip: Bool { post.live == nil && post.isGallery && model.pool.clock.pageCount > 1 }

    var body: some View {
        let r = Reactions.of(post)
        ZStack {
            if let boost = model.pool.boost {
                SpeedLabel(speed: boost, locks: locksSpeed).frame(maxWidth: .infinity).transition(.scale(scale: 0.5).combined(with: .opacity))
            } else if let scrub {
                ScrubTime(clock: model.pool.clock, time: scrub).transition(.blurReplace)
            } else if let clean {
                cleanKeys(clean).transition(.blurReplace)
            } else if flips || (isCompact && canFlip) {
                HStack(spacing: 0) {
                    PageCount(clock: model.pool.clock, isLarge: true).frame(maxWidth: .infinity)
                    if isCompact { toolKeys }
                }
                .transition(.blurReplace)
            } else if isCompact, !post.isGallery {
                HStack(spacing: 0) {
                    ScrubTime(clock: model.pool.clock, time: nil)
                    toolKeys
                }
                .transition(.blurReplace)
            } else {
                HStack(spacing: 6) {
                    Button { router.open(.author(post.author)) } label: { Avatar(url: post.author.avatar, size: min(28, CGFloat(glassBarHeight) - 12)) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(post.author.name)的主页")
                    Text(post.author.name).font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if canScrub { PlayedTime(clock: model.pool.clock).padding(.trailing, -6) }
                    if canFlip { PageCount(clock: model.pool.clock).padding(.trailing, -6) }
                    // 锁定的倍速要能点回正常，和能不能拖进度无关（短视频 canScrub=false 时也得有，否则锁了就回不去）
                    if model.pool.rate != 1 {
                        Button { model.pool.rate = 1 } label: {
                            Text(model.pool.rate.speed).font(.footnote.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 9).frame(height: 26).background(.white.opacity(0.18), in: .capsule)
                                .frame(height: max(CGFloat(glassBarHeight) - 4, 32)).contentShape(.rect)
                        }
                        .buttonStyle(.plain).padding(.trailing, -8)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("倍速 \(model.pool.rate.speed)").accessibilityHint("恢复正常速度")
                    }
                    if post.live == nil {
                        Button { if r.pokeLike(post, client: client, router: router) { burst(CGPoint(x: heart.midX, y: heart.minY - 14)) } } label: {
                            Image(systemName: r.isLiked ? "heart.fill" : "heart")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(r.isLiked ? Color.brand : .white)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.bounce, options: .speed(1.6), value: r.pokes)
                                .frame(width: 36, height: max(CGFloat(glassBarHeight) - 4, 32))
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { heart = $0 }
                        .accessibilityLabel("赞")
                        .accessibilityValue(r.likes.short)
                        .accessibilityAddTraits(r.isLiked ? .isSelected : [])
                    }
                    if isMain {
                        barKey("bubble", "消息", badge: router.allUnread) { router.open(.messages) }
                    }
                    barKey("gearshape", "设置") { router.open(.settings) }
                    toolKeys
                }
                .id(post.id)
                .transition(.blurReplace)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, clean == nil ? 7 : 0).padding(.trailing, clean == nil ? 2 : 0)
        .frame(height: CGFloat(glassBarHeight))
        .background { if canScrub, clean?.isZoomed != true { BarFill(clock: model.pool.clock, scrub: scrub) } }
        .clipShape(.capsule)
        .contentShape(.capsule)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max($0, 1) }
        .onTapGesture { if clean == nil { open() } }
        .highPriorityGesture(drag, isEnabled: clean?.isZoomed != true)
        .glassEffect(hasGlass ? .regular : .identity, in: .capsule)
        .animation(.smooth(duration: 0.28), value: post.id)
        .animation(.smooth(duration: 0.2), value: scrub == nil)
        .animation(.smooth(duration: 0.2), value: flips)
        .animation(.bouncy(duration: 0.34, extraBounce: 0.12), value: model.pool.boost == nil)
        .animation(.smooth(duration: 0.2), value: model.pool.rate)
        .sensoryFeedback(.selection, trigger: scrub == nil)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "打开详情", open)
        .onChange(of: toolShown) {
            if toolShown, !toolFrame.isEmpty { press?.corner = toolFrame; press?.center = CGPoint(x: toolFrame.midX, y: toolFrame.midY) }
            else if !toolShown { press?.corner = nil }
        }
        .onDisappear { press?.corner = nil }
    }

    /// 工具键现在露不露面：清屏、按住倍速、拖进度时条里换了内容，工具键不在
    private var toolShown: Bool { press != nil && toolEnabled && clean == nil && model.pool.boost == nil && scrub == nil && !flips }

    /// 条最右边的工具键（非主界面再加一颗返回）。手指由 BarPress 接：点一下展开，按住往上滑松手选中，
    /// 所以这里只登记位置，不自己处理点按；旁白走 accessibilityAction
    @ViewBuilder private var toolKeys: some View {
        if let press {
            Image(systemName: isToolsUp ? "xmark" : "slider.horizontal.3")
                .font(.system(size: 18, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .overlay(alignment: .topTrailing) { if !isToolsUp, Updater.shared.hasNews { NewsDot().offset(x: 3, y: -4) } }
                .frame(width: 32, height: max(CGFloat(glassBarHeight) - 4, 32)).contentShape(.rect)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { frame in
                    guard !frame.isEmpty else { return }
                    toolFrame = frame
                    guard toolShown else { return }
                    press.corner = frame
                    press.center = CGPoint(x: frame.midX, y: frame.midY)
                }
                .accessibilityElement().accessibilityAddTraits(.isButton)
                .accessibilityLabel(isToolsUp ? "收起工具" : "工具").accessibilityAction { press.tap() }
            if !isMain {
                barKey("chevron.backward", "返回") { router.back() }
            }
        }
    }

    /// 条右边的图标键：消息、设置。角标只叠在图标上，不撑宽
    private func barKey(_ symbol: String, _ title: String, badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)").font(.system(size: 9, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 3).frame(minWidth: 14, minHeight: 14).background(Color.brand, in: .capsule).fixedSize().offset(x: 10, y: -8)
                    }
                }
                .frame(width: 32, height: max(CGFloat(glassBarHeight) - 4, 32)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(badge > 0 ? "\(badge) 条未读" : "")
    }

    @ViewBuilder private func cleanKeys(_ clean: Clean) -> some View {
        let pool = model.pool
        if clean.isZoomed {
            Button(action: clean.restore) { Text("还原").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect) }.buttonStyle(.plain)
        } else {
            HStack(spacing: 0) {
                Button("退出清屏", systemImage: "xmark", action: clean.exit).buttonStyle(CleanKey(height: CGFloat(glassBarHeight)))
                if canFlip { PageCount(clock: pool.clock).frame(maxWidth: .infinity).padding(.trailing, 14) }
                if canScrub {
                    PlayedTime(clock: pool.clock).frame(maxWidth: .infinity)
                    Button(pool.clock.isPaused ? "播放" : "暂停", systemImage: pool.clock.isPaused ? "play.fill" : "pause.fill") { pool.togglePause() }.buttonStyle(CleanKey(height: CGFloat(glassBarHeight)))
                    Menu {
                        Picker("倍速", selection: Binding(get: { pool.rate }, set: { pool.rate = $0 })) {
                            ForEach(Set([0.5, 0.75, 1, 1.25, 1.5, 2, 3, pool.rate] as [Float]).sorted(), id: \.self) { Text($0 == 1 ? "正常" : $0.speed).tag($0) }
                        }
                    } label: {
                        Text(pool.rate.speed).font(.footnote.weight(.semibold)).monospacedDigit().frame(width: 46, height: CGFloat(glassBarHeight)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).padding(.trailing, 4).accessibilityLabel("倍速")
                }
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { g in
                if axis == nil {
                    axis = abs(g.translation.width) > abs(g.translation.height) ? .horizontal : .vertical
                    from = canFlip ? Double(model.pool.clock.page) : model.pool.clock.time
                }
                if axis == .horizontal, canFlip {
                    flips = true
                    // 张数少时拖四分之一条就是一张，不用横跨整条
                    let one = min(width / Double(model.pool.clock.pageCount), width / 4)
                    model.pool.show(page: Int((from + g.translation.width / one).rounded()))
                    return
                }
                guard axis == .horizontal, canScrub else { return }
                let total = max(model.pool.clock.duration, 0.1)
                let t = min(max(from + g.translation.width / width * total, 0), total)
                scrub = t
                model.pool.scrub(to: t, final: false)
            }
            .onEnded { g in
                if axis == .vertical, clean == nil, g.translation.height < -20 { open() }
                if let t = scrub { model.pool.scrub(to: t, final: true) }
                scrub = nil
                flips = false
                axis = nil
            }
    }
}

/// 清屏那条里的一颗
private struct CleanKey: ButtonStyle {
    var height: CGFloat = 44
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace))
            .opacity(configuration.isPressed ? 0.5 : 1).frame(width: 44, height: height).contentShape(.rect)
    }
}

/// 作者名字下面那行小字：3小时前 · 杭州。直播显示人数
struct PostMeta: View {
    let post: Post
    var declares = false
    @State private var place: String?
    var body: some View {
        Text(parts.joined(separator: " · "))
            .contentTransition(.opacity)
            .task(id: post.id) {
                guard post.live == nil, Places.known(post) == nil else { return }
                let found = await Places.find(post)
                if !Task.isCancelled { withAnimation(.smooth(duration: 0.25)) { place = found } }
            }
    }

    private var parts: [String] {
        if let live = post.live { return [live.viewers.isEmpty ? "直播中" : "\(live.viewers)人在看"] }
        return [post.published?.relative, Places.known(post) ?? place, declares ? post.declaration : nil].compactMap { $0 }
    }
}

/// 进度单独一个视图：每次走字只重画这一块
private struct BarFill: View {
    let clock: PlaybackClock
    let scrub: Double?
    var body: some View {
        let total = max(clock.duration, 0.1), t = min(scrub ?? clock.time, total)
        Rectangle()
            .fill(.white.opacity(scrub == nil ? 0.16 : 0.3))
            .scaleEffect(x: t / total, anchor: .leading)
            .animation(scrub == nil && t > 0.3 ? .linear(duration: 0.25) : nil, value: t)
            .accessibilityHidden(true)
    }
}

/// 已播 / 总时长。只有它自己跟着走字刷新
private struct PlayedTime: View {
    let clock: PlaybackClock
    var body: some View {
        let total = clock.duration
        if total > 0 {
            HStack(spacing: 0) {
                Text(min(clock.time, total).clock).fontWeight(.semibold)
                Text("/" + total.clock).foregroundStyle(.white.opacity(0.6))
            }
            .font(.footnote).monospacedDigit().lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已播 \(min(clock.time, total).clock)，共 \(total.clock)")
        }
    }
}

private struct ScrubTime: View {
    let clock: PlaybackClock
    /// 空着就跟着播放走
    let time: Double?
    var body: some View {
        HStack(spacing: 0) {
            Text((time ?? clock.time).clock).fontWeight(.semibold)
            Text("/" + clock.duration.clock).foregroundStyle(.white.opacity(0.6))
        }
        .font(time == nil ? .subheadline : .title3)
        .monospacedDigit()
        .frame(maxWidth: .infinity)
    }
}

/// 直接写在画面上的白字，靠两层阴影在亮画面上也看得清
struct OverlayText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        RichText(text, size: 20)
            .font(.callout)
            .lineSpacing(3)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 1.5)
            .shadow(color: .black.opacity(0.4), radius: 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 胶囊上方的文案。四行以内全部显示，更长的点一下展开。图上常有字，图集只留两行。
/// 自己不接触摸，不然手指从文案上往上划翻不了页；点击由画面按 hit 的位置转过来
struct CaptionText: View {
    let post: Post
    let isOpen: Bool
    /// 能点的范围，从画面左上角算起。没有被截断就是空的，点上去和点画面一样
    @Binding var hit: CGRect
    @State private var shown: CGRect = .zero
    @State private var whole: CGFloat = 0

    var body: some View {
        OverlayText(post.words)
            .lineLimit(isOpen ? 14 : post.isGallery ? 2 : 4)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("watch")) } action: { shown = $0; update() }
            .background(alignment: .top) {
                OverlayText(post.words).fixedSize(horizontal: false, vertical: true).hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0; update() }
            }
            .allowsHitTesting(false)
            .onChange(of: isOpen) { update() }
            .onDisappear { hit = .zero }
    }

    private func update() { hit = isOpen || whole > shown.height + 2 ? shown : .zero }
}
