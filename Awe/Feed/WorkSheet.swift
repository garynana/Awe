// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import Photos
import AweCore

struct WheelRequest: Identifiable {
    let id = UUID()
    let action: WheelAction
    let post: Post
}

@MainActor
private enum WorkDownloads {
    private struct MediaKey: Hashable {
        let account: Int
        let url: URL
    }
    private static var files: [MediaKey: (Date, URL)] = [:]
    private static var downloads: [MediaKey: Task<URL, Error>] = [:]

    static func video(_ url: URL, download: @escaping @MainActor () async throws -> URL) async throws -> URL {
        let key = MediaKey(account: AweClient.shared.generation, url: url)
        if let hit = files[key], hit.0 > Date(), FileManager.default.fileExists(atPath: hit.1.path) { return hit.1 }
        if let existing = downloads[key] { return try await existing.value }
        let task = Task { try await download() }
        downloads[key] = task
        defer { downloads[key] = nil }
        let file = try await task.value
        files[key] = (Date().addingTimeInterval(60), file)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            if files[key]?.1 == file { files[key] = nil }
            try? FileManager.default.removeItem(at: file)
        }
        return file
    }

}

struct WorkSheet: View {
    let request: WheelRequest
    var popup = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @AppStorage("api.source") private var source = MetricSource.local
    @State private var snapshot = WorkResult()
    @State private var activeLoad = UUID()
    @State private var builtIn = false
    @AppStorage("api.stats") private var stats = ""
    @AppStorage("api.download") private var download = ""
    @State private var place: String?
    @State private var videos: [WorkAPI.Video] = []
    @State private var message: String?
    @State private var loading = true
    @State private var showSettings = false
    @State private var retry = 0
    @State private var completed: Query?
    @State private var completedKey: WorkCache.Key?
    private var post: Post { request.post }
    private var isInfo: Bool { request.action == .info }

    private func values(_ post: Post, live: Bool) -> [String: Int] {
        let r = live ? Reactions.of(post) : nil
        var current = ["digg": r?.likes ?? post.likes, "comment": r?.comments ?? post.comments,
                       "collect": r?.collects ?? post.collects, "share": post.shares]
        for key in post.missingStatistics where current[key] == 0 { current[key] = nil }
        current["play"] = post.playCount
        current["recommend"] = post.recommendCount
        current["download"] = post.downloadCount
        return current
    }

    private var report: WorkAPI.Report {
        let associated = completed == query && snapshot.requestedID == post.id
        return WorkAPI.report(current: values(post, live: true), result: associated ? snapshot : WorkResult())
    }

