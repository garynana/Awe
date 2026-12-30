// SPDX-License-Identifier: GPL-3.0-only
// Run the embedded production parser and post mapper without any network calls.
const assert = require("node:assert/strict");
const path = require("node:path");
const fs = require("node:fs");
const bridge = fs.readFileSync(path.join(__dirname, "../Packages/AweCore/Sources/AweCore/Bridge/DouyinBridge.swift"), "utf8");
const start = bridge.indexOf("const parse = t =>", bridge.indexOf('static let requestJS = #"""'));
const end = bridge.indexOf('"""#', start);
assert(start > 0 && end > start);
const {parse, mapA} = new Function(bridge.slice(start, end) + "\nreturn {parse, mapA};")();
const first = "9007199254740993001", second = "9007199254740993002";
for (const [id, shares] of [[first, 12345], [second, 67]]) {
    for (const value of [id, JSON.stringify(id)]) {
        const caption = JSON.stringify('text "aweme_id":' + id + ',');
        const raw = '{"aweme_id":' + value + ',"desc":' + caption +
            ',"statistics":{"aweme_id":' + id + ',"share_count":' + shares + ',"play_count":0}}';
        const work = mapA(parse(raw));
        assert.equal(work.id, id);
        assert.equal(work.desc, JSON.parse(caption));
        assert.equal(work.stats.share, shares);
        assert.equal(work.stats.play, null);
        assert(!work.stats.missing.includes("share"));
    }
}
const conflict = '{"aweme_id":' + first + ',"statistics":{"aweme_id":' + second + ',"share_count":87}}';
assert(mapA(parse(conflict)).stats.missing.includes("share"));
for (const count of [-1, false, null, "87x", 1.5, true, undefined]) {
    assert(mapA({aweme_id:first,statistics:{share_count:count}}).stats.missing.includes("share"));
}
const valid = mapA({aweme_id:first,statistics:{share_count:0,play_count:"123456"}}).stats;
assert(!valid.missing.includes("share"));
assert.equal(valid.play, 123456);
console.log("Work bridge ID and statistics checks passed");
