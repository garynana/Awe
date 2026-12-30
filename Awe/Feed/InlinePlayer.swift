// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation
import AweCore

private final class MiniSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}
private struct MiniVideo: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context: Context) -> MiniSurface { MiniSurface() }
    func updateUIView(_ view: MiniSurface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}

struct InlinePlayer: View {
    let feed: FeedModel
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scene
    @State private var left = false
    @State private var fraction: CGFloat = 0.85
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let width = min(190, geo.size.width * 0.44)
            let height = min(width * 1.55, geo.size.height * 0.6)
            let room = max(1, geo.size.height - height - 20)
            let x = left ? width / 2 + 10 : geo.size.width - width / 2 - 10
            let y = height / 2 + 10 + fraction * room
            MiniVideo(player: feed.pool.floatingPlayer)
                .frame(width: width, height: height).background(.black)
                .contentShape(.rect).onTapGesture { router.restoreMini() }
                .overlay(alignment: .topTrailing) {
                    Button { router.closeMini() } label: {
                        Image(systemName: "xmark").frame(width: 32, height: 32)
                    }.buttonStyle(.glass).padding(6).accessibilityLabel("关闭小窗")
                }
                .overlay(alignment: .bottom) {
                    Button { feed.pool.togglePause() } label: {
                        Image(systemName: feed.pool.clock.isPaused ? "play.fill" : "pause.fill").frame(width: 32, height: 32)
                    }.buttonStyle(.glass).padding(6).accessibilityLabel(feed.pool.clock.isPaused ? "播放" : "暂停")
                }
                .clipShape(.rect(cornerRadius: 20)).shadow(radius: 8)
                .position(x: x + drag.width, y: y + drag.height)
                .gesture(DragGesture(minimumDistance: 8).updating($drag) { v, s, _ in s = v.translation }.onEnded { v in
                    left = x + v.translation.width < geo.size.width / 2
                    fraction = min(1, max(0, fraction + v.translation.height / room))
                })
        }
        .onChange(of: scene) { _, phase in
            guard router.mini === feed else { return }
            feed.pool.floatInApp(phase == .active)
        }
    }
}
