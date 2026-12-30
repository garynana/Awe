// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AweCore

enum CommentSize: String, CaseIterable {
    case small = "小", medium = "中", large = "大"
    var height: CGFloat {
        switch self { case .small: 48; case .medium: 80; case .large: 120 }
    }
}

struct CommentGallery: View {
    let items: [Comment.Picture]
    @State private var index: Int
    @State private var image: UIImage?
    @State private var failed = false
    @State private var zoom = false
    @State private var pan = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @AppStorage("comments.island") private var island = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(items: [Comment.Picture], selected: Comment.Picture) {
        self.items = items
        _index = State(initialValue: items.firstIndex(of: selected) ?? 0)
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("上下滑动切图 · 双击放大 · 右滑关闭")
                .font(.caption).padding(.horizontal, 12).padding(.vertical, 6).glassEffect()
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 23))
                        .scaleEffect(zoom ? 2 : 1)
                        .offset(zoom ? CGSize(width: pan.width + drag.width, height: pan.height + drag.height) : drag)
                        .id(index).transition(.opacity)
                } else if failed { Text("图片暂时无法加载") } else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped().contentShape(.rect)
            .onTapGesture(count: 2) { withAnimation(.smooth) { zoom.toggle(); pan = .zero } }
            .gesture(DragGesture().updating($drag) { v, s, _ in s = v.translation }.onEnded { v in
                let d = v.translation
                if zoom {
                    pan = CGSize(width: pan.width + d.width, height: pan.height + d.height)
                } else if d.width > 70 && d.width > abs(d.height) { dismiss() }
                else if abs(d.height) > 42 && abs(d.height) > abs(d.width) {
                    let next = index + (d.height < 0 ? 1 : -1)
                    if items.indices.contains(next) { image = nil; index = next }
                }
            })
            Text("\(index + 1) / \(items.count)").font(.caption.monospacedDigit())
                .padding(.horizontal, 12).padding(.vertical, 5).glassEffect()
                .accessibilityAdjustableAction { direction in
                    let next = index + (direction == .increment ? 1 : -1)
                    if items.indices.contains(next) { index = next; zoom = false; pan = .zero }
                }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.title3.bold()).frame(width: 46, height: 46).background(.red, in: .circle)
            }.accessibilityLabel("关闭")
        }
        .padding(12).foregroundStyle(.white)
        .presentationBackground(.ultraThinMaterial)
        .overlay {
            GeometryReader { geo in
                if island && geo.safeAreaInsets.top >= 59 && UIDevice.current.userInterfaceIdiom == .phone {
                    Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1)
                        .frame(width: 128, height: 39)
                        .shadow(color: .cyan, radius: 5)
                        .position(x: geo.size.width / 2, y: 30 - geo.safeAreaInsets.top)
                        .id(index).transition(.scale(scale: 0.8).combined(with: .opacity))
                        .animation(reduce ? nil : .bouncy, value: index)
                }
            }.allowsHitTesting(false)
        }
        .task(id: index) {
            failed = false
            guard items.indices.contains(index), let url = items[index].full ?? items[index].thumb else { failed = true; return }
            let loaded = await ImageStore.shared.image(url, pixels: 2400)
            guard !Task.isCancelled else { return }
            image = loaded
            failed = loaded == nil
        }
    }
}