    private func copyDiagnostics() {
        let current = values(post, live: true)
        let summary = WorkAPI.report(current: current, result: snapshot)
        var lines = ["作品 \(post.id) 请求 \(snapshot.requestedID) \(snapshot.requestedAt.ISO8601Format())",
                     "作品原值 " + WorkAPI.rawFields(values(post, live: false)),
                     "当前互动 " + WorkAPI.rawFields(current)]
        if let rejected = post.rejectedStatisticsID { lines.append("已排除作品原统计 ID " + rejected) }
        lines += snapshot.trace
        lines.append("解析 " + WorkAPI.rawFields(snapshot.counts))
        lines.append("展示 " + summary.metrics.map { $0.0 + "=" + $0.1 }.joined(separator: " "))
        lines += summary.notes
        UIPasteboard.general.setItems([["public.utf8-plain-text": lines.joined(separator: "\n")]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        router.say("已复制本机诊断，5 分钟后过期")
    }

    private var diagnosticButton: some View {
        Button("复制取数诊断", action: copyDiagnostics).disabled(loading || completed != query || snapshot.requestedID != post.id)
    }


    private struct Query: Equatable {
        let request: UUID
        let generation: Int
        let source: MetricSource
        let configuration: String
        let retry: Int
    }
    private var query: Query {
        Query(request: request.id, generation: AweClient.shared.generation, source: isInfo ? source : .local,
              configuration: isInfo ? (source == .custom ? stats : "") : download, retry: retry)
    }

    var body: some View {
        Group {
            if popup {
                GeometryReader { geo in
                    ZStack {
                        Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { dismiss() }
                        Group { if isInfo { card } else { downloadCard } }
                            .frame(width: max(1, min(geo.size.width - 24, 420)), height: max(1, min(geo.size.height - 28, isInfo ? 620 : CGFloat(min(520, 205 + 56 * max(1, builtIn ? post.qualities.count + 1 : videos.count))))))
                            .clipShape(.rect(cornerRadius: 30))
                            .glassEffect(.regular, in: .rect(cornerRadius: 30))
                            .shadow(color: .black.opacity(0.16), radius: 22, y: 8)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                panel.presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack { WheelSettings().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { showSettings = false } }
            } }
        }
        .task(id: showSettings ? nil : query) {
            guard !showSettings else { return }
            await load()
        }
        .task(id: post.id) { if isInfo { place = await Places.find(post) } }
    }

    private var linkText: String { post.webURL.absoluteString }
    private var authorHandle: String { post.accountHandle ?? "未提供" }
    private var authorUID: String { post.accountUID ?? "未提供" }
    private static let fullDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private var facts: [(String, String)] {
        let stamp = post.published.map { Self.fullDate.string(from: $0) }
        let day = stamp.map { String($0.prefix(10)) }
        let time = stamp.map { String($0.suffix(8)) }
        return [("发布日期", day ?? "未提供"), ("发布时间", time ?? "未提供"),
                ("发布属地", place ?? Places.known(post) ?? "未提供"),
                ("作品时长", post.isGallery ? "图文" : post.duration > 0 ? post.duration.clock : "未提供")]
    }

    private func copyAll() {
        let header = [post.author.name, "抖音号 " + authorHandle, "UID " + authorUID,
                      post.caption, "作品 ID " + post.id, linkText]
        let summary = report
        let numbers = (summary.metrics + facts).map { "\($0.0) \($0.1)" }
        UIPasteboard.general.string = (header + numbers + summary.notes).joined(separator: "\n")
        dismiss()
        router.say("已复制作品数据")
    }

    private var card: some View {
        let summary = report
        let metrics = summary.metrics
        let notes = summary.notes.joined(separator: "\n")
        return VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        Avatar(url: post.author.avatar, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(post.author.name).contentFont(18, fallback: .headline).lineLimit(1)
                            Text("抖音号  \(authorHandle)").lineLimit(1)
                            Text("UID  \(authorUID)").lineLimit(1)
                        }.contentFont(12, fallback: .caption)
                        Spacer(minLength: 0)
                        if loading { ProgressView() }
                        else {
                            Button { retry += 1 } label: { Image(systemName: "arrow.clockwise").frame(width: 28, height: 32) }
                                .buttonStyle(.glass).accessibilityLabel("刷新数据")
                        }
                    }
                    if !post.caption.isEmpty {
                        Text(post.caption).contentFont(14, fallback: .subheadline).lineLimit(3)
                    }
                    Text("作品链接  \(linkText)").contentFont(11, fallback: .caption2).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.68).textSelection(.enabled)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(metrics.indices, id: \.self) { i in
                            let pair = metrics[i]
                            VStack(spacing: 6) {
                                Text(pair.0).contentFont(12, fallback: .caption).foregroundStyle(.secondary)
                                Text(pair.1).contentFont(16, fallback: .callout.weight(.semibold)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.62).contentTransition(.numericText())
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(.primary.opacity(0.09), in: .rect(cornerRadius: 13))
                            .accessibilityElement(children: .combine)
                        }
                    }
                    VStack(spacing: 5) {
                        ForEach(facts.indices, id: \.self) { i in
                            LabeledContent(facts[i].0, value: facts[i].1)
                        }
                    }.contentFont(13, fallback: .footnote).monospacedDigit().padding(.horizontal, 4)
                    Text(notes).contentFont(12, fallback: .caption).foregroundStyle(.secondary)
                    diagnosticButton.contentFont(13, fallback: .footnote)
                }
            }.scrollIndicators(.hidden)
            HStack(spacing: 10) {
                Button { dismiss() } label: { Text("关闭").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                Button(action: copyAll) { Text("复制全部").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(Color.brand).disabled(loading)
            }.controlSize(.large)
        }.padding(18)
    }

