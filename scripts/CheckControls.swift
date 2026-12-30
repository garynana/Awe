// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CoreGraphics

@main
struct CheckControls {
    @MainActor static func main() async throws {
        for box in [CGRect(x: 0, y: 0, width: 390, height: 844), CGRect(x: 12, y: 8, width: 800, height: 390)] {
            for mode in TapLayout.allCases {
                for x in [-1,0,1] {
                    for y in [-1,0,1] {
                        let p = CGPoint(x: box.midX + CGFloat(x), y: box.midY + CGFloat(y))
                        for full in TapAction.allCases {
                            for a in TapAction.allCases {
                                for b in TapAction.allCases {
                                    let got = mode.action(full: full, point: p, bounds: box, left: a, right: b, top: b, bottom: a)
                                    let expected: TapAction = mode == .full ? full : mode == .sides ? (x < 0 ? a : b) : (y < 0 ? b : a)
                                    precondition(got == expected)
                                }
                            }
                        }
                    }
                }
            }
        }
        print("Tap layout checks passed")
        let size = CGSize(width: 390, height: 844)
        let origin = CGPoint(x: 56, y: 92)
        var hold = HoldRules()
        precondition(hold.tenths == 15 && hold.points == 34 && hold.region(origin, size: size) == nil)
        for step in 6...40 {
            hold.points = step * 2
            let d = CGFloat(hold.points)
            precondition(hold.direction(from: origin, to: origin) == nil)
            precondition(hold.direction(from: origin, to: CGPoint(x: origin.x + d - 1, y: origin.y)) == nil)
            let deltas: [CGPoint] = [.init(x: 0, y: -d), .init(x: d, y: 0), .init(x: 0, y: d), .init(x: -d, y: 0)]
            for (index, delta) in deltas.enumerated() {
                let to = CGPoint(x: origin.x + delta.x, y: origin.y + delta.y)
                precondition(hold.direction(from: origin, to: to) == index)
            }
        }
        hold.split = true
        let lowerLeft = CGPoint(x: 40, y: 480)
        precondition(hold.region(lowerLeft, size: size) == .speed)
        hold.vertical = true
        precondition(hold.region(lowerLeft, size: size) == .wheel)
        let sample = "https://v.douyin.com/1LVqZij-qBU/"
        precondition(ShortShare.extract("分享 \(sample)?foo=123 打开抖音") == sample)
        precondition(ShortShare.extract("https://www.douyin.com/video/1234") == nil)
        precondition(ShortShare.extract("https://v.douyin.com.other.com/a/") == nil)
        print("Hold and short link checks passed")
        for gallery in [true, false] {
            let choices = WheelAction.choices(gallery: gallery)
            let commentActions = WheelAction.commentActions(gallery: gallery)
            precondition(commentActions == choices.filter { ![.pip, .audio, .comments, .collect].contains($0) })
            precondition(commentActions.contains(.save) && commentActions.contains(.soundtrack))
            precondition(commentActions.contains(.movie) == gallery && commentActions.contains(.quality) != gallery)
            let defaults = WheelAction.defaults(gallery: gallery)
            precondition(defaults.count == 4 && defaults[3] == .recommend)
            precondition(choices.contains(.download) == !gallery)
            for i in 0..<4 {
                for action in choices {
                    var layout = defaults
                    layout[i] = action
                    let restored = layout.map { WheelAction(rawValue: $0.rawValue) }
                    precondition(restored[i] == action)
                }
            }
        }
        precondition(WheelAction.choices(gallery: false).contains(.pip))
        precondition(WheelAction.choices(gallery: false).contains(.audio))
        precondition(WheelAction.choices(gallery: true).contains(.forward))
        precondition(!WheelAction.choices(gallery: true).contains(.pip))
        let galleryActions = WheelAction.choices(gallery: true)
        precondition(galleryActions.prefix(4).elementsEqual([.picture, .save, .soundtrack, .movie]))
        precondition(galleryActions.filter { $0 == .save }.count == 1)
        precondition(!WheelAction.choices(gallery: false).contains(.movie))
        precondition(!WheelAction.choices(gallery: false).contains(.picture))
        print("Wheel action checks passed")
        for mode in PlaybackMode.allCases {
            for clean in [false, true] {
                let enabled = mode == .window || (mode == .clean && clean)
                precondition(mode.usesPiP(clean: clean) == enabled)
            }
            for choice in [PlaybackMode.audio, .window] {
                precondition(mode.toggling(choice) == (mode == choice ? .pause : choice))
            }
        }
        print("Background mode checks passed")
        precondition(AuthorSwipe.begins(x: 358, width: 390, velocity: CGPoint(x: -200, y: 10)))
        precondition(!AuthorSwipe.begins(x: 357, width: 390, velocity: CGPoint(x: -200, y: 10)))
        precondition(!AuthorSwipe.begins(x: 10, width: 390, velocity: CGPoint(x: -240, y: 0)))
        precondition(!AuthorSwipe.begins(x: 380, width: 390, velocity: CGPoint(x: 200, y: 5)))
        precondition(!AuthorSwipe.begins(x: 380, width: 390, velocity: CGPoint(x: -50, y: 190)))
        precondition(AuthorSwipe.begins(x: 1000, width: 1024, velocity: CGPoint(x: -400, y: 5)))
        precondition(AuthorSwipe.finishes(CGPoint(x: -90, y: 10), width: 390))
        precondition(!AuthorSwipe.finishes(CGPoint(x: 90, y: 10), width: 390))
        precondition(!AuthorSwipe.finishes(CGPoint(x: -16, y: 0), width: 390))
        precondition(!AuthorSwipe.allowsPage(0, count: 3))
        precondition(!AuthorSwipe.allowsPage(1, count: 3))
        precondition(AuthorSwipe.allowsPage(2, count: 3))
        precondition(AuthorSwipe.allowsPage(0, count: 1))
        let extra = try WorkAPI.counts(["statistics": ["recommend_count": 509, "download_count": 38]])
        precondition(extra["recommend"] == 509 && extra["download"] == 38)
        print("Author swipe and extended statistics checks passed")
        for (json, expected) in [(#"{"play_count":"10900"}"#, Optional(10900)), (#"{"play_count":0}"#, 0), (#"{"play_count":-1}"#, nil), ("{}", nil)] {
            let stats = try JSONDecoder().decode(WorkStatistics.self, from: Data(json.utf8))
            precondition(stats.plays == expected)
        }
        print("Play count checks passed")
        let link = URL(string: "https://www.douyin.com/video/42?a=1&b=2")!
        let endpoint = try WorkAPI.endpoint("https://example.com/?url=", id: "42", link: link)
        precondition(URLComponents(url: endpoint, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == link.absoluteString)
        let keyed = try WorkAPI.endpoint("https://example.com/{id}?url={url}", id: "42", link: link)
        precondition(keyed.path == "/42")
        precondition((try? WorkAPI.endpoint("http://example.com/?url=", id:"42", link: link)) == nil)
        func payload(_ json: String) throws -> WorkAPI.Object { try WorkAPI.payload(Data(json.utf8), id:"42") }
        let details = try WorkAPI.counts(payload(#"{"data":{"aweme_detail":{"aweme_id":"42","statistics":{"play_count":"1234567","digg_count":0,"share_count":-1}}}}"#))
        precondition(details == ["play":1234567,"digg":0])
        let multi = try WorkAPI.counts(payload(#"{"code":200,"data":{"statistics_list":[{"aweme_id":"77","play_count":9},{"aweme_id":42,"play_count":123}]}}"#))
        precondition(multi["play"] == 123)
        let videos = try WorkAPI.videos(payload(#"{"code":0,"data":{"id":"42","video_list":[{"level":"高清","url":"https://example.com/1.mp4"},{"level":"标清","url":"https://example.com/2.mp4"}]}}"#))
        precondition(videos.count == 2 && videos[0].level == "高清")
        let single = try WorkAPI.videos(payload(#"{"data":{"item_id":42,"video_url":"https://example.com/a.mp4"}}"#))
        precondition(single.count == 1)
        for invalid in [
            #"{"data":{"id":"77","video_url":"https://example.com/wrong.mp4"}}"#,
            #"{"data":{"video_url":"https://example.com/missing.mp4"}}"#,
            #"{"data":[{"play_count":999}]}"#,
            #"{"data":[{"id":77},{"aweme_id":"88"}]}"#,
            #"{"data":{"aweme_id":"42","item_id":"77"}}"#,
            #"{"data":{"aweme_id":"42","statistics":{"aweme_id":"77","play_count":1}}}"#
        ] { precondition((try? payload(invalid)) == nil) }
        precondition((try? payload(#"{"code":500,"data":{}}"#)) == nil)
        precondition((try? payload(#"{"data":{"aweme_id":"99"}}"#)) == nil)
        precondition((try? WorkAPI.videos(["url":"file:///tmp/a"])) == nil)
        print("Work API checks passed")
        try await checkStatistics()
    }

    @MainActor private static func checkStatistics() async throws {
        // Reconstructed fixtures from device observations, not raw provider responses.
        let id = "7725045107292532453", second = "7722057894321092581"
        let bytes = Data(#"{"code":200,"data":{"status_code":0,"statistics_list":[{"aweme_id":"7725045107292532453","share_count":399,"digg_count":432048,"collect_count":5460,"comment_count":6891,"play_count":6491023,"download_count":18}]}}"#.utf8)
        let endpoint = try WorkAPI.tikURL(id: id)
        precondition(endpoint.query == "aweme_ids=" + id)
        precondition((try? WorkAPI.tikURL(id: id + "&x=1")) == nil)
        let multi = Data(#"{"data":{"statistics_list":[{"aweme_id":"7722057894321092581","share_count":399},{"aweme_id":7725045107292532453,"statistics":{"aweme_id":"7725045107292532453","share_count":74000},"private":"not-for-trace"}]}}"#.utf8)
        var trace: [String] = []
        let row = try WorkAPI.payload(multi, id: id) { trace.append($0) }
        let exact = try WorkAPI.counts(row, canonicalOnly: true)
        precondition(exact == ["share":74000])
        precondition(trace.contains { $0.contains("匹配行 1") && $0.contains(id) })
        precondition(trace.contains { $0.contains("share_count=74000") })
        precondition(!trace.joined().contains("not-for-trace"))
        for bad in [
            #"{"aweme_id":"99","data":{"aweme_id":"7725045107292532453","share_count":399}}"#,
            #"{"data":[{"aweme_id":"7725045107292532453","share_count":399},{"aweme_id":"7725045107292532453","share_count":74000}]}"#,
            #"{"data":{"aweme_id":"7725045107292532453","statistics":{"aweme_id":"7722057894321092581","share_count":399}}}"#,
            #"{"data":{"aweme_id":"7725045107292532453","share_count":74000,"statistics":{"share_count":399}}}"#,
            #"{"data":{"aweme_id":"7725045107292532453","share_count":false,"share":399}}"#
        ] {
            precondition((try? WorkAPI.counts(WorkAPI.payload(Data(bad.utf8), id: id))) == nil)
        }
        let local = ["share":74000, "digg":431000, "collect":5460, "comment":6891, "play":0]
        let parsed = try WorkAPI.counts(WorkAPI.payload(bytes, id: id), canonicalOnly: true)
        precondition(parsed["share"] == 399)
        let result = WorkResult(counts: parsed, origin: "TikHub", requestedID: id)
        func fields(_ values: [String:Int], _ source: WorkResult) -> [String:String] {
            Dictionary(uniqueKeysWithValues: WorkAPI.report(current: values, result: source).metrics)
        }
        let first = fields(local, result)
        precondition(first["分享量"] == "74000" && first["点赞量"] == "431000")
        precondition(first["播放量"] == "6491023" && first["下载量"] == "18")
        precondition(WorkAPI.report(current: local, result: result).notes.contains { $0.contains("分享量") && $0.contains("不一致") })
        precondition((try? WorkAPI.payload(bytes, id: second)) == nil)
        let zero = Data(#"{"data":{"aweme_id":7722057894321092581,"play_count":0,"share_count":-1,"download_count":false}}"#.utf8)
        let validZero = try WorkAPI.counts(WorkAPI.payload(zero, id: second))
        precondition(validZero == ["play":0])
        precondition(fields(["play":21], WorkResult(counts: validZero, origin: "TikHub"))["播放量"] == "21")
        precondition((try? WorkAPI.counts(["share":399], canonicalOnly: true)) == nil)
        let mismatch = Data(#"{"data":{"aweme_id":"99","statistics_list":[{"aweme_id":"7725045107292532453","share_count":399}]}}"#.utf8)
        precondition((try? WorkAPI.payload(mismatch, id: id)) == nil)
        precondition(fields([:], WorkResult(counts: validZero, origin: "自定义接口"))["播放量"] == "0")
        let current = ["digg":1629606, "share":122264, "comment":9001, "collect":46815, "play":0]
        let failed = WorkResult(message: "HTTP 503", origin: "TikHub", requestedID: second)
        let fallback = fields(current, failed)
        precondition(fallback["播放量"] == "未提供" && fallback["分享量"] == "122264")
        precondition(fields(["share":0], result)["分享量"] == "0")
        precondition(fields([:], result)["分享量"] == "399")
        for status in [401, 429, 503] {
            precondition((try? WorkAPI.validate(status: status)) == nil)
        }
        try WorkAPI.validate(status: 200)
        let key = WorkCache.Key(generation: 0, id: id, kind: "TikHub", configuration: 1)
        let other = WorkCache.Key(generation: 0, id: id, kind: "自定义接口", configuration: 1)
        let initial = await WorkCache.get(key, refresh: false) { result }
        let cached = await WorkCache.get(key, refresh: false) { fatalError("expected hit") }
        precondition(!initial.cached && cached.cached && fields(["share":390], cached)["分享量"] == "390")
        let secondKey = WorkCache.Key(generation: 0, id: second, kind: "TikHub", configuration: 1)
        let mixed = await WorkCache.get(secondKey, refresh: false) { result }
        precondition(mixed.counts.isEmpty && mixed.message != nil)
        let secondResult = await WorkCache.get(secondKey, refresh: false) { failed }
        precondition(!secondResult.cached && secondResult.counts.isEmpty)
        let separate = await WorkCache.get(other, refresh: false) { WorkResult(counts: ["play":17], requestedID: id) }
        precondition(!separate.cached && separate.counts["play"] == 17)
        let fresh = await WorkCache.get(key, refresh: true) { WorkResult(counts: ["play":15], requestedID: id) }
        precondition(fresh.refreshed && !fresh.cached && fresh.counts["play"] == 15)
        _ = await WorkCache.get(key, refresh: true) { WorkResult(message: "HTTP 503", requestedID: id) }
        let afterFailure = await WorkCache.get(key, refresh: false) { result }
        precondition(!afterFailure.cached && afterFailure.counts["play"] == 6491023)
        print("Work sources, missing values and refresh checks passed")
    }
}
