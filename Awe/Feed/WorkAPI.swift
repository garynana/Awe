// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// DYYY 的分享链接 GET 请求与视频列表格式；兼容作品详情和扁平统计字段。
enum WorkAPI {
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
    struct Video: Identifiable {
        let level: String
        let url: URL
        var id: URL { url }
    }
    typealias Object = [String: Any]

    static func endpoint(_ template: String, id: String, link: URL) throws -> URL {
        var value = template.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let encoded = link.absoluteString.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
        if value.contains("{url}") || value.contains("{id}") {
            value = value.replacingOccurrences(of: "{url}", with: encoded)
                .replacingOccurrences(of: "{id}", with: id.addingPercentEncoding(withAllowedCharacters: safe) ?? "")
        } else if value.hasSuffix("=") {
            value += encoded
        } else {
            throw Failure("请在接口地址中填写 {url} 或 {id}，也可以用 url= 结尾。")
        }
        guard let url = https(value), url.fragment == nil else { throw Failure("请填写有效的 HTTPS 接口地址") }
        return url
    }

    static func https(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func validate(status: Int?) throws {
        guard let status, (200..<300).contains(status) else {
            throw Failure(status.map { "接口请求失败（HTTP \($0)）" } ?? "无有效 HTTP 响应")
        }
    }

    static func tikURL(id: String) throws -> URL {
        guard (1...20).contains(id.utf8.count), id.utf8.allSatisfy({ (48...57).contains($0) }),
              let url = URL(string: "https://api.tikhub.io/api/v1/douyin/app/v3/fetch_video_statistics?aweme_ids=" + id)
        else { throw Failure("作品 ID 无效") }
        return url
    }

    /// Only fixed field names and bounded decimal literals may enter the local diagnostic.
    static func rawFields(_ obj: Object, idsOnly: Bool = false) -> String {
        var keys = ["aweme_id", "item_id", "id"]
        if !idsOnly {
            keys += ["play", "digg", "comment", "collect", "share", "recommend", "download"].flatMap { [$0 + "_count", $0 + "Count", $0] }
            keys.append("views")
        }
        return keys.compactMap { key -> String? in
            guard let raw = obj[key] else { return nil }
            if let n = raw as? NSNumber, String(cString: n.objCType) == "c" { return key + "=bool" }
            guard raw is String || raw is NSNumber else { return key + "=非数值" }
            let text = String(describing: raw)
            guard text.count <= 21, Int64(text) != nil else { return key + "=无效" }
            return key + "=" + text + (raw is String ? "(字符串)" : "")
        }.joined(separator: " ")
    }

    static func payload(_ bytes: Data, id: String, trace: (String) -> Void = { _ in }) throws -> Object {
        guard let root = try? JSONSerialization.jsonObject(with: bytes) as? Object else {
            throw Failure("接口未返回有效的 JSON 对象")
        }
        if let code = root["code"] ?? root["status_code"], !["0","200"].contains(String(describing: code)) {
            throw Failure("接口返回失败，请检查地址和参数")
        }
        let data = root["data"] ?? root
        let dict = data as? Object
        if let status = dict?["status_code"], String(describing: status) != "0" {
            throw Failure("接口未成功返回作品数据")
        }
        let containers = ["statistics_list", "aweme_statistics", "statistics", "item_list"]
        let arrays = containers.filter { dict?[$0] is [Object] }
        guard arrays.count <= 1 else { throw Failure("接口返回多个统计列表，无法确认来源") }
        let rows = arrays.first.flatMap { dict?[$0] as? [Object] } ?? (data as? [Object])
        trace("响应 " + (arrays.first ?? "data") + " " + rawFields(root.filter { $0.key != "id" }, idsOnly: true))
        let objects = rows ?? dict.map { [$0] } ?? []
        // Validate the work before either statistics or download URLs reach the cache.
        func matches(_ object: Object, required: Bool) -> Bool {
            let keys = ["aweme_id", "item_id", "id"].compactMap { object[$0] }
            if keys.isEmpty { return !required }
            return keys.allSatisfy { key in
                if let text = key as? String { return text == id }
                guard let number = key as? NSNumber, ["q", "Q", "i", "I", "s", "S", "l", "L"].contains(String(cString: number.objCType)) else { return false }
                return number.stringValue == id
            }
        }
        if root["data"] != nil {
            let envelope = root.filter { $0.key == "aweme_id" || $0.key == "item_id" }
            guard matches(envelope, required: false) else { throw Failure("响应外层作品 ID 不匹配") }
        }
        if let dict, rows != nil, !matches(dict, required: false) {
            throw Failure("接口返回的作品 ID 不匹配")
        }
        var selected: Object?
        for (index, obj) in objects.enumerated() where !id.isEmpty {
            let detail = obj["aweme_detail"] as? Object ?? obj
            let item = detail[id] as? Object ?? detail
            if index < 5 { trace("行 \(index) " + rawFields(item, idsOnly: true)) }
            guard matches(obj, required: false), matches(detail, required: false),
                  matches(item, required: true) else { continue }
            guard selected == nil else { throw Failure("接口返回多条同 ID 数据，无法确定统计行") }
            trace("匹配行 \(index) " + rawFields(item))
            let nested = ["statistics", "stats"].filter { item[$0] is Object }
            for key in nested {
                guard let stats = item[key] as? Object else { continue }
                trace(key + " " + rawFields(stats))
                guard matches(stats, required: false) else { throw Failure("嵌套统计作品 ID 不匹配") }
            }
            guard nested.count <= 1 else { throw Failure("接口返回多个统计对象，无法确定来源") }
            selected = item
        }
        guard let selected else { throw Failure("接口未返回当前作品的数据") }
        return selected
    }

    static func counts(_ obj: Object, canonicalOnly: Bool = false) throws -> [String: Int] {
        let nested = obj["statistics"] as? Object ?? obj["stats"] as? Object
        let stats = nested ?? obj
        var result: [String: Int] = [:]
        for key in ["play", "digg", "comment", "collect", "share", "recommend", "download"] {
            let aliases = canonicalOnly ? [key + "_count"] : [key + "_count", key + "Count", key] + (key == "play" ? ["views"] : [])
            for name in aliases {
                guard let raw = stats[name] else { continue }
                if let n = raw as? NSNumber, String(cString: n.objCType) == "c" { break }
                guard let number = Int(String(describing: raw)), number >= 0 else { break }
                if nested != nil, let outer = obj[key + "_count"],
                   let other = Int(String(describing: outer)), other >= 0, other != number {
                    throw Failure("外层与嵌套统计字段不一致（" + key + "_count）")
                }
                result[key] = number
                break
            }
        }
        guard !result.isEmpty else { throw Failure("未识别播放量等统计字段") }
        return result
    }

    static func videos(_ obj: Object) throws -> [Video] {
        var result: [Video] = []
        func append(_ raw: Any?, level: String) {
            guard let text = raw as? String, let url = https(text), !result.contains(where: { $0.url == url }) else { return }
            result.append(Video(level: level, url: url))
        }
        for entry in (obj["video_list"] as? [Any] ?? []) + (obj["videos"] as? [Any] ?? []) {
            let row = entry as? Object
            let label = row?["level"] as? String ?? ""
            append(row?["url"] ?? entry, level: label.isEmpty ? "视频 \(result.count + 1)" : label)
        }
        if result.isEmpty {
            for key in ["url", "video", "video_url"] {
                append(obj[key], level: "保存视频")
                if !result.isEmpty { break }
            }
        }
        guard !result.isEmpty else { throw Failure("未找到可用的 HTTPS 视频直链") }
        return result
    }
}

extension WorkAPI {
    struct Report {
        var metrics: [(String, String)] = []
        var notes: [String] = []
    }