    private var downloadCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Avatar(url: post.author.avatar, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("选择下载画质").contentFont(18, fallback: .headline)
                    Text(post.author.name).contentFont(13, fallback: .caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.glass).accessibilityLabel("接口设置")
            }
            ScrollView {
                VStack(spacing: 8) {
                    if loading { ProgressView("正在获取画质").padding() }
                    else if builtIn {
                        ForEach([Quality.auto] + post.qualities, id: \.self) { quality in
                            downloadRow(quality == .auto ? "默认播放源" : quality.title) {
                                dismiss()
                                PhotoSaver.start(post, quality: quality)
                            }
                        }
                    } else {
                        ForEach(videos) { item in
                            downloadRow(item.level) {
                                dismiss()
                                Task { await save(item) }
                            }
                        }
                        if let message {
                            Text(message).contentFont(14, fallback: .subheadline)
                            Button("重新请求") { retry += 1 }.buttonStyle(.glass)
                        }
                    }
                }
            }
            Text(builtIn ? "Awe 内置 · 选择后保存到相册" : "接口下载 · 选择后保存到相册")
                .contentFont(12, fallback: .caption).foregroundStyle(.secondary)
            Button { dismiss() } label: { Text("关闭").frame(maxWidth: .infinity) }
                .buttonStyle(.glass).controlSize(.large)
        }.padding(18)
    }

    private func downloadRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).contentFont(16, fallback: .headline).lineLimit(1)
                Spacer()
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.brand)
            }
            .padding(.horizontal, 16).frame(height: 48)
            .background(.primary.opacity(0.09), in: .rect(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    private var panel: some View {
        let summary = report
        let metrics = summary.metrics
        let notes = summary.notes.joined(separator: "\n")
        return NavigationStack {
            List {
                Section {
                    Text(post.author.name).contentFont(17, fallback: .headline)
                    Text(post.caption).lineLimit(2).foregroundStyle(.secondary)
                    LabeledContent("作品 ID", value: post.id).contentFont(13, fallback: .footnote).textSelection(.enabled)
                }
                if isInfo {
                    Section {
                        ForEach(metrics.indices, id: \.self) { i in
                            LabeledContent(metrics[i].0, value: metrics[i].1).monospacedDigit()
                        }
                        Button("刷新数据") { retry += 1 }.disabled(loading)
                        Button("复制作品数据", systemImage: "doc.on.doc", action: copyAll).disabled(loading)
                        diagnosticButton
                    } footer: {
                        Text(notes)
                    }
                }
                if loading { HStack { ProgressView(); Text("正在请求接口") } }
                if !isInfo, let message {
                    Text(message).contentFont(13, fallback: .footnote).foregroundStyle(.secondary)
                    if !loading {
                        Button("重新请求") { retry += 1 }
                    }
                }
                Button("轮盘与接口设置") { showSettings = true }
            }
            .scrollContentBackground(popup ? .hidden : .visible)
            .toolbarBackground(popup ? .hidden : .automatic, for: .navigationBar)
            .navigationTitle(isInfo ? "作品数据" : "接口下载")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func load() async {
        let input = query
        let template = input.configuration.trimmingCharacters(in: .whitespacesAndNewlines)
        let credential = input.source == .tik ? TikKey.load() : nil
        let key = WorkCache.Key(generation: input.generation, id: post.id,
                                kind: isInfo ? input.source.rawValue : "download",
                                configuration: credential?.hashValue ?? template.hashValue)
        guard completed != input || completedKey != key else { return }
        let refresh = input.retry > 0 && completedKey == key
        completed = nil
        let token = UUID()
        activeLoad = token
        loading = true
        snapshot = WorkResult()
        message = nil
        videos = []
        builtIn = false
        defer { if activeLoad == token { loading = false } }
        let result = await WorkCache.get(key, refresh: refresh) {
            await fetch(input.source, template: template, credential: credential)
        }
        guard !Task.isCancelled, activeLoad == token, query == input else { return }
        completed = input
        completedKey = key
        snapshot = result
        videos = result.videos
        message = result.message
        builtIn = result.builtIn
    }

    private func fetch(_ selected: MetricSource, template: String, credential: String?) async -> WorkResult {
        var result = WorkResult()
        result.requestedID = post.id
        result.origin = selected == .local ? "Awe 作品详情" : selected.rawValue
        if !isInfo && template.isEmpty {
            result.builtIn = true
            result.message = "内置保存使用本机缓存或作品播放源，无需解析服务。"
            return result
        }
        if isInfo && selected == .local {
            do {
                let detail = try await AweClient.shared.post(post.id)
                guard detail.id == post.id else { throw WorkAPI.Failure("作品不匹配") }
                result.trace.append("详情 " + detail.id + " " + WorkAPI.rawFields(values(detail, live: false)))
                if let rejected = detail.rejectedStatisticsID { result.trace.append("已排除详情统计 ID " + rejected) }
                result.counts = ["digg": detail.likes, "collect": detail.collects, "comment": detail.comments, "share": detail.shares]
                for key in detail.missingStatistics { result.counts[key] = nil }
                result.counts["play"] = detail.playCount.flatMap { $0 > 0 ? $0 : nil }
                result.counts["recommend"] = detail.recommendCount
                result.counts["download"] = detail.downloadCount
            } catch { result.message = "详情暂时不可用，已保留当前作品数据。" }
            if !Task.isCancelled, result.counts["play"] == nil, (post.playCount ?? 0) <= 0 {
                if let n = await AweClient.shared.supplementaryPlays(post), n > 0 {
                    result.counts["play"] = n
                    result.playOrigin = "单作品元数据"
                } else if result.message == nil {
                    result.message = "内置来源未提供可确认的播放量。"
                }
            }
            return result
        }
        do {
            var request: URLRequest
            if isInfo && selected == .tik {
                guard let key = credential, !key.isEmpty else { throw WorkAPI.Failure("请先在轮盘设置中配置 TikHub Key。") }
                let url = try WorkAPI.tikURL(id: post.id)
                result.trace.append("GET fetch_video_statistics " + (url.query ?? ""))
                request = URLRequest(url: url)
                request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            } else {
                guard !template.isEmpty else { throw WorkAPI.Failure("请在下方填写播放量解析接口。") }
                request = URLRequest(url: try WorkAPI.endpoint(template, id: post.id, link: post.webURL))
            }
            let session = Self.session()
            defer { session.invalidateAndCancel() }
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse { result.trace.append("HTTP \(http.statusCode)") }
            try Self.validate(response)
            if selected == .tik, response.url != request.url {
                throw WorkAPI.Failure("响应地址与请求不匹配")
            }
            let obj = try WorkAPI.payload(data, id: post.id) { line in
                if isInfo { result.trace.append(line) }
            }
            if isInfo {
                result.counts = try WorkAPI.counts(obj, canonicalOnly: selected == .tik)
            }
            else { result.videos = try WorkAPI.videos(obj) }
        } catch {
            result.message = (error as? WorkAPI.Failure)?.message ?? "请求失败，请检查网络和接口设置。"
        }
        return result
    }

    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration: config, delegate: SecureRedirect(), delegateQueue: nil)
    }

    private static func validate(_ response: URLResponse) throws {
        try WorkAPI.validate(status: (response as? HTTPURLResponse)?.statusCode)
    }

    private func save(_ item: WorkAPI.Video) async {
        guard let job = DownloadJob("准备下载", key: "api-" + item.url.absoluteString) else { return }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
            job.finish("请在系统设置中允许添加照片", failed: true)
            return
        }
        do {
            let target = try await WorkDownloads.video(item.url) {
                let session = Self.session()
                defer { session.invalidateAndCancel() }
                let (file, response) = try await session.download(from: item.url, delegate: MediaTransfer(httpsOnly: true, report: job.transfer("下载 · " + item.level)))
                defer { try? FileManager.default.removeItem(at: file) }
                try Self.validate(response)
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                try FileManager.default.moveItem(at: file, to: target)
                return target
            }
            job.stage("正在写入相册")
            try await PHPhotoLibrary.shared().performChanges {
                let asset = PHAssetCreationRequest.forAsset()
                asset.addResource(with: .video, fileURL: target, options: nil)
            }
            job.finish("视频已保存到相册")
        } catch { job.fail(error) }
    }
}

private final class SecureRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        if task.originalRequest?.value(forHTTPHeaderField: "Authorization") != nil {
            completionHandler(nil)
            return
        }
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }
}
