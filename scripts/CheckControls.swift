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
        let id = "9007199254740993001", second = "9007199254740993002"
        let bytes = Data(#"{"code":200,"data":{"status_code":0,"statistics_list":[{"aweme_id":"9007199254740993001","share_count":87,"digg_count":345,"collect_count":23,"comment_count":44,"play_count":123456,"download_count":18}]}}"#.utf8)
        let endpoint = try WorkAPI.tikURL(id: id)
        precondition(endpoint.query == "aweme_ids=" + id)
        precondition((try? WorkAPI.tikURL(id: id + "&x=1")) == nil)
        let multi = Data(#"{"data":{"statistics_list":[{"aweme_id":"9007199254740993002","share_count":87},{"aweme_id":9007199254740993001,"statistics":{"aweme_id":"9007199254740993001","share_count":12345}}]}}"#.utf8)
        let row = try WorkAPI.payload(multi, id: id)
        let exact = try WorkAPI.counts(row, canonicalOnly: true)
        precondition(exact == ["share":12345])
        for bad in [
            #"{"data":{"aweme_id":"9007199254740993001","statistics_list":[null],"share_count":87}}"#,
            #"{"data":{"aweme_id":"9007199254740993001","statistics":true,"share_count":87}}"#,
            #"{"aweme_id":"99","data":{"aweme_id":"9007199254740993001","share_count":87}}"#,
            #"{"data":[{"aweme_id":"9007199254740993001","share_count":87},{"aweme_id":"9007199254740993001","share_count":12345}]}"#,
            #"{"data":{"aweme_id":"9007199254740993001","statistics":{"aweme_id":"9007199254740993002","share_count":87}}}"#,
            #"{"data":{"aweme_id":"9007199254740993001","share_count":12345,"statistics":{"share_count":87}}}"#,
            #"{"data":{"aweme_id":"9007199254740993001","share_count":false,"share":87}}"#
        ] {
            precondition((try? WorkAPI.counts(WorkAPI.payload(Data(bad.utf8), id: id))) == nil)
        }
        let parsed = try WorkAPI.counts(WorkAPI.payload(bytes, id: id), canonicalOnly: true)
        precondition(parsed["share"] == 87)
        let result = WorkResult(counts: parsed, origin: "TikHub", requestedID: id)
        precondition((try? WorkAPI.payload(bytes, id: second)) == nil)
        let zero = Data(#"{"data":{"aweme_id":9007199254740993002,"play_count":0,"share_count":-1,"download_count":false}}"#.utf8)
        let validZero = try WorkAPI.counts(WorkAPI.payload(zero, id: second))
        precondition(validZero == ["play":0])
        precondition((try? WorkAPI.counts(["share":87], canonicalOnly: true)) == nil)
        let mismatch = Data(#"{"data":{"aweme_id":"99","statistics_list":[{"aweme_id":"9007199254740993001","share_count":87}]}}"#.utf8)
        precondition((try? WorkAPI.payload(mismatch, id: id)) == nil)
        let failed = WorkResult(message: "HTTP 503", origin: "TikHub", requestedID: second)
        for status in [401, 429, 503] {
            precondition((try? WorkAPI.validate(status: status)) == nil)
        }
        try WorkAPI.validate(status: 200)
        let key = WorkCache.Key(generation: 0, id: id, kind: "TikHub", configuration: 1)
        let other = WorkCache.Key(generation: 0, id: id, kind: "自定义接口", configuration: 1)
        let initial = await WorkCache.get(key, refresh: false) { result }
        let cached = await WorkCache.get(key, refresh: false) { fatalError("expected hit") }
        precondition(!initial.cached && cached.cached && cached.counts == parsed)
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
        precondition(!afterFailure.cached && afterFailure.counts["play"] == 123456)
        // Resolve the superseded request last, after the refresh has populated the cache.
        let raceKey = WorkCache.Key(generation: 1, id: id, kind: "TikHub", configuration: 1)
        var release: CheckedContinuation<Void, Never>? = nil
        let slow = Task { @MainActor in
            await WorkCache.get(raceKey, refresh: false) {
                await withCheckedContinuation { release = $0 }
                return result
            }
        }
        while release == nil { await Task.yield() }
        let updated = await WorkCache.get(raceKey, refresh: true) { WorkResult(counts: ["play":9], requestedID: id) }
        release?.resume()
        let obsolete = await slow.value
        let winner = await WorkCache.get(raceKey, refresh: false) { fatalError("lost refresh") }
        precondition(obsolete.counts.isEmpty && winner.cached && winner.counts == updated.counts)
        print("Work sources, missing values and refresh checks passed")
    }
}
