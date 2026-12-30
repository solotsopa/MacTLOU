// SPDX-License-Identifier: GPL-2.0-or-later
//
// A seeded Mersenne Twister, so that the wear of the drawn buttons is the same on every Mac.
struct SeededRandom {
    private var mt = [UInt32](repeating: 0, count: 624)
    private var index = 624

    init(_ seed: UInt32) {
        mt[0] = 19_650_218
        for i in 1..<624 { mt[i] = 1_812_433_253 &* (mt[i - 1] ^ mt[i - 1] >> 30) &+ UInt32(i) }
        var i = 1
        for _ in 0..<624 {
            mt[i] = (mt[i] ^ (mt[i - 1] ^ mt[i - 1] >> 30) &* 1_664_525) &+ seed
            i += 1
            if i >= 624 { mt[0] = mt[623]; i = 1 }
        }
        for _ in 0..<623 {
            mt[i] = (mt[i] ^ (mt[i - 1] ^ mt[i - 1] >> 30) &* 1_566_083_941) &- UInt32(i)
            i += 1
            if i >= 624 { mt[0] = mt[623]; i = 1 }
        }
        mt[0] = 0x8000_0000
    }

    private mutating func next() -> UInt32 {
        if index == 624 {
            for k in 0..<624 {
                let y = mt[k] & 0x8000_0000 | mt[(k + 1) % 624] & 0x7fff_ffff
                mt[k] = mt[(k + 397) % 624] ^ y >> 1 ^ (y & 1 == 0 ? 0 : 0x9908_b0df)
            }
            index = 0
        }
        var y = mt[index]
        index += 1
        y ^= y >> 11
        y ^= y << 7 & 0x9d2c_5680
        y ^= y << 15 & 0xefc6_0000
        return y ^ y >> 18
    }

    /// 0 up to but not including 1.
    mutating func unit() -> Double {
        let a = next() >> 5, b = next() >> 6
        return (Double(a) * 67_108_864 + Double(b)) / 9_007_199_254_740_992
    }

    /// 0 up to but not including n.
    mutating func below(_ n: Int) -> Int {
        let bits = Int.bitWidth - n.leadingZeroBitCount
        while true {
            let r = Int(next() >> UInt32(32 - bits))
            if r < n { return r }
        }
    }
}

/// Smooth noise between 0 and 1 over a grid of random values.
struct Noise {
    private let cell: Int
    private let grid: [[Double]]

    init(cell: Int, columns: Int, rows: Int, _ random: inout SeededRandom) {
        self.cell = cell
        var g: [[Double]] = []
        for _ in 0..<rows { g.append((0..<columns).map { _ in random.unit() }) }
        grid = g
    }

    func callAsFunction(_ x: Int, _ y: Int) -> Double {
        let i = x / cell, j = y / cell, u = Double(x % cell) / Double(cell), v = Double(y % cell) / Double(cell)
        let top = grid[j][i] * (1 - u) + grid[j][i + 1] * u
        let bottom = grid[j + 1][i] * (1 - u) + grid[j + 1][i + 1] * u
        return top * (1 - v) + bottom * v
    }
}

func roundEven(_ v: Double) -> Int { Int(v.rounded(.toNearestOrEven)) }
