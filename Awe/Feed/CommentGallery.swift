// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AweCore

enum CommentSize: String, CaseIterable {
    case small = "小", medium = "中", large = "大"
    func card(in area: CGSize) -> CGSize {
        let scale: CGFloat = switch self { case .small: 0.62; case .medium: 0.81; case .large: 1 }
        let width = min(520, area.width * 0.91)
        let height = min(area.height * 0.77, width * 16 / 9)
        return CGSize(width: width * scale, height: height * scale)
    }
}

private struct GalleryArea {
    let size: CGSize
    let top: CGFloat
    let island: Bool
    let card: CGSize
    var bottom: CGFloat { size.height - 58 }
    var islandY: CGFloat { island ? -top * 0.5 : 0 }
    var islandHeight: CGFloat { min(41, top * 0.64) }
    var islandWidth: CGFloat { min(size.width * 0.36, islandHeight * 3.42) }

    init(_ geo: GeometryProxy, _ preference: CommentSize, _ enabled: Bool) {
        size = geo.size
        top = geo.safeAreaInsets.top
        island = enabled && UIDevice.current.userInterfaceIdiom == .phone &&
            geo.size.height > geo.size.width && geo.safeAreaInsets.top >= 59
        card = preference.card(in: geo.size)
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
    @AppStorage("comments.island") private var island = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(items: [Comment.Picture], selected: Comment.Picture) {
        _items = State(initialValue: items)
        _index = State(initialValue: items.firstIndex(of: selected) ?? 0)
    }

    var body: some View {
        GeometryReader { geo in
            let area = GalleryArea(geo, preference, island)
            ZStack {
                Color.clear.contentShape(.rect)
                if area.island {
                    Capsule().strokeBorder(.white.opacity(outgoing == nil ? 0.35 : 0.95), lineWidth: 1)
                        .frame(width: area.islandWidth, height: area.islandHeight)
                        .shadow(color: .white, radius: outgoing == nil ? 2 : 7)
                        .position(x: area.size.width / 2, y: area.islandY)
                        .allowsHitTesting(false)
                }
                ForEach(outgoing.map { [$0, index] } ?? [index], id: \.self) { i in
                    card(i, area)
                }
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
            withAnimation(reduce ? nil : .smooth(duration: 0.32)) { shown = true }
        }
    }

    private func card(_ i: Int, _ area: GalleryArea) -> some View {
        let old = i == outgoing
        let toTop = old ? direction > 0 : direction < 0
        let t: CGFloat = outgoing == nil ? 0 : (old ? progress : 1 - progress)
        let h = area.card.height
        let center = area.bottom - h / 2
        let destination = toTop ? area.islandY : area.bottom
        let scale: CGFloat = shown ? 1 - t * 0.94 : 0.16
        let radius: CGFloat = min(26, area.card.width * 0.068)
        let shape = RoundedRectangle(cornerRadius: radius + 90 * t, style: .continuous)
        let movement = CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
        return GalleryPhoto(item: items[i], zoom: zoom, pan: movement)
            .frame(width: area.card.width, height: h)
            .background(.thinMaterial, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.38), lineWidth: 1) }
            .overlay(alignment: .bottom) {
                Text("\(i + 1) / \(items.count)").font(.caption.monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 4).glassEffect().padding(.bottom, 8)
                    .accessibilityAdjustableAction { turn($0 == .increment ? 1 : -1) }
            }
            .overlay(alignment: .top) {
                if !zoom && !old && outgoing == nil && center - h / 2 > 32 {
                    Text("上下滑动切图 · 双击放大 · 右滑关闭")
                        .font(.caption2).padding(.horizontal, 10).padding(.vertical, 5).glassEffect().offset(y: -31)
                }
            }
            .contentShape(.rect)
            .onTapGesture(count: 2) { withAnimation(.smooth) { zoom.toggle(); pan = .zero } }
            .scaleEffect(reduce ? 1 : scale)
            .opacity(shown ? 1 - t : 0)
            .position(x: area.size.width / 2, y: reduce ? center : (shown ? center + (destination - center) * t : area.bottom))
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
            withAnimation(reduce ? nil : .timingCurve(0.35, 0, 0.2, 1, duration: 0.25)) {
                progress = 1
            } completion: { outgoing = nil; progress = 0 }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        withAnimation(reduce ? nil : .smooth(duration: 0.22)) {
            shown = false
        } completion: {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { dismiss() }
        }
    }
}
