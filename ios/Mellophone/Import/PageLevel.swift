import Foundation

/// A photo of the page made level (#106).
///
/// A photo is seldom level, and a part whose staves slope across the card is
/// hard to read and looks broken. Once each staff's lie is known, the picture
/// is moved up or down, column by column, until every staff's middle line is
/// level: by exactly its own slope at the staff, and by a blend of its
/// neighbours' in between, so nothing tears and a title between two staves
/// goes with them. Only up and down: a note's x is what the reader said it
/// was. A straight line per staff is what is measured, so a page that curls
/// stays curled, and stems keep the lean the camera gave them.
///
/// The website's `levelPlan`, `levelShift` and `levelPixels` in `index.html`
/// are this arithmetic. Change one and change the other.
enum PageLevel {
    /// One staff in the picture's own rows and columns.
    private struct Staff {
        /// The row its middle line is on at `xc`, which is where it stays.
        var c: Double
        /// Rows down for every column to the right.
        var slope: Double
        var xc: Double
        var x0: Double
        var x1: Double
        var h: Double
    }

    /// Where a staff's middle ends up (`c`) and how far down the picture it
    /// is found at one column (`d`).
    private struct Anchor {
        var c: Double
        var d: Double
    }

    /// The staves that say how they lie, top to bottom, with staves side by
    /// side at one height as one row: a column takes the one it is in, or
    /// the nearest.
    private static func rows(_ staves: [PageReading.StaffBox], width: Double, height: Double) -> [[Staff]] {
        let measured: [Staff] = staves.compactMap { box in
            guard let tilt = box.tilt, box.w > 0 else { return nil }
            return Staff(c: box.cy * height, slope: tilt * height / (box.w * width), xc: box.cx * width,
                         x0: (box.cx - box.w / 2) * width, x1: (box.cx + box.w / 2) * width, h: box.h * height)
        }.sorted { $0.c < $1.c }
        var rows: [[Staff]] = []
        for staff in measured {
            if let first = rows.last?.first, staff.c - first.c < 1.5 * max(staff.h, first.h) {
                rows[rows.count - 1].append(staff)
            } else {
                rows.append([staff])
            }
        }
        return rows
    }

    private static func anchors(_ rows: [[Staff]], at x: Double) -> [Anchor] {
        rows.map { row in
            var best = row[0], gap = Double.infinity
            for staff in row {
                let away = x < staff.x0 ? staff.x0 - x : x > staff.x1 ? x - staff.x1 : 0
                if away < gap { gap = away; best = staff }
            }
            return Anchor(c: best.c, d: best.slope * (x - best.xc))
        }
    }

    /// How far down the old picture the levelled picture's row `y` is found.
    private static func shift(_ anchors: [Anchor], _ y: Double) -> Double {
        guard let first = anchors.first, let last = anchors.last else { return 0 }
        if y <= first.c { return first.d }
        if y >= last.c { return last.d }
        var i = 0
        while anchors[i + 1].c < y { i += 1 }
        let a = anchors[i], b = anchors[i + 1]
        return a.d + (b.d - a.d) * (y - a.c) / (b.c - a.c)
    }

    /// The picture made level: four bytes a pixel, top row first, as it came
    /// in. What falls off the top or bottom is paper. Nil where no staff
    /// says how it lies, or the picture is not the size it says it is.
    static func pixels(_ rgbx: Data, width: Int, height: Int, staves: [PageReading.StaffBox]) -> Data? {
        guard width > 0, height > 0, rgbx.count == width * height * 4 else { return nil }
        let rows = rows(staves, width: Double(width), height: Double(height))
        guard !rows.isEmpty else { return nil }
        var out = Data(repeating: 255, count: rgbx.count)
        rgbx.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            out.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
                guard let from = source.bindMemory(to: UInt8.self).baseAddress,
                      let to = target.bindMemory(to: UInt8.self).baseAddress else { return }
                let stride = width * 4
                for x in 0..<width {
                    let anchors = anchors(rows, at: Double(x))
                    for y in 0..<height {
                        let row = Double(y) + shift(anchors, Double(y))
                        let above = Int(row.rounded(.down))
                        let part = row - Double(above)
                        if above < 0 || above > height - 1 || (above == height - 1 && part > 0) { continue }
                        let p = above * stride + x * 4
                        let q = part > 0 ? p + stride : p
                        let o = y * stride + x * 4
                        for channel in 0..<3 {
                            let a = Double(from[p + channel]), b = Double(from[q + channel])
                            to[o + channel] = UInt8(min(255, max(0, (a + (b - a) * part).rounded())))
                        }
                    }
                }
            }
        }
        return out
    }

    /// Each staff's box as it lies in the levelled picture: level, where it
    /// was at its middle. A staff that did not say how it lies went along
    /// with its neighbours, by what the picture moved at its middle.
    static func boxes(_ staves: [PageReading.StaffBox], width: Int, height: Int) -> [PageReading.StaffBox] {
        let rows = rows(staves, width: Double(width), height: Double(height))
        guard !rows.isEmpty else { return staves }
        return staves.map { box in
            var level = box
            if box.tilt == nil {
                level.cy = box.cy - shift(anchors(rows, at: box.cx * Double(width)), box.cy * Double(height)) / Double(height)
            }
            level.tilt = nil
            return level
        }
    }

    /// The most rows any staff drops (or climbs, negative) across its own
    /// width, for the log.
    static func steepest(_ staves: [PageReading.StaffBox], height: Int) -> Int {
        let drops = staves.compactMap { $0.tilt.map { ($0 * Double(height)).rounded() } }
        return Int(drops.max { abs($0) < abs($1) } ?? 0)
    }
}
