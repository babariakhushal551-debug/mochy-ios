import Foundation

// Swift port of the supplied Mochy Android lyrics/SongVideoMap.kt.
struct SongVideoMap: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        let songMs: Int
        let deltaMs: Int
    }

    struct Run: Codable, Equatable, Sendable {
        let fromSongMs: Int
        let toSongMs: Int
        let deltaMs: Int
        var points: [Point] = []

        var firstDeltaMs: Int { points.first?.deltaMs ?? deltaMs }
        var lastDeltaMs: Int { points.last?.deltaMs ?? deltaMs }

        var driftRate: Double {
            guard let first = points.first, let last = points.last, points.count > 1 else { return 0 }
            return Double(last.deltaMs - first.deltaMs) / Double(max(1, last.songMs - first.songMs))
        }

        func delta(at songMs: Int) -> Int {
            guard let first = points.first, let last = points.last, points.count > 1 else { return firstDeltaMs }
            if songMs <= first.songMs {
                return first.deltaMs - rounded(driftRate * Double(min(first.songMs - songMs, 30_000)))
            }
            if songMs >= last.songMs {
                return last.deltaMs + rounded(driftRate * Double(min(songMs - last.songMs, 30_000)))
            }
            guard let index = points.firstIndex(where: { $0.songMs >= songMs }), index > 0 else { return firstDeltaMs }
            return interpolate(points[index - 1], points[index], at: songMs)
        }
    }

    let runs: [Run]

    var isShifted: Bool {
        runs.contains { run in abs(run.deltaMs) >= 250 || run.points.contains { abs($0.deltaMs) >= 250 } }
    }

    func delta(at songMs: Int) -> Int {
        guard let after = runs.firstIndex(where: { $0.toSongMs >= songMs }) else {
            return runs.last?.delta(at: songMs) ?? 0
        }
        let run = runs[after]
        guard songMs < run.fromSongMs, after > 0 else { return run.delta(at: songMs) }
        let before = runs[after - 1]
        let gap = run.fromSongMs - before.toSongMs
        let jump = run.firstDeltaMs - before.lastDeltaMs
        let expected = Double(before.lastDeltaMs) + before.driftRate * Double(gap)
        if before.points.count > 1 && run.points.count > 1 &&
            abs(Double(run.firstDeltaMs) - expected) <= 450 && abs(jump) * 4 <= gap {
            let left = Point(songMs: before.toSongMs, deltaMs: before.lastDeltaMs)
            let right = Point(songMs: run.fromSongMs, deltaMs: run.firstDeltaMs)
            return interpolate(left, right, at: songMs)
        }
        return (songMs - before.toSongMs < run.fromSongMs - songMs ? before : run).delta(at: songMs)
    }

    func videoMs(at songMs: Int) -> Int { songMs + delta(at: songMs) }
}

private func interpolate(_ left: SongVideoMap.Point, _ right: SongVideoMap.Point, at time: Int) -> Int {
    guard right.songMs > left.songMs else { return right.deltaMs }
    let fraction = min(1, max(0, Double(time - left.songMs) / Double(right.songMs - left.songMs)))
    return left.deltaMs + rounded(Double(right.deltaMs - left.deltaMs) * fraction)
}

private func rounded(_ value: Double) -> Int { Int(floor(value + 0.5)) }