    /// Resolve every time the view reads the current reactions, never cache merged totals.
    static func report(current: [String: Int], result: WorkResult) -> Report {
        let fields = [("play", "播放量"), ("digg", "点赞量"), ("recommend", "推荐量"),
                      ("share", "分享量"), ("comment", "评论量"), ("collect", "收藏量"), ("download", "下载量")]
        var report = Report()
        var sources: [String: [String]] = [:]
        var differences: [String] = []
        for (key, label) in fields {
            let local = current[key].flatMap { $0 >= 0 && (key != "play" || $0 > 0) ? $0 : nil }
            let remote = result.counts[key].flatMap { $0 >= 0 ? $0 : nil }
            let provider = key == "play" ? result.playOrigin ?? result.origin : result.origin
            let useRemote = remote != nil && (local == nil || (key == "play" && remote != 0))
            let value = useRemote ? remote : local
            report.metrics.append((label, value.map { String($0) } ?? "未提供"))
            if value != nil {
                sources[useRemote ? provider : "当前作品", default: []].append(label)
            }
            if let local, let remote, local != remote, !useRemote {
                differences.append("\(label) \(remote) → \(local)")
            }
        }
        for name in sources.keys.sorted() {
            report.notes.append(name + " · " + (sources[name] ?? []).joined(separator: "、"))
        }
        if !differences.isEmpty {
            report.notes.append("数值不一致（" + result.origin + " → 回退至当前作品）" + differences.joined(separator: "、"))
        }
        if !result.origin.isEmpty {
            let state = result.cached ? "本地缓存（60 秒内）" : (result.refreshed ? "手动刷新" : "本次请求")
            report.notes.append(result.origin + " · " + state)
        }
        if let message = result.message {
            report.notes.append(message)
        } else if !result.origin.isEmpty && result.counts["play"] == nil {
            report.notes.append(result.origin + " 未提供播放量")
        } else if result.counts["play"] == 0 {
            report.notes.append(result.origin + " 返回播放量 0，未确认实际播放次数")
        }
        return report
    }
}

struct WorkResult {
    var counts: [String: Int] = [:]
    var videos: [WorkAPI.Video] = []
    var message: String?
    var builtIn = false
    var origin = ""
    var playOrigin: String?
    var cached = false
    var refreshed = false
    var requestedID = ""
    var requestedAt = Date()
    var trace: [String] = []
}

@MainActor
enum WorkCache {
    struct Key: Hashable {
        let generation: Int
        let id: String
        let kind: String
        let configuration: Int
    }
    private static var entries: [Key: (Date, WorkResult)] = [:]
    private struct Flight {
        let token: UUID
        let refresh: Bool
        let task: Task<WorkResult, Never>
    }
    private static var running: [Key: Flight] = [:]

