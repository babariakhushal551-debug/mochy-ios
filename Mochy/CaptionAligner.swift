import Foundation

// Swift port of the timed text matching and drift fitting in Android's lyrics/CaptionAligner.kt.
enum CaptionAligner {
    struct Cue: Sendable {
        let startMs: Int
        let endMs: Int
        let text: String
    }

    struct Alignment: Sendable {
        let map: SongVideoMap
        let matchedLines: Int
    }

    private struct Anchor {
        let lyricMs: Int
        let videoMs: Int
        let score: Double
        var deltaMs: Int { videoMs - lyricMs }
    }

    private struct Node {
        let line: Int
        let position: Int
        let anchor: Anchor
    }

    static func align(lyrics: Lyrics, cues: [Cue]) -> Alignment? {
        var letters: [UInt32] = []
        var times: [Int] = []
        for cue in cues.prefix(5_000) {
            let words = normalized(cue.text)
            guard !words.isEmpty else { continue }
            let perLetter = min(max(0, cue.endMs - cue.startMs) / words.count, 250)
            letters.append(contentsOf: words)
            times.append(contentsOf: words.indices.map { cue.startMs + $0 * perLetter })
            if letters.count >= 100_000 { break }
        }
        guard letters.count >= 20 else { return nil }
        let gram = letters.filter(isCJK).count * 10 >= letters.count * 4 ? 2 : 3
        var index: [[UInt32]: [Int]] = [:]
        for start in 0...(letters.count - gram) {
            let key = Array(letters[start..<(start + gram)])
            if index[key, default: []].count <= 60 { index[key, default: []].append(start) }
        }
        index = index.filter { $0.value.count <= 60 }
        var nodes: [Node] = []
        var usable = 0
        for (position, line) in lyrics.lines.prefix(1_000).enumerated() where !line.background {
            let text = normalized(line.text)
            guard text.count >= gram + 2, text.count <= 2_000,
                  line.seconds.isFinite, (0...86_400).contains(line.seconds) else { continue }
            usable += 1
            let lyricMs = Int(line.seconds * 1_000)
            for (start, score) in candidates(text, gram: gram, index: index) {
                let videoMs = times[min(times.count - 1, max(0, start))]
                let anchor = Anchor(lyricMs: lyricMs, videoMs: videoMs, score: score)
                nodes.append(Node(line: position, position: start, anchor: anchor))
            }
        }
        let anchors = dropOutliers(bestPath(nodes).map(\.anchor))
        guard anchors.count >= 3, Double(anchors.count) >= Double(usable) * 0.3 else { return nil }
        let runs = runs(from: anchors)
        guard !runs.isEmpty else { return nil }
        return Alignment(map: SongVideoMap(runs: runs), matchedLines: anchors.count)
    }

    // Android assigns each translated cue to the sung line with the longest overlap.
    static func assignCues(lyrics: Lyrics, map: SongVideoMap, cues: [Cue]) -> [String?] {
        var next: Int?
        var windows = [(start: Int, end: Int)?](repeating: nil, count: lyrics.lines.count)
        for index in lyrics.lines.indices.reversed() {
            let line = lyrics.lines[index]
            guard !line.background else { continue }
            let start = Int(min(86_400, max(0, line.seconds)) * 1_000)
            if !line.text.isEmpty {
                let end = next ?? line.words.last?.end.map { Int(min(86_400, max(0, $0)) * 1_000) } ?? (start + 6_000)
                windows[index] = (map.videoMs(at: start), map.videoMs(at: max(start + 1, end)))
            }
            next = start
        }
        var assigned = [String?](repeating: nil, count: windows.count)
        for cue in cues.prefix(5_000) {
            var bestLine: Int?
            var bestOverlap = 0
            for (index, item) in windows.enumerated() {
                guard let item else { continue }
                let overlap = min(cue.endMs, item.end) - max(cue.startMs, item.start)
                if overlap > bestOverlap { bestOverlap = overlap; bestLine = index }
            }
            let length = max(1, cue.endMs - cue.startMs)
            guard let bestLine, bestOverlap >= 400 || bestOverlap * 3 >= length else { continue }
            if let previous = assigned[bestLine] { assigned[bestLine] = previous + " " + cue.text }
            else { assigned[bestLine] = cue.text }
        }
        return assigned
    }

    private static func normalized(_ text: String) -> [UInt32] {
        text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars.compactMap { value in
            guard CharacterSet.alphanumerics.contains(value) else { return nil }
            return (0x30A1...0x30F6).contains(value.value) ? value.value - 0x60 : value.value
        }
    }

    private static func isCJK(_ char: UInt32) -> Bool {
        (0x3040...0x30FF).contains(char) || (0x4E00...0x9FFF).contains(char) || (0xAC00...0xD7AF).contains(char)
    }

