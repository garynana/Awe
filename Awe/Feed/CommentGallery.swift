// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AweCore

enum CommentSize: String, CaseIterable {
    case small = "小", medium = "中", large = "大"
    var scale: CGFloat {
        switch self { case .small: 0.62; case .medium: 0.81; case .large: 1 }
    }
}

private struct GalleryArea {
    let size: CGSize
    let card: CGSize
    let start: CGRect
    var bottom: CGFloat { size.height - 58 }
    var center: CGFloat { (bottom + 38) / 2 }

    init(_ geo: GeometryProxy, _ preference: CommentSize, _ origin: CGRect) {
        size = geo.size
        let frame = geo.frame(in: .global)
        start = origin.offsetBy(dx: -frame.minX, dy: -frame.minY)
        card = CGSize(width: min(600, geo.size.width * 0.925) * preference.scale,
                      height: max(1, geo.size.height - 96) * preference.scale)
    }
}

// During a page change the outgoing image narrows and rounds off before
// the incoming image finishes expanding from the opposite edge.
private struct PageMotion: AnimatableModifier {
    var fraction: CGFloat
    let area: GalleryArea
    let top: Bool
    let reduce: Bool

    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func body(content: Content) -> some View {
        let t = min(1, max(0, fraction))
        let travel = reduce ? 0 : t
        let width = area.card.width * (1 - 0.92 * travel)
        let height = area.card.height * (1 - travel) * (1 - travel * 0.35) + 4 * travel
        let end: CGFloat = top ? 0 : area.bottom
        let y = area.center + (end - area.center) * travel
        return content
            .scaleEffect(1 - 0.92 * travel)
            .mask {
                RoundedRectangle(cornerRadius: 20 + 46 * travel, style: .continuous)
                    .frame(width: width, height: height)
            }
            .opacity(reduce ? 1 - t : min(1, (1 - t) * 5))
            .offset(y: y - area.center)
    }
}

private struct GalleryPhoto: View {
    let item: Comment.Picture
    let zoom: Bool
    let pan: CGSize
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let shown = image ?? item.thumb.flatMap({ ImageStore.shared.cached($0, pixels: 400) }) {
                Image(uiImage: shown).resizable().scaledToFit()
                    .scaleEffect(zoom ? 2 : 1).offset(zoom ? pan : .zero)
                    .clipShape(.rect(cornerRadius: 20))
            } else if failed { Text("图片暂时无法加载") } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item) {
            guard let url = item.full ?? item.thumb else { failed = true; return }
            let loaded = await ImageStore.shared.image(url, pixels: 2400)
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}

struct CommentGallery: View {
    // Freeze the loaded sequence while the underlying comment page keeps updating.
    @State private var items: [Comment.Picture]
    @State private var index: Int
    @State private var outgoing: Int?
    @State private var direction = 1
    @State private var progress: CGFloat = 0
    @State private var shown = false
    @State private var closing = false
    @State private var zoom = false
    @State private var pan = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @AppStorage("comments.size") private var preference = CommentSize.medium
    let origin: CGRect
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(items: [Comment.Picture], selected: Comment.Picture, origin: CGRect) {
        self.origin = origin
        _items = State(initialValue: items)
        _index = State(initialValue: items.firstIndex(of: selected) ?? 0)
    }

    var body: some View {
        GeometryReader { geo in
            let area = GalleryArea(geo, preference, origin)
            ZStack {
                Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                    .opacity(shown ? 0.86 : 0)
                ForEach(outgoing.map { [$0, index] } ?? [index], id: \.self) { i in
                    card(i, area)
                }
                if !zoom {
                    Text(items.count == 1 ? "双击放大 · 右滑关闭" : "上下滑动切图 · 双击放大 · 右滑关闭")
                        .font(.caption2).padding(.horizontal, 10).padding(.vertical, 5).glassEffect()
                        .position(x: area.size.width / 2, y: 18)
                        .opacity(shown ? 1 : 0).allowsHitTesting(false)
                }
                Text("\(index + 1) / \(items.count)").font(.caption.monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 4).glassEffect()
                    .position(x: area.size.width / 2, y: area.bottom - 16)
                    .opacity(shown ? 1 : 0)
                    .accessibilityAdjustableAction { turn($0 == .increment ? 1 : -1) }
                Button { close() } label: {
                    Image(systemName: "xmark").font(.title3.bold()).foregroundStyle(.white)
                        .frame(width: 46, height: 46).background(.red, in: .circle)
                }
                .accessibilityLabel("关闭")
                .position(x: area.size.width / 2, y: area.size.height - 27)
                .opacity(shown ? 1 : 0)
            }
            .contentShape(.rect)
            .simultaneousGesture(swipe(area))
        }
        .presentationBackground(.clear)
        .task {
            // Present the transparent cover without UIKit's slide, then animate the card itself.
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard !closing else { return }
            withAnimation(reduce ? nil : .timingCurve(0.2, 0.74, 0.24, 1, duration: 0.27)) { shown = true }
        }
    }

    private func card(_ i: Int, _ area: GalleryArea) -> some View {
        let old = i == outgoing
        let toTop = old ? direction > 0 : direction < 0
        let t: CGFloat = outgoing == nil ? 0 : (old ? progress : 1 - progress)
        let movement = CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
        let entering = !shown && !closing && !reduce && !area.start.isEmpty
        let x = entering ? area.start.midX : area.size.width / 2
        let y = entering ? area.start.midY : area.center
        let scale = entering ? min(1, area.start.width / max(1, area.card.width), area.start.height / max(1, area.card.height)) : 1
        return GalleryPhoto(item: items[i], zoom: zoom, pan: movement)
            .frame(width: area.card.width, height: area.card.height)
            .contentShape(.rect)
            .onTapGesture(count: 2) { withAnimation(.smooth) { zoom.toggle(); pan = .zero } }
            .modifier(PageMotion(fraction: t, area: area, top: toTop, reduce: reduce))
            .scaleEffect(scale)
            .opacity(shown ? 1 : 0)
            .position(x: x, y: y)
            .offset(zoom || outgoing != nil || reduce ? .zero : CGSize(width: max(0, drag.width) * 0.45, height: drag.height * 0.22))
            .transition(.identity)
    }

    private func swipe(_ area: GalleryArea) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { v, s, _ in s = v.translation }
            .onEnded { v in
                let d = v.translation
                if zoom {
                    let x = area.card.width / 2, y = area.card.height / 2
                    pan = CGSize(width: min(x, max(-x, pan.width + d.width)), height: min(y, max(-y, pan.height + d.height)))
                } else if d.width > 70 && d.width > abs(d.height) { close() }
                else if abs(d.height) > 42 && abs(d.height) > abs(d.width) { turn(d.height < 0 ? 1 : -1) }
            }
    }

    private func turn(_ by: Int) {
        guard !closing, outgoing == nil, items.indices.contains(index + by) else { return }
        direction = by
        outgoing = index
        index += by
        zoom = false
        pan = .zero
        progress = 0
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(reduce ? nil : .timingCurve(0.4, 0.02, 0.35, 1, duration: 0.25)) {
                progress = 1
            } completion: { outgoing = nil; progress = 0 }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(reduce ? nil : .easeOut(duration: 0.14)) {
            shown = false
        } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { dismiss() }
        }
    }
}