    static func get(_ key: Key, refresh: Bool, make: @escaping @MainActor () async -> WorkResult) async -> WorkResult {
        entries = entries.filter { $0.value.0 > Date() }
        if refresh { entries[key] = nil }
        if let existing = running[key], !refresh || existing.refresh { return await existing.task.value }
        if !refresh, var hit = entries[key]?.1 {
            hit.cached = true
            hit.refreshed = false
            return hit
        }
        // A manual refresh supersedes the original lookup for all of its waiters.
        running[key]?.task.cancel()
        let task = Task {
            var result = await make()
            if Task.isCancelled {
                return WorkResult(message: "旧请求已由刷新取代", origin: key.kind, requestedID: key.id)
            }
            guard result.requestedID == key.id else {
                return WorkResult(message: "请求与缓存作品 ID 不匹配", origin: key.kind, requestedID: key.id)
            }
            result.refreshed = refresh
            return result
        }
        let token = UUID()
        running[key] = Flight(token: token, refresh: refresh, task: task)
        let result = await task.value
        guard running[key]?.token == token else { return result }
        running[key] = nil
        if result.message == nil && (!result.counts.isEmpty || !result.videos.isEmpty) {
            if entries.count >= 48, let first = entries.min(by: { $0.value.0 < $1.value.0 })?.key {
                entries[first] = nil
            }
            entries[key] = (Date().addingTimeInterval(60), result)
        }
        return result
    }
}