    private static func candidates(_ line: [UInt32], gram: Int, index: [[UInt32]: [Int]]) -> [(Int, Double)] {
        let count = line.count - gram + 1
        let bucket = max(4, line.count / 4)
        var votes: [Int: Int] = [:]
        var starts: [Int: [Int]] = [:]
        for letter in 0..<count {
            guard let positions = index[Array(line[letter..<(letter + gram)])] else { continue }
            var seen = Set<Int>()
            for position in positions {
                let start = position - letter
                let center = (start >= 0 ? start : start - bucket + 1) / bucket
                for nearby in (center - 1)...(center + 1) where seen.insert(nearby).inserted {
                    votes[nearby, default: 0] += 1
                }
                starts[center, default: []].append(start)
            }
        }
        var picked: [(Int, Double)] = []
        var taken: [Int] = []
        for (bucket, votes) in votes.sorted(by: { lhs, rhs in lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value }) {
            let score = Double(votes) / Double(count)
            guard score >= 0.34, picked.count < 4 else { break }
            guard !taken.contains(where: { abs($0 - bucket) <= 2 }) else { continue }
            let near = ((bucket - 1)...(bucket + 1)).flatMap { starts[$0] ?? [] }
            guard !near.isEmpty else { continue }
            taken.append(bucket)
            picked.append((median(near), min(1, score)))
        }
        return picked
    }

    private static func bestPath(_ input: [Node]) -> [Node] {
        let nodes = input.sorted { $0.line == $1.line ? $0.position < $1.position : $0.line < $1.line }
        guard !nodes.isEmpty else { return [] }
        var total = nodes.map { $0.anchor.score }
        var previous = [Int?](repeating: nil, count: nodes.count)
        for i in nodes.indices {
            let node = nodes[i]
            for j in 0..<i {
                let before = nodes[j]
                guard before.line < node.line, before.position < node.position, before.anchor.videoMs <= node.anchor.videoMs else { continue }
                let jump = abs(node.anchor.deltaMs - before.anchor.deltaMs)
                let candidate = total[j] - min(Double(jump) / 1_000 * 0.25, 0.8) + node.anchor.score
                if candidate > total[i] {
                    total[i] = candidate
                    previous[i] = j
                }
            }
        }
        var at = total.indices.max { total[$0] < total[$1] }
        var path: [Node] = []
        while let index = at {
            path.append(nodes[index])
            at = previous[index]
        }
        return Array(path.reversed())
    }

    private static func dropOutliers(_ anchors: [Anchor]) -> [Anchor] {
        anchors.enumerated().compactMap { index, anchor in
            if anchor.score >= 0.75 { return anchor }
            let neighbours = (max(0, index - 2)...min(anchors.count - 1, index + 2))
                .filter { $0 != index }.map { anchors[$0].deltaMs }
            return neighbours.count < 2 || abs(anchor.deltaMs - median(neighbours)) <= 2_000 ? anchor : nil
        }
    }

    private static func runs(from anchors: [Anchor]) -> [SongVideoMap.Run] {
        var groups: [[Anchor]] = []
        for anchor in anchors {
            if let current = groups.last, abs(anchor.deltaMs - median(current.suffix(3).map(\.deltaMs))) <= 700 {
                groups[groups.count - 1].append(anchor)
            } else { groups.append([anchor]) }
        }
        return groups.filter { $0.count >= 2 }.map { group in
            let points = group.indices.map { index in
                SongVideoMap.Point(songMs: group[index].lyricMs, deltaMs: smooth(group, index: index))
            }
            return SongVideoMap.Run(fromSongMs: group[0].lyricMs, toSongMs: group[group.count - 1].lyricMs,
                                    deltaMs: median(group.map(\.deltaMs)), points: points)
        }
    }

    private static func smooth(_ group: [Anchor], index: Int) -> Int {
        let window = Array(group[max(0, index - 3)..<min(group.count, index + 4)])
        guard window.count >= 3 else { return median(window.map(\.deltaMs)) }
        let first = fit(window)
        let kept = window.filter { abs($0.deltaMs - first($0.lyricMs)) <= 300 }
        return fit(kept.count >= 3 ? kept : window)(group[index].lyricMs)
    }

    private static func fit(_ anchors: [Anchor]) -> (Int) -> Int {
        let meanX = anchors.reduce(0.0) { $0 + Double($1.lyricMs) } / Double(anchors.count)
        let meanY = anchors.reduce(0.0) { $0 + Double($1.deltaMs) } / Double(anchors.count)
        var top = 0.0
        var bottom = 0.0
        for anchor in anchors {
            let x = Double(anchor.lyricMs) - meanX
            top += x * (Double(anchor.deltaMs) - meanY)
            bottom += x * x
        }
        let slope = bottom > 0 ? min(0.1, max(-0.1, top / bottom)) : 0
        return { Int(meanY - slope * meanX + slope * Double($0)) }
    }

    private static func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }
}
