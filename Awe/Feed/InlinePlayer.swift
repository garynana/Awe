// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation
import Combine
import AweCore

private final class MiniSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}
private struct MiniVideo: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context: Context) -> MiniSurface {
        let view = MiniSurface()
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: MiniSurface, context: Context) {
        (view.layer as? AVPlayerLayer)?.player = player
    }
}

struct InlinePlayer: View {
    let feed: FeedModel
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scene
    @State private var presentation = CGSize.zero
    @State private var left = false
    @State private var expanded = false

    private func dimensions(in area: CGSize) -> CGSize {
        let source = CGFloat(feed.current?.aspect ?? 1)
        let ratio = presentation.width > 0 && presentation.height > 0
            ? presentation.width / presentation.height : source
        let aspect = ratio.isFinite && ratio > 0 ? ratio : 1
        let normal = min(190, area.width * 0.44, area.height * 0.6 * aspect)
        let width = min(normal * (expanded ? 1.3 : 1), max(0, area.width - 20), max(0, area.height - 20) * aspect)
        return CGSize(width: width, height: width / aspect)
    }

    private func sizes(_ player: AVPlayer?) -> AnyPublisher<CGSize, Never> {
        guard let player else { return Just(CGSize.zero).eraseToAnyPublisher() }
        return player.publisher(for: \.currentItem)
            .map { item -> AnyPublisher<CGSize, Never> in
                guard let item else { return Just(CGSize.zero).eraseToAnyPublisher() }
                return item.publisher(for: \.presentationSize).eraseToAnyPublisher()
            }
            .switchToLatest().removeDuplicates()
            .receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }
    @State private var fraction: CGFloat = 0.85
    @GestureState private var drag = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let size = dimensions(in: geo.size)
            let width = size.width, height = size.height
            // The overlay inherits the navigation stack's safe area, including the keyboard.
            let room = max(0, geo.size.height - height - 20)
            let inset = width / 2 + 10
            let x = left ? inset : geo.size.width - inset
            let top = height / 2 + 10
            let y = top + fraction * room
            let centerX = min(geo.size.width - inset, max(inset, x + drag.width))
            let centerY = min(top + room, max(top, y + drag.height))
            MiniVideo(player: feed.pool.floatingPlayer)
                .frame(width: width, height: height).background(.black)
                .contentShape(.rect).onTapGesture { router.restoreMini() }
                .overlay(alignment: .topLeading) {
                    Button {
                        withAnimation(.smooth(duration: 0.22)) { expanded.toggle() }
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.55)
                    } label: {
                        Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 30, height: 30).glassEffect(.regular, in: .circle)
                            .frame(width: 44, height: 44).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel(expanded ? "恢复小窗尺寸" : "放大小窗")
                }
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
                .position(x: centerX, y: centerY)
                .gesture(DragGesture(minimumDistance: 8).updating($drag) { v, s, _ in s = v.translation }.onEnded { v in
                    left = x + v.translation.width < geo.size.width / 2
                    fraction = min(1, max(0, fraction + v.translation.height / max(room, 1)))
                })
        }
        .onReceive(sizes(feed.pool.floatingPlayer)) { value in
            if value != presentation { presentation = value }
        }
        .onChange(of: scene) { _, phase in
            guard router.mini === feed else { return }
            feed.pool.floatInApp(phase == .active)
        }
    }
}
