import Foundation

/// A gray picture: 0 is black, 255 is white, row 0 is the top.
struct GrayImage {
    let width: Int
    let height: Int
    var pixels: [UInt8]
}

/// Turns a phone photo of a page into the clean scan the picture reader reads
/// (#98).
///
/// `PixelStaffFinder` finds a staff line as one unbroken run of ink along a
/// pixel row for a fifth of the page. A line three pixels thick on a page
/// turned a third of a degree has left its row before it has gone that far,
/// so a photo, which is turned, keystoned, curled and lit from one side,
/// fails in the first row and reads as "no staff". Nothing in the reader is
/// changed for it. The photo is changed instead, once, when it is brought in:
///
/// 1. `evenLight`: the paper's brightness is measured tile by tile and
///    divided out, so a shadow across the page is white paper again, and the
///    ink level is put where the reader's fixed threshold expects it.
/// 2. `followStaves`: the staff lines are found a narrow strip at a time,
///    where a turned line is still nearly level, and joined into staves.
/// 3. `resample`: the page is drawn again with the staff as its own ruler.
///    Along a staff, distance is counted in that staff's spaces from its left
///    end; across the page, in spaces from staff to staff. Drawn on that grid
///    every line is level, every staff is the same size and what was upright
///    on the paper is upright again, whatever turned, tilted or curled it.
///
/// The page's edges are never looked for. A student fills the picture with
/// the music and the edges are often out of frame; the staff lines never are.
///
/// Our own arithmetic, the same on the website (`flattenPhoto` in
/// `index.html`) and held to this file by `scripts/check-score.js`: doubles,
/// the four operations and square roots only, in the same order, so both
/// give the same pixels. Change one and change the other.
enum PhotoFlattener {

    struct Flattened {
        let image: GrayImage
        /// Pixels to a staff space in `image`. Nil when no staff was followed.
        let space: Double?
        let staves: Int
        /// False when the picture was level and evenly lit already and is
        /// handed back as it came.
        let changed: Bool
    }

    /// The reader's ink threshold (`InkBitmap.render`). The lighting step
    /// puts the photo's own ink level here.
    static let inkLevel = 160

    // MARK: - Measured numbers

    /// Where between a photo's black and its paper the ink level is put
    /// while the staves are being FOUND. Generous, so a faint line is still
    /// a line; every stroke comes out fat at this level, which the follower
    /// does not mind and the reader does, so the page that is kept gets its
    /// own level from `lineLevel`.
    static let inkShare = 0.6
    /// How thick a staff line should come out, in staff spaces. Engraving
    /// fonts draw it between 0.10 and 0.13 of a space, and our own charts at
    /// 300 ppi, which the reader was measured on, threshold to 0.13.
    static let lineThickness = 0.125
    /// A phone's main camera: 26 mm on a 36 mm frame.
    static let usualFocal = 0.72
    /// How hard a pixel is pushed from the average around it while the
    /// staves are being found, and how far "around" reaches, as a share of
    /// the photo's long side (5 pixels of a 12 megapixel photo, a fifth of
    /// a staff space). With no push a hand held shot of our sample chart
    /// had 2 of its 3 staves followed; at 1.5 all three.
    static let findSharpen = 1.5
    static let findReach = 800
    /// How far from the ink level to the paper everything is called paper.
    static let paperShare = 0.75
    /// Pixels to a staff space on the page that is kept.
    static let pageSpace = 24.0
    /// A picture that came level and evenly lit is left alone if its staff
    /// spaces are at least this many pixels: a clean scan, a screenshot.
    static let coarsestSpace = 16.0
    /// The paper kept around the staves, in staff spaces. Above is the tempo
    /// mark and the highest ledger lines; the title is not read and is cut.
    static let sideMargin = 3.0, topMargin = 10.0, bottomMargin = 7.0

    // MARK: - The whole job

    /// `focal` is the lens's focal length as a share of the photo's long
    /// side, when the photo says (its 35 mm equivalent over 36). Without it
    /// a phone's main camera is assumed.
    @_optimize(speed) static func flatten(_ photo: GrayImage, focal: Double? = nil) -> Flattened {
        let lit = evenLight(photo)
        func asItCame(_ why: String) -> Flattened {
            Log.score.error("[PHOTO] \(why, privacy: .public) in a \(photo.width, privacy: .public) x \(photo.height, privacy: .public) picture, kept as it came")
            return Flattened(image: lit.even ? photo : lit.image, space: nil, staves: 0, changed: !lit.even)
        }
        guard let unit = lineAndSpace(lit.image) else { return asItCame("no staff spacing found") }
        let staves = followStaves(lit.image, line: unit.line, space: unit.space)
        guard !staves.isEmpty else { return asItCame("no staff followed (line \(unit.line), space \(unit.space))") }
        let space = median(staves.map { $0.gap(at: ($0.xa + $0.xb) / 2) })
        // A screenshot or an exported page: white paper, level lines, big
        // enough. It is a clean scan already and is not touched.
        if lit.even, space >= coarsestSpace, staves.allSatisfy({ $0.bend <= 0.75 }) {
            Log.score.info("[PHOTO] \(staves.count, privacy: .public) staves, level and evenly lit already, kept as it came")
            return Flattened(image: photo, space: space, staves: staves.count, changed: false)
        }
        guard var out = resample(lit.even ? photo : lit.soft, staves: staves, focal: focal ?? usualFocal) else {
            return asItCame("\(staves.count) staves followed but they do not make a page")
        }
        // Black and paper, on the page itself: the photo's own include the
        // desk, and a page of whole notes is so nearly all paper that the
        // darkest hundredth of it is the grey edge of a line.
        var counts = [Int](repeating: 0, count: 256)
        for v in out.image.pixels { counts[Int(v)] += 1 }
        var black = 0, sum = 0
        while black < 255, sum + counts[black] < out.image.pixels.count / 500 { sum += counts[black]; black += 1 }
        let page = (black: min(black, lit.black), white: lit.even ? 255 : ends(of: counts, pixels: out.image.pixels.count).white)
        // How soft the picture is, from how dark its staff lines get, and
        // the page sharpened by that much and no more.
        let contrast = lineContrast(out, black: page.black, white: page.white)
        let amount = sharpening(for: contrast)
        sharpen(&out.image.pixels, out.image.width, out.image.height, reach: max(2, Int(out.space / 5)), by: amount)
        // The ink level, set on the level page, from its own staff lines.
        let level = lineLevel(out, black: page.black, white: page.white)
        // Paper is made plain white from three quarters of the way up: its
        // grain is of no use to anyone and is most of the file's size.
        let table = levels(black: page.black, white: Int(level + paperShare * (Double(page.white) - level)), ink: level)
        out.image.pixels.withUnsafeMutableBufferPointer { o in
            var i = 0
            while i < o.count { o[i] = table[Int(o[i])]; i += 1 }
        }
        Log.score.info("[PHOTO] flattened \(photo.width, privacy: .public) x \(photo.height, privacy: .public) to \(out.image.width, privacy: .public) x \(out.image.height, privacy: .public): \(staves.count, privacy: .public) staves, worst bend \(staves.map(\.bend).max() ?? 0, format: .fixed(precision: 1), privacy: .public) px, \(out.space, format: .fixed(precision: 0), privacy: .public) px to a space, ink at \(Int(level), privacy: .public) between \(page.black, privacy: .public) and \(page.white, privacy: .public), width \(out.widthCorrection, format: .fixed(precision: 3), privacy: .public)")
        return Flattened(image: out.image, space: out.space, staves: staves.count, changed: true)
    }

    // MARK: - 1. Lighting

    /// The paper made white and the ink put at the reader's threshold.
    ///
    /// The paper's brightness is the 90th percentile of a tile about three
    /// staff spaces across: ink is never most of a tile that size. A median
    /// over the tile's neighbours drops a tile under a thumb or a black
    /// title, and the pixels between tile centres are interpolated, all in
    /// whole numbers so the website gets the same pixels.
    @_optimize(speed) static func evenLight(_ photo: GrayImage) -> Lit {
        let w = photo.width, h = photo.height
        guard w > 0, h > 0 else { return Lit(image: photo, soft: photo, black: 0, white: 255, even: true) }
        let tile = max(24, max(w, h) / 48)
        let gx = (w + tile - 1) / tile, gy = (h + tile - 1) / tile
        var paper = [Int](repeating: 255, count: gx * gy)
        photo.pixels.withUnsafeBufferPointer { px in
            var histogram = [Int](repeating: 0, count: 256)
            for ty in 0..<gy {
                for tx in 0..<gx {
                    for i in 0..<256 { histogram[i] = 0 }
                    let x0 = tx * tile, x1 = min(w, x0 + tile), y0 = ty * tile, y1 = min(h, y0 + tile)
                    var y = y0
                    while y < y1 {
                        var i = y * w + x0
                        let end = y * w + x1
                        while i < end { histogram[Int(px[i])] += 1; i += 1 }
                        y += 1
                    }
                    let count = (x1 - x0) * (y1 - y0)
                    let target = count - count / 10
                    var sum = 0, level = 0
                    while level < 255, sum + histogram[level] < target { sum += histogram[level]; level += 1 }
                    paper[ty * gx + tx] = max(1, level)
                }
            }
        }
        // The median of each tile and its neighbours.
        var smooth = paper
        var around = [Int](repeating: 0, count: 9)
        for ty in 0..<gy {
            for tx in 0..<gx {
                var n = 0
                for dy in -1...1 {
                    for dx in -1...1 where ty + dy >= 0 && ty + dy < gy && tx + dx >= 0 && tx + dx < gx {
                        around[n] = paper[(ty + dy) * gx + tx + dx]
                        n += 1
                    }
                }
                // Insertion sort: nine numbers at most.
                for a in 1..<max(n, 1) {
                    let v = around[a]
                    var b = a - 1
                    while b >= 0, around[b] > v { around[b + 1] = around[b]; b -= 1 }
                    around[b + 1] = v
                }
                smooth[ty * gx + tx] = around[n / 2]
            }
        }
        let darkestPaper = smooth.min() ?? 255

        // Each pixel over the paper under it, interpolated between the tile
        // centres either side.
        let two = 2 * tile
        var colIndex = [Int](repeating: 0, count: w), colPart = [Int](repeating: 0, count: w)
        for x in 0..<w {
            let n = 2 * x + 1 - tile
            var i = n >= 0 ? n / two : -1
            var part = n - i * two
            if i < 0 { i = 0; part = 0 }
            if i >= gx - 1 { i = max(0, gx - 2); part = gx > 1 ? two : 0 }
            colIndex[x] = i
            colPart[x] = part
        }
        var out = [UInt8](repeating: 255, count: w * h)
        var counts = [Int](repeating: 0, count: 256)
        photo.pixels.withUnsafeBufferPointer { px in
            out.withUnsafeMutableBufferPointer { o in
                for y in 0..<h {
                    let n = 2 * y + 1 - tile
                    var j = n >= 0 ? n / two : -1
                    var fy = n - j * two
                    if j < 0 { j = 0; fy = 0 }
                    if j >= gy - 1 { j = max(0, gy - 2); fy = gy > 1 ? two : 0 }
                    let j1 = min(gy - 1, j + 1)
                    for x in 0..<w {
                        let i = colIndex[x], fx = colPart[x], i1 = min(gx - 1, i + 1)
                        let top = smooth[j * gx + i] * (two - fx) + smooth[j * gx + i1] * fx
                        let bottom = smooth[j1 * gx + i] * (two - fx) + smooth[j1 * gx + i1] * fx
                        let under = max(1, (top * (two - fy) + bottom * fy) / (two * two))
                        let v = min(255, (Int(px[y * w + x]) * 255 + under / 2) / under)
                        o[y * w + x] = UInt8(v)
                        counts[v] += 1
                    }
                }
            }
        }
        let even = darkestPaper >= 232 && counts[0...64].reduce(0, +) >= (w * h) / 100
        guard !even else { return Lit(image: photo, soft: photo, black: 0, white: 255, even: true) }
        let soft = GrayImage(width: w, height: h, pixels: out)
        let softEnds = ends(of: counts, pixels: w * h)
        // The picture the staves are FOUND in is sharpened hard and cut at a
        // fixed share: a line only has to be there. The page that is kept
        // is made from `soft`, and sharpened by what its own lines say.
        sharpen(&out, w, h, reach: max(2, max(w, h) / findReach), by: findSharpen)
        for v in 0..<256 { counts[v] = 0 }
        for v in out { counts[Int(v)] += 1 }
        let (black, white) = ends(of: counts, pixels: w * h)
        guard white - black >= 40 else {
            return Lit(image: GrayImage(width: w, height: h, pixels: out), soft: soft, black: softEnds.black, white: softEnds.white, even: false)
        }
        let table = levels(black: black, white: white, ink: Double(black) + Double(white - black) * inkShare)
        out.withUnsafeMutableBufferPointer { o in
            var i = 0
            while i < w * h { o[i] = table[Int(o[i])]; i += 1 }
        }
        return Lit(image: GrayImage(width: w, height: h, pixels: out), soft: soft, black: softEnds.black, white: softEnds.white, even: false)
    }

    /// Black is the darkest hundredth of a picture; paper is its commonest
    /// light value.
    static func ends(of counts: [Int], pixels: Int) -> (black: Int, white: Int) {
        var black = 0, sum = 0
        while black < 255, sum + counts[black] < pixels / 100 { sum += counts[black]; black += 1 }
        var white = 255, best = -1
        for v in 130...253 {
            let c = counts[v - 2] + counts[v - 1] + counts[v] + counts[v + 1] + counts[v + 2]
            if c >= best { best = c; white = v }
        }
        if counts[255] + counts[254] >= best { white = 255 }
        return (black, white)
    }

    /// A photo with its lighting evened.
    struct Lit {
        /// Sharpened and cut at a fixed share of the way from black to
        /// paper: what the staves are found in.
        let image: GrayImage
        /// The lighting evened and nothing else: what the page is made from.
        let soft: GrayImage
        /// The darkest ink and the paper in `soft`.
        let black: Int, white: Int
        /// White paper, evenly lit, as it came: nothing was changed.
        let even: Bool
    }

    /// The page with its ink level moved: what was `cut` becomes the
    /// reader's level, so everything darker than `cut` is ink.
    static func recut(_ image: GrayImage, at cut: Int) -> GrayImage {
        guard cut != inkLevel, cut > 0, cut < 255 else { return image }
        var table = [UInt8](repeating: 0, count: 256)
        for v in 0..<256 {
            table[v] = UInt8(v < cut ? v * inkLevel / cut : inkLevel + (v - cut) * (255 - inkLevel) / (255 - cut))
        }
        var pixels = image.pixels
        pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            while i < p.count { p[i] = table[Int(p[i])]; i += 1 }
        }
        return GrayImage(width: image.width, height: image.height, pixels: pixels)
    }

    /// The table that puts `ink` at the reader's threshold: black to 0,
    /// `ink` to `inkLevel`, paper to 255, straight lines between.
    static func levels(black: Int, white: Int, ink level: Double) -> [UInt8] {
        var table = [UInt8](repeating: 0, count: 256)
        for v in 0..<256 {
            let d = Double(v)
            var mapped: Double
            if d < level {
                mapped = Double(inkLevel) * (d - Double(black)) / (level - Double(black))
                // Written so that a division by nothing (a picture with no
                // range at all) lands on a level and never in Int(), which
                // stops the app on a number that is not one.
                if !(mapped >= 0) { mapped = 0 }
                if mapped > Double(inkLevel - 1) { mapped = Double(inkLevel - 1) }
            } else {
                mapped = Double(inkLevel) + Double(255 - inkLevel) * (d - level) / (Double(white) - level)
                if !(mapped >= Double(inkLevel)) { mapped = Double(inkLevel) }
                if mapped > 255 { mapped = 255 }
            }
            table[v] = UInt8(Int(mapped))
        }
        return table
    }

    /// How far towards black the middle of a staff line gets, 0 to 1: the
    /// median over the page. A line is an eighth of a space thick, so a
    /// sharp picture takes it nearly all the way and a soft one does not.
    @_optimize(speed) static func lineContrast(_ page: Resampled, black: Int, white: Int) -> Double {
        let w = page.image.width, h = page.image.height
        guard white > black else { return 1 }
        var found: [Double] = []
        page.image.pixels.withUnsafeBufferPointer { px in
            for staff in page.lines {
                for row in staff.rows {
                    let centre = Int(row.rounded())
                    guard centre - 2 >= 0, centre + 2 < h else { continue }
                    var x = max(0, staff.x0)
                    while x <= min(w - 1, staff.x1) {
                        var darkest = 255
                        for d in -2...2 { darkest = min(darkest, Int(px[(centre + d) * w + x])) }
                        found.append(Double(white - darkest) / Double(white - black))
                        x += 3
                    }
                }
            }
        }
        guard found.count >= 50 else { return 1 }
        return median(found)
    }

    /// How hard the level page is sharpened, for how dark its staff lines
    /// get. None at all for a sharp photo: sharpening pushes a pixel away
    /// from the average around it, and beside a notehead that average is
    /// dark, so the edge of a staff line next to one was pushed to paper. A
    /// notch in the line under a hand clap's x let the paper under the x
    /// run out through it, and every clap on a sharp photo read as a half
    /// note. A soft photo needs it: with none, a photo blurred by three
    /// pixels read 1 chart of 6 right, and sharpened by its own measure, 4.
    static func sharpening(for contrast: Double) -> Double {
        contrast >= 0.9 ? 0 : min(2.5, (0.9 - contrast) * 5)
    }

    /// The ink level at which the level page's staff lines come out as thick
    /// as a staff line is.
    ///
    /// A blurred edge is where it always was only at one level, and a blurred
    /// thin line is fatter at every level above its middle. One fixed level
    /// was the first version: generous enough to keep a soft photo's stems,
    /// it drew a sharp photo's lines five pixels thick where they are three,
    /// and the hole of a whole note on a ledger line closed (measured on our
    /// hand clap chart, the last bar lost in the mildest photo). The staff
    /// lines are the one stroke on the page whose thickness is known, and
    /// after `resample` they lie along known rows, so the level is whatever
    /// makes them `lineThickness` of a space: the highest that does.
    @_optimize(speed) static func lineLevel(_ page: Resampled, black: Int, white: Int) -> Double {
        let w = page.image.width, h = page.image.height
        let range = Double(white - black)
        let low = Double(black) + 0.35 * range, high = Double(black) + 0.8 * range
        let target = max(2.0, lineThickness * page.space)
        let reach = Int(0.4 * page.space)
        // A profile down through each line, every third column of its staff.
        var profiles: [[Double]] = []
        page.image.pixels.withUnsafeBufferPointer { px in
            for staff in page.lines {
                for row in staff.rows {
                    let centre = Int(row.rounded())
                    guard centre - reach - 1 >= 0, centre + reach + 1 < h else { continue }
                    var x = max(0, staff.x0)
                    while x <= min(w - 1, staff.x1) {
                        var profile = [Double](repeating: 0, count: 2 * reach + 1)
                        for d in -reach...reach { profile[d + reach] = Double(px[(centre + d) * w + x]) }
                        profiles.append(profile)
                        x += 3
                    }
                }
            }
        }
        guard profiles.count >= 50 else { return Double(black) + inkShare * range }
        // How thick the line is at a level: the run of pixels under it
        // around the darkest pixel near the middle, its two ends taken
        // between pixels. The 40th percentile over the page, because a note
        // on the line is thick and most of a line has no note on it.
        func thickness(_ level: Double) -> Double {
            var found = [Double](repeating: 0, count: profiles.count)
            for (n, profile) in profiles.enumerated() {
                var darkest = reach
                for d in (reach - 2)...(reach + 2) where profile[d] < profile[darkest] { darkest = d }
                guard profile[darkest] < level else { continue }
                var top = darkest, bottom = darkest
                while top > 0, profile[top - 1] < level { top -= 1 }
                while bottom < 2 * reach, profile[bottom + 1] < level { bottom += 1 }
                var size = Double(bottom - top + 1)
                if top > 0 { size += (level - profile[top]) / (profile[top - 1] - profile[top]) - 0.5 } else { size += 0.5 }
                if bottom < 2 * reach { size += (level - profile[bottom]) / (profile[bottom + 1] - profile[bottom]) - 0.5 } else { size += 0.5 }
                found[n] = size
            }
            found.sort()
            return found[(found.count * 2) / 5]
        }
        var level = low
        var candidate = low
        let step = max(1.0, range / 64)
        while candidate <= high {
            if thickness(candidate) <= target { level = candidate }
            candidate += step
        }
        return level
    }

    /// Each pixel pushed away from the average of the pixels around it.
    ///
    /// A lens out of focus spreads a thin line's ink over its neighbours: the
    /// line turns gray and a small hole (the loop of a flat, the inside of a
    /// half note) fills in. One ink level for the whole page then has to
    /// choose between losing the line and closing the hole. Against the local
    /// average it does not: a gray line on white paper is darker than what is
    /// round it and goes darker, a gray hole in black ink is lighter and
    /// goes lighter.
    @_optimize(speed) static func sharpen(_ pixels: inout [UInt8], _ w: Int, _ h: Int, reach: Int, by amount: Double) {
        guard amount > 0, w > 2 * reach + 1, h > 2 * reach + 1 else { return }
        // The sum of each pixel's row neighbours, then of those down each
        // column: a box, in whole numbers.
        var across = [Int32](repeating: 0, count: w * h)
        pixels.withUnsafeBufferPointer { px in
            across.withUnsafeMutableBufferPointer { a in
                for y in 0..<h {
                    let base = y * w
                    var sum: Int32 = 0
                    for x in 0...reach { sum += Int32(px[base + x]) }
                    for x in 0..<w {
                        a[base + x] = sum
                        if x + reach + 1 < w { sum += Int32(px[base + x + reach + 1]) }
                        if x - reach >= 0 { sum -= Int32(px[base + x - reach]) }
                    }
                }
            }
        }
        var column = [Int32](repeating: 0, count: w)
        var out = pixels
        pixels.withUnsafeBufferPointer { px in
            across.withUnsafeBufferPointer { a in
                out.withUnsafeMutableBufferPointer { o in
                    for y in 0...reach { for x in 0..<w { column[x] += a[y * w + x] } }
                    for y in 0..<h {
                        let rows = min(h - 1, y + reach) - max(0, y - reach) + 1
                        for x in 0..<w {
                            let columns = min(w - 1, x + reach) - max(0, x - reach) + 1
                            let around = Double(column[x]) / Double(rows * columns)
                            let here = Double(px[y * w + x])
                            var v = here + amount * (here - around)
                            if v < 0 { v = 0 }
                            if v > 255 { v = 255 }
                            o[y * w + x] = UInt8(Int(v + 0.5))
                        }
                        if y + reach + 1 < h { for x in 0..<w { column[x] += a[(y + reach + 1) * w + x] } }
                        if y - reach >= 0 { for x in 0..<w { column[x] -= a[(y - reach) * w + x] } }
                    }
                }
            }
        }
        pixels = out
    }

    // MARK: - 2. The staff lines

    /// How thick a staff line is and how far apart two are, in pixels.
    ///
    /// Down any column that crosses a staff the runs go paper, line, paper,
    /// line, the two runs of paper the same length and the line between them
    /// thin. Those are the only runs counted. Counting every run was the
    /// first version, and the speckle that amplified noise leaves on a dark
    /// desk beside the page outvoted the music: a photo with a desk in it
    /// measured a space of 6 pixels where it was 23.
    @_optimize(speed) static func lineAndSpace(_ image: GrayImage) -> (line: Int, space: Int)? {
        let w = image.width, h = image.height
        var black = [Int](repeating: 0, count: 66), white = [Int](repeating: 0, count: 403)
        image.pixels.withUnsafeBufferPointer { px in
            var x = 0
            while x < w {
                // The two runs before this one: paper, then ink.
                var paperBefore = 0, inkBefore = 0
                var y = 0
                while y < h {
                    let ink = Int(px[y * w + x]) < inkLevel
                    var e = y
                    while e < h, (Int(px[e * w + x]) < inkLevel) == ink { e += 1 }
                    let length = e - y
                    if ink {
                        inkBefore = length
                    } else {
                        if y > 0, e < h, length >= 4, length <= 400, paperBefore > 0, inkBefore > 0, inkBefore <= 64,
                           2 * inkBefore <= length, abs(length - paperBefore) <= max(1, (3 * length) / 20) {
                            white[length] += 1
                            black[inkBefore] += 1
                        }
                        paperBefore = y > 0 && e < h ? length : 0
                    }
                    y = e
                }
                x += 3
            }
        }
        var line = 1
        for i in 1...64 where black[i] > black[line] { line = i }
        var gap = 0, best = 0
        for i in 5...400 {
            let c = white[i - 1] + white[i] + white[i + 1]
            if c > best { best = c; gap = i }
        }
        guard best >= 40 else { return nil }
        return (line, gap + line)
    }

    /// One staff, as followed across the photo.
    struct Staff {
        /// The middle line's row at a column, a cubic in `(x - mid) / half`
        /// plus what the cubic missed, strip by strip.
        var curve: [Double] = [0, 0, 0, 0]
        /// The rows between two lines at a column, a line in the same unit.
        var spacing: [Double] = [0, 0]
        var mid = 0.0, half = 1.0
        /// The columns the curve was measured between. Outside them it runs
        /// on straight: a cubic past its data goes anywhere.
        var xa = 0.0, xb = 0.0
        /// What the cubic missed at each strip it was measured on.
        var missX: [Double] = [], miss: [Double] = []
        /// Where the lines begin and end.
        var left = 0.0, right = 0.0
        /// How far the middle line strays from level across the staff, in
        /// pixels.
        var bend = 0.0

        @inline(__always) private func cubic(_ x: Double) -> Double {
            let t = (x - mid) / half
            return curve[0] + t * (curve[1] + t * (curve[2] + t * curve[3]))
        }
        @inline(__always) private func cubicSlope(_ x: Double) -> Double {
            let t = (x - mid) / half
            return (curve[1] + t * (2 * curve[2] + t * 3 * curve[3])) / half
        }
        private func missed(_ x: Double) -> Double {
            guard let first = missX.first, let last = missX.last else { return 0 }
            if x <= first { return miss[0] }
            if x >= last { return miss[miss.count - 1] }
            var i = 0
            while i + 2 < missX.count, missX[i + 1] < x { i += 1 }
            let f = (x - missX[i]) / (missX[i + 1] - missX[i])
            return miss[i] + (miss[i + 1] - miss[i]) * f
        }
        func slope(at x: Double) -> Double { cubicSlope(x < xa ? xa : (x > xb ? xb : x)) }
        func centre(at x: Double) -> Double {
            if x < xa { return cubic(xa) + missed(xa) + cubicSlope(xa) * (x - xa) }
            if x > xb { return cubic(xb) + missed(xb) + cubicSlope(xb) * (x - xb) }
            return cubic(x) + missed(x)
        }
        func gap(at x: Double) -> Double {
            let c = x < xa ? xa : (x > xb ? xb : x)
            return spacing[0] + spacing[1] * (c - mid) / half
        }
    }

    /// The staves in the photo, top first.
    ///
    /// A strip a staff space and a quarter wide is narrow enough that a line
    /// turned five degrees crosses it inside its own thickness, so within a
    /// strip the page is level and the old test works: rows mostly ink, thin,
    /// five of them evenly spaced. Strips where all five show are joined
    /// along the page into staves, each staff is fitted, and then every strip
    /// is asked again for whichever of its lines show beside the notes.
    @_optimize(speed) static func followStaves(_ image: GrayImage, line: Int, space: Int) -> [Staff] {
        let w = image.width, h = image.height
        let stripWidth = max(8, (space * 5 + 2) / 4)
        let strips = w / stripWidth
        guard strips >= 8 else { return [] }
        let spaceD = Double(space)
        let thickest = 2 * line + stripWidth / 8 + 2
        let enough = (stripWidth + 1) / 2

        // Every thin, mostly ink row group in every strip: a line, perhaps.
        var rows: [[Double]] = Array(repeating: [], count: strips)
        image.pixels.withUnsafeBufferPointer { px in
            var count = [Int](repeating: 0, count: h)
            for s in 0..<strips {
                let x0 = s * stripWidth
                for y in 0..<h {
                    var c = 0
                    var i = y * w + x0
                    let end = i + stripWidth
                    while i < end { if Int(px[i]) < inkLevel { c += 1 }; i += 1 }
                    count[y] = c
                }
                var found: [Double] = []
                var y = 0
                while y < h {
                    guard count[y] >= enough else { y += 1; continue }
                    var e = y, weight = 0, moment = 0
                    while e < h, count[e] >= enough { weight += count[e]; moment += count[e] * e; e += 1 }
                    if e - y <= thickest { found.append(Double(moment) / Double(weight)) }
                    y = e
                }
                rows[s] = found
            }
        }
        func stripX(_ s: Int) -> Double { Double(s * stripWidth) + Double(stripWidth - 1) / 2 }

        // Strips where all five lines show.
        struct Section { var strip: Int; var centre: Double; var gap: Double; var error: Double; var first: Int }
        var sections: [[Section]] = Array(repeating: [], count: strips)
        for s in 0..<strips {
            let c = rows[s]
            var found: [Section] = []
            guard c.count >= 5 else { continue }
            for i in 0..<(c.count - 4) {
                var j = i + 1
                while j < c.count {
                    let g = c[j] - c[i]
                    // A page leaning away is drawn smaller at its far end:
                    // at twenty degrees the staves of one photo measured 29
                    // pixels to a space at the near end and 19 at the far.
                    if g > 1.65 * spaceD { break }
                    if g >= 0.6 * spaceD {
                        let reach = max(1.5, 0.15 * g)
                        var lines = [c[i], c[j], 0, 0, 0]
                        var ok = true
                        for n in 2...4 {
                            // One step on from the last two found, not four
                            // steps of the first gap: on that same photo the
                            // gaps inside ONE staff ran 23, 22, 22, 21, and
                            // four of the first missed the last line by 4.
                            let want = lines[n - 1] + (lines[n - 1] - lines[n - 2])
                            var nearest = -1.0, distance = reach
                            for k in (j + 1)..<c.count where abs(c[k] - want) <= distance {
                                distance = abs(c[k] - want)
                                nearest = c[k]
                            }
                            if nearest < 0 { ok = false; break }
                            lines[n] = nearest
                        }
                        if ok {
                            let gap = (lines[4] - lines[0]) / 4
                            let centre = (lines[0] + lines[1] + lines[2] + lines[3] + lines[4]) / 5
                            var error = 0.0
                            for n in 0..<5 { error = max(error, abs(lines[n] - (centre + Double(n - 2) * gap))) }
                            if error <= max(1.2, 0.08 * gap) {
                                found.append(Section(strip: s, centre: centre, gap: gap, error: error, first: i))
                            }
                        }
                    }
                    j += 1
                }
            }
            // Two readings of the same lines: the more even one.
            var kept: [Section] = []
            for a in found {
                var replaced = false, beaten = false
                for k in 0..<kept.count where abs(kept[k].centre - a.centre) < 3.5 * spaceD {
                    if a.error < kept[k].error { kept[k] = a; replaced = true } else { beaten = true }
                    break
                }
                if !replaced && !beaten { kept.append(a) }
            }
            sections[s] = kept
        }

        // The page's overall turn, from neighbouring strips.
        var turns: [Double] = []
        for s in 0..<(strips - 1) {
            for a in sections[s] {
                for b in sections[s + 1] where abs(b.centre - a.centre) < 0.3 * spaceD {
                    turns.append((b.centre - a.centre) / Double(stripWidth))
                }
            }
        }
        let turn = turns.count >= 5 ? median(turns) : 0

        // Joined along the page.
        struct Chain { var strips: [Int] = []; var centres: [Double] = []; var gaps: [Double] = [] }
        var chains: [Chain] = []
        for s in 0..<strips {
            for section in sections[s] {
                var bestChain = -1, bestError = 0.4 * spaceD
                for k in 0..<chains.count {
                    let n = chains[k].strips.count
                    let last = chains[k].strips[n - 1]
                    guard last < s, s - last <= 16 else { continue }
                    var slope = turn
                    if n >= 3 {
                        let from = max(0, n - 6)
                        slope = (chains[k].centres[n - 1] - chains[k].centres[from])
                            / Double((last - chains[k].strips[from]) * stripWidth)
                    }
                    let predicted = chains[k].centres[n - 1] + slope * Double((s - last) * stripWidth)
                    let error = abs(section.centre - predicted)
                    if error <= bestError { bestError = error; bestChain = k }
                }
                if bestChain < 0 { chains.append(Chain()); bestChain = chains.count - 1 }
                chains[bestChain].strips.append(s)
                chains[bestChain].centres.append(section.centre)
                chains[bestChain].gaps.append(section.gap)
            }
        }
        chains = chains.filter { $0.strips.count >= 5 && Double(($0.strips.last! - $0.strips[0]) * stripWidth) >= 8 * spaceD }
        guard !chains.isEmpty else { return [] }

        // A first fit of each, then the same staff found twice (a ledger
        // line read as a staff line shifts a whole section one space, and a
        // long run of beamed notes can break a staff in two) is put right.
        func fitted(_ xs: [Double], _ centres: [Double], _ gaps: [Double]) -> Staff {
            var staff = Staff()
            staff.mid = Double(w) / 2
            staff.half = Double(w) / 2
            staff.xa = xs.min() ?? 0
            staff.xb = xs.max() ?? 0
            let wide = xs.count >= 8 && staff.xb - staff.xa >= 0.3 * Double(w)
            let ts = xs.map { ($0 - staff.mid) / staff.half }
            var keep = [Bool](repeating: true, count: xs.count)
            for pass in 0..<2 {
                let coefficients = leastSquares(ts, centres, keep, degree: wide ? 3 : 1)
                staff.curve = [coefficients[0], coefficients[1], wide ? coefficients[2] : 0, wide ? coefficients[3] : 0]
                if pass == 0 {
                    for i in 0..<xs.count {
                        let t = ts[i]
                        let at = staff.curve[0] + t * (staff.curve[1] + t * (staff.curve[2] + t * staff.curve[3]))
                        keep[i] = abs(centres[i] - at) <= max(1.0, 0.08 * spaceD)
                    }
                    if keep.filter({ $0 }).count < 4 { keep = [Bool](repeating: true, count: xs.count) }
                }
            }
            var keepGap = [Bool](repeating: true, count: xs.count)
            for pass in 0..<2 {
                let coefficients = leastSquares(ts, gaps, keepGap, degree: xs.count >= 6 ? 1 : 0)
                staff.spacing = [coefficients[0], xs.count >= 6 ? coefficients[1] : 0]
                if pass == 0 {
                    for i in 0..<xs.count {
                        keepGap[i] = abs(gaps[i] - (staff.spacing[0] + staff.spacing[1] * ts[i])) <= 0.05 * spaceD
                    }
                    if keepGap.filter({ $0 }).count < 3 { keepGap = [Bool](repeating: true, count: xs.count) }
                }
            }
            return staff
        }
        var staves: [(staff: Staff, xs: [Double], centres: [Double], gaps: [Double])] = chains.map { chain in
            let xs = chain.strips.map(stripX)
            return (fitted(xs, chain.centres, chain.gaps), xs, chain.centres, chain.gaps)
        }
        // Longest first, so the real staff is the one that is kept.
        staves.sort { a, b in
            if a.xs.count != b.xs.count { return a.xs.count > b.xs.count }
            return a.xs[0] < b.xs[0]
        }
        var kept: [(staff: Staff, xs: [Double], centres: [Double], gaps: [Double])] = []
        for candidate in staves {
            let middle = (candidate.staff.xa + candidate.staff.xb) / 2
            var same = -1
            for k in 0..<kept.count where abs(kept[k].staff.centre(at: middle) - candidate.staff.centre(at: middle)) < 2.5 * spaceD {
                same = k
                break
            }
            guard same >= 0 else { kept.append(candidate); continue }
            // The other half of a staff already kept: its strips join it. A
            // shifted copy of it, a space off, is dropped.
            if abs(kept[same].staff.centre(at: middle) - candidate.staff.centre(at: middle)) < 0.4 * spaceD {
                kept[same].xs += candidate.xs
                kept[same].centres += candidate.centres
                kept[same].gaps += candidate.gaps
                kept[same].staff = fitted(kept[same].xs, kept[same].centres, kept[same].gaps)
            }
        }
        kept.sort { $0.staff.centre(at: Double(w) / 2) < $1.staff.centre(at: Double(w) / 2) }

        // Every strip asked again, for whichever lines show beside the notes.
        var result: [Staff] = []
        for entry in kept {
            var staff = entry.staff
            var xs: [Double] = [], centres: [Double] = [], gaps: [Double] = []
            for _ in 0..<3 {
                xs = []; centres = []; gaps = []
                var first = Int((staff.xa / Double(stripWidth)).rounded(.down)), last = first
                // Outward from the middle of what is known, both ways, until
                // four strips running show nothing.
                let start = Int(((staff.xa + staff.xb) / 2 / Double(stripWidth)).rounded(.down))
                var measured: [(x: Double, centre: Double, gap: Double)] = []
                for direction in [-1, 1] {
                    var s = direction < 0 ? start : start + 1
                    var misses = 0
                    while s >= 0, s < strips, misses < 4 {
                        let x = stripX(s)
                        let centre = staff.centre(at: x), gap = staff.gap(at: x)
                        var residual = 0.0, matched = 0, lowest = -1, highest = -1
                        var lowestRow = 0.0, highestRow = 0.0
                        for n in 0..<5 {
                            let want = centre + Double(n - 2) * gap
                            var nearest = -1.0, distance = 0.25 * gap
                            for row in rows[s] where abs(row - want) <= distance {
                                distance = abs(row - want)
                                nearest = row
                            }
                            guard nearest >= 0 else { continue }
                            residual += nearest - want
                            matched += 1
                            if lowest < 0 { lowest = n; lowestRow = nearest }
                            highest = n
                            highestRow = nearest
                        }
                        if matched >= 2 {
                            misses = 0
                            let measuredGap = highest - lowest >= 2 ? (highestRow - lowestRow) / Double(highest - lowest) : gap
                            measured.append((x, centre + residual / Double(matched), measuredGap))
                            first = min(first, s)
                            last = max(last, s)
                        } else {
                            misses += 1
                        }
                        s += direction
                    }
                }
                measured.sort { $0.x < $1.x }
                xs = measured.map(\.x)
                centres = measured.map(\.centre)
                gaps = measured.map(\.gap)
                guard xs.count >= 5 else { break }
                staff = fitted(xs, centres, gaps)
            }
            guard xs.count >= 5 else { continue }

            // What the cubic missed: a curled page is not a cubic. The
            // median of five strips, so one strip misread moves nothing.
            var miss = [Double](repeating: 0, count: xs.count)
            for i in 0..<xs.count { miss[i] = centres[i] - staff.centre(at: xs[i]) }
            var smooth = miss
            for i in 0..<xs.count {
                var window: [Double] = []
                for k in max(0, i - 2)...min(xs.count - 1, i + 2) { window.append(miss[k]) }
                smooth[i] = median(window)
            }
            staff.missX = xs
            staff.miss = smooth

            // Where the lines begin and end: each of the five followed out
            // from the measured strips until the ink stops, and the middle
            // answer of the five, so a slur leaving one line moves nothing.
            let reach = line / 2 + 1
            let patience = Int(0.8 * spaceD)
            func end(_ direction: Int) -> Double {
                var ends: [Double] = []
                image.pixels.withUnsafeBufferPointer { px in
                    for n in 0..<5 {
                        var x = Int(direction < 0 ? staff.xa : staff.xb)
                        var lastInk = x
                        while x >= 0, x < w, abs(x - lastInk) <= patience {
                            let row = Int((staff.centre(at: Double(x)) + Double(n - 2) * staff.gap(at: Double(x))).rounded())
                            var ink = false
                            var y = max(0, row - reach)
                            while y <= min(h - 1, row + reach) {
                                if Int(px[y * w + x]) < inkLevel { ink = true; break }
                                y += 1
                            }
                            if ink { lastInk = x }
                            x += direction
                        }
                        ends.append(Double(lastInk))
                    }
                }
                return median(ends)
            }
            staff.left = end(-1)
            staff.right = end(1)
            var low = Double.greatestFiniteMagnitude, high = -Double.greatestFiniteMagnitude
            var x = staff.left
            while x <= staff.right {
                let y = staff.centre(at: x)
                low = min(low, y)
                high = max(high, y)
                x += Double(stripWidth)
            }
            staff.bend = high >= low ? high - low : 0
            result.append(staff)
        }

        // A staff whose spacing is far from the others' is not one of them.
        let usualGap = median(result.map { $0.gap(at: ($0.xa + $0.xb) / 2) })
        result = result.filter { staff in
            let gap = staff.gap(at: (staff.xa + staff.xb) / 2)
            return gap >= 0.7 * usualGap && gap <= 1.4 * usualGap && staff.right - staff.left >= 6 * gap
        }

        // A staff a bar or two long says too little about the page's shape
        // to be run on across it: it takes the shape of the staff beside it,
        // moved to where its own strips are.
        let widest = result.map { $0.xb - $0.xa }.max() ?? 0
        for k in 0..<result.count where result[k].xb - result[k].xa < 0.6 * widest {
            var neighbour = -1
            for step in 1..<max(result.count, 2) {
                if k - step >= 0, result[k - step].xb - result[k - step].xa >= 0.6 * widest { neighbour = k - step; break }
                if k + step < result.count, result[k + step].xb - result[k + step].xa >= 0.6 * widest { neighbour = k + step; break }
            }
            guard neighbour >= 0 else { continue }
            let short = result[k], long = result[neighbour]
            let xs = short.missX
            let ts = xs.map { ($0 - long.mid) / long.half }
            let differences = xs.map { short.centre(at: $0) - long.centre(at: $0) }
            let ratios = xs.map { short.gap(at: $0) / long.gap(at: $0) }
            let offset = leastSquares(ts, differences, [Bool](repeating: true, count: xs.count), degree: 1)
            let ratio = median(ratios)
            var shaped = long
            shaped.curve[0] += offset[0]
            shaped.curve[1] += offset[1]
            shaped.spacing = [long.spacing[0] * ratio, long.spacing[1] * ratio]
            shaped.left = short.left
            shaped.right = short.right
            shaped.bend = short.bend
            result[k] = shaped
        }
        return result
    }

    // MARK: - 3. The page drawn again

    /// The level page, and where its staff lines are on it.
    struct Resampled {
        var image: GrayImage
        /// Pixels to a staff space.
        let space: Double
        /// Each staff's five line rows, and the columns it runs between.
        let lines: [(rows: [Double], x0: Int, x1: Int)]
        /// How much wider or narrower the page was drawn than the staves'
        /// own rulers made it, to undo the camera looking at it sideways.
        let widthCorrection: Double
    }

    /// The photo drawn on the staves' own grid.
    ///
    /// Each staff carries a ruler: how many of its own spaces a column is
    /// from its left end, counted along the line. A column of the new page
    /// is the same count on every staff, so the points it joins were one
    /// above another on the paper, and the picture between two staves is
    /// stretched between them. That is all the geometry there is, and it
    /// undoes a turn, a tilt and a curl without naming any of them.
    ///
    /// Nil when the staves do not make a page: two that cross, a page a few
    /// spaces wide, a picture that would come out many times the size of the
    /// photo. Lines found in the grain of a desk do all three.
    @_optimize(speed) static func resample(_ image: GrayImage, staves: [Staff], focal: Double) -> Resampled? {
        let w = image.width, h = image.height
        let count = staves.count

        // Each staff's ruler: distance along it, from far left of the photo
        // to far right, a table at every `step` columns. A page turned away
        // to one side is drawn smaller where it is further off, and a length
        // ALONG a line shrinks as the square of what a length across it
        // does (one is seen end on, the other is not). The staff's spacing
        // is a length across it, so a step along the line counts for one
        // over the spacing squared. Each staff's ruler is then stretched to
        // run from one margin to the other, which is what makes it exact.
        let step = max(2.0, staves[0].gap(at: staves[0].xa) / 2)
        let from = -0.3 * Double(w)
        let samples = Int(1.6 * Double(w) / step) + 2
        let usual = median(staves.map { $0.gap(at: ($0.left + $0.right) / 2) })
        var ruler: [[Double]] = []
        for staff in staves {
            var table = [Double](repeating: 0, count: samples)
            for i in 1..<samples {
                let x = from + (Double(i) - 0.5) * step
                let slope = staff.slope(at: x), gap = staff.gap(at: x)
                let stretch = 1 + slope * slope
                table[i] = table[i - 1] + step * stretch * stretch.squareRoot() * usual / (gap * gap)
            }
            ruler.append(table)
        }
        func along(_ k: Int, at x: Double) -> Double {
            let f = (x - from) / step
            var i = Int(f.rounded(.down))
            if i < 0 { i = 0 }
            if i > samples - 2 { i = samples - 2 }
            return ruler[k][i] + (ruler[k][i + 1] - ruler[k][i]) * (f - Double(i))
        }
        func column(_ k: Int, at u: Double) -> Double {
            let table = ruler[k]
            var low = 0, high = samples - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if table[middle] <= u { low = middle } else { high = middle }
            }
            let f = (u - table[low]) / (table[high] - table[low])
            return from + (Double(low) + f) * step
        }

        // Which staves run the full width. The first line of a part is
        // indented and the last may stop short, and a ruler stretched from
        // an indented start to the right margin would shear the page. Staves
        // further from the camera are drawn smaller, so widths are compared
        // over the square root of the spacing: across staves a width goes as
        // the distance and the spacing as its square (measured on a tilted
        // photo: widths 1.028 apart, spacings 1.052). The longest is full,
        // and so is any within about half a staff space of it.
        var lean = 0.0
        var width = [Double](repeating: 0, count: count), across = width
        for k in 0..<count {
            let x = (staves[k].left + staves[k].right) / 2
            let slope = staves[k].slope(at: x)
            lean += slope / Double(count)
            let stretch = (1 + slope * slope).squareRoot()
            across[k] = staves[k].gap(at: x) / stretch
            width[k] = (staves[k].right - staves[k].left) * stretch / across[k].squareRoot()
        }
        let widest = width.max() ?? 0
        // How many pixels short of full each staff is.
        let short = (0..<count).map { (widest - width[$0]) * across[$0].squareRoot() }
        let full = (0..<count).filter { short[$0] <= 0.6 * across[$0] }
        let lefts = staves.map { (x: $0.left, y: $0.centre(at: $0.left)) }
        let rights = staves.map { (x: $0.right, y: $0.centre(at: $0.right)) }

        // The page's two margins, as lines `x = a + b y`.
        func line(_ points: [(x: Double, y: Double)], square: Double) -> (a: Double, b: Double) {
            if points.count >= 2 {
                let fit = leastSquares(points.map(\.y), points.map(\.x), [Bool](repeating: true, count: points.count), degree: 1)
                return (fit[0], fit[1])
            }
            // One point: square to the staff.
            return (points[0].x - square * points[0].y, square)
        }
        var leftPoints = full.map { lefts[$0] }, rightPoints = full.map { rights[$0] }
        if full.count == 1, count > 1 {
            // One full staff says where the margins are and not which way
            // they run. Each other staff is short at one end: say it is the
            // left (indented) or the right (stops short), and keep whichever
            // leaves the two margins leaning apart or not at all. A wrong
            // answer leans them both the same way, which no real page does.
            let f = full[0]
            for k in 0..<count where k != f {
                let dy = lefts[k].y - lefts[f].y
                guard abs(dy) > 1 else { continue }
                let l = (lefts[k].x - lefts[f].x) / dy, r = (rights[k].x - rights[f].x) / dy
                let indented = abs((l - short[k] / dy + lean) + (r + lean))
                let stopsShort = abs((l + lean) + (r + short[k] / dy + lean))
                if indented <= stopsShort {
                    leftPoints.append((lefts[k].x - short[k], lefts[k].y))
                    rightPoints.append(rights[k])
                } else {
                    leftPoints.append(lefts[k])
                    rightPoints.append((rights[k].x + short[k], rights[k].y))
                }
            }
        }
        let leftMargin = line(leftPoints, square: -lean), rightMargin = line(rightPoints, square: -lean)
        // Where each margin crosses each staff: a full staff's own end,
        // which is known to the pixel, and for the rest its own end when
        // that is on the margin and where the line crosses its curve when
        // the staff starts late or stops short.
        func crossing(_ k: Int, _ line: (a: Double, b: Double), _ end: (x: Double, y: Double)) -> Double {
            if full.contains(k) || abs(end.x - (line.a + line.b * end.y)) <= 0.5 * staves[k].gap(at: end.x) { return end.x }
            var x = end.x
            for _ in 0..<4 { x = line.a + line.b * staves[k].centre(at: x) }
            return x
        }
        var zero = [Double](repeating: 0, count: count), whole = zero
        for k in 0..<count {
            zero[k] = along(k, at: crossing(k, leftMargin, lefts[k]))
            whole[k] = along(k, at: crossing(k, rightMargin, rights[k])) - zero[k]
        }
        // The page's width in staff spaces: each full staff's own count,
        // and the middle one.
        // A ruler counts in ITS staff's spacing, and a staff further off
        // has a smaller one, so each count is brought to the usual spacing
        // first: by the spacing to the power of one and a half, the square
        // root for the width and the whole of it for the ruler's own unit
        // (measured: counts of 105.1 and 127.5 on staves spaced 24.6 and
        // 21.6 are both 105 after it).
        let usualAcross = median(across)
        let longest = median(full.map { k -> Double in
            let ratio = across[k] / usualAcross
            return whole[k] * ratio * ratio.squareRoot()
        })
        guard whole.allSatisfy({ $0 > 1 }) else { return nil }
        // Which way is down at each staff: from the full staff above to the
        // full staff below, whose rulers start and end on the margins
        // exactly. A short staff's ruler is run out along its neighbour's
        // shape and is not trusted to say which way is up.
        var over = [Int](repeating: -1, count: count), under = over
        if full.count >= 2 {
            for k in 0..<count {
                var lower = -1, upper = -1
                for f in full where f < k { lower = f }
                for f in full.reversed() where f > k { upper = f }
                if lower >= 0, upper >= 0 { over[k] = lower; under[k] = upper }
                else if upper >= 0 { over[k] = full.contains(k) ? k : full[0]; under[k] = full.contains(k) ? upper : full[1] }
                else { over[k] = full.contains(k) ? lower : full[full.count - 2]; under[k] = full.contains(k) ? k : full[full.count - 1] }
            }
        }
        func point(_ k: Int, _ u: Double) -> (x: Double, y: Double) {
            let x = column(k, at: zero[k] + u / longest * whole[k])
            return (x, staves[k].centre(at: x))
        }

        // How far apart the staves are, in spaces, measured across the page
        // and the middle answer kept.
        var down = [Double](repeating: 0, count: count)
        if count > 1 {
            for k in 1..<count {
                var measured: [Double] = []
                for i in 0..<17 {
                    let u = longest * (0.1 + 0.05 * Double(i))
                    let a = point(k - 1, u), b = point(k, u)
                    let dx = b.x - a.x, dy = b.y - a.y
                    let sa = staves[k - 1].slope(at: a.x), sb = staves[k].slope(at: b.x)
                    let ga = staves[k - 1].gap(at: a.x) / (1 + sa * sa).squareRoot()
                    let gb = staves[k].gap(at: b.x) / (1 + sb * sb).squareRoot()
                    measured.append((dx * dx + dy * dy).squareRoot() / ((ga + gb) / 2))
                }
                down[k] = down[k - 1] + median(measured)
            }
        }

        if count > 1 {
            for k in 1..<count where !(down[k] - down[k - 1] >= 4.5) { return nil }
        }
        guard longest >= 12, longest < 400 else { return nil }

        // The page's true width. The rulers count along a staff in that
        // staff's spacing, and a camera looking up the page from its foot
        // draws the spacing short and the staves at their full length, so
        // the count comes out long and every notehead would be drawn wide:
        // by 6% at twenty degrees. The four points where the margins cross
        // the first and last full staves are the corners of a rectangle on
        // the paper, and a rectangle seen through a lens of known length
        // gives up its proportions (Zhang and He, "Whiteboard scanning and
        // image enhancement", 2007). Its height in staff spaces is known
        // exactly, which gives its width in them.
        var pageWidth = longest
        if count >= 2 {
            // Any two staves will do: `point` puts both margins on each.
            let top = 0, bottom = count - 1
            let f = focal * Double(max(w, h))
            func corner(_ k: Int, _ u: Double) -> (x: Double, y: Double, z: Double) {
                let p = point(k, u)
                return (p.x - Double(w) / 2, p.y - Double(h) / 2, 1)
            }
            func cross(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> (x: Double, y: Double, z: Double) {
                (a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
            }
            func dot(_ a: (x: Double, y: Double, z: Double), _ b: (x: Double, y: Double, z: Double)) -> Double {
                a.x * b.x + a.y * b.y + a.z * b.z
            }
            let m1 = corner(top, 0), m2 = corner(top, longest), m3 = corner(bottom, 0), m4 = corner(bottom, longest)
            let k2 = dot(cross(m1, m4), m3) / dot(cross(m2, m4), m3)
            let k3 = dot(cross(m1, m4), m2) / dot(cross(m3, m4), m2)
            let n2 = (x: k2 * m2.x - m1.x, y: k2 * m2.y - m1.y, z: k2 - 1)
            let n3 = (x: k3 * m3.x - m1.x, y: k3 * m3.y - m1.y, z: k3 - 1)
            let wide = n2.x * n2.x + n2.y * n2.y + n2.z * n2.z * f * f
            let tall = n3.x * n3.x + n3.y * n3.y + n3.z * n3.z * f * f
            if wide > 0, tall > 0 {
                let width = (wide / tall).squareRoot() * (down[bottom] - down[top])
                // Past a quarter either way it is not a camera angle, it is
                // a staff misread, and the rulers are the safer answer.
                if width >= 0.75 * longest, width <= 1.25 * longest { pageWidth = width }
            }
        }

        // Every page is drawn at one size whatever size the photo was. The
        // reader's measurements were taken on pages 21 pixels to a space,
        // and a page drawn at the photo's own 16 lost one bar in five where
        // the same photo drawn at 24 lost none.
        let space = pageSpace

        // A whole number of staff spaces each way, so the PDF page it is
        // kept on is a whole number of points and both products work out
        // the same pixels to a point from it.
        let grain = Int(space)
        let outWidth = (Int(((pageWidth + 2 * sideMargin) * space).rounded()) + grain - 1) / grain * grain
        let outHeight = (Int(((down[count - 1] + 4 + topMargin + bottomMargin) * space).rounded()) + grain - 1) / grain * grain
        guard outWidth >= 64, outHeight >= 64, outWidth <= 3 * max(w, h), outHeight <= 3 * max(w, h) else { return nil }
        let cell = 8
        let nodesX = outWidth / cell + 2, nodesY = outHeight / cell + 2
        var mapX = [Double](repeating: 0, count: nodesX * nodesY), mapY = mapX

        // One column of the new page at a time: where it crosses each staff
        // in the photo, which way is down there, and how long a space is
        // along that way.
        var px = [Double](repeating: 0, count: count), py = px, dirX = px, dirY = px, unit = px
        for i in 0..<nodesX {
            let u = (Double(i * cell) / space - sideMargin) * longest / pageWidth
            for k in 0..<count {
                let p = point(k, u)
                px[k] = p.x
                py[k] = p.y
            }
            for k in 0..<count {
                let slope = staves[k].slope(at: px[k])
                // With fewer than two full staves, down is what the two
                // margins say: every upright on a flat page runs to the one
                // point the margins meet at, so its lean is the left
                // margin's at the left, the right margin's at the right and
                // in proportion between. Square to the staff is wrong by the
                // whole lean: a page seen at twenty degrees had its last
                // barline drawn 3 degrees off upright, and a leaning barline
                // is not read as one.
                let share = u / longest
                var dx = leftMargin.b + (rightMargin.b - leftMargin.b) * share, dy = 1.0
                if over[k] >= 0 {
                    dx = px[under[k]] - px[over[k]]
                    dy = py[under[k]] - py[over[k]]
                }
                let length = (dx * dx + dy * dy).squareRoot()
                dirX[k] = dx / length
                dirY[k] = dy / length
                unit[k] = staves[k].gap(at: px[k]) / (dirY[k] - slope * dirX[k])
            }
            for j in 0..<nodesY {
                let v = Double(j * cell) / space - topMargin - 2
                var k = 0
                while k + 1 < count, v > down[k + 1] - 2 { k += 1 }
                var x: Double, y: Double
                if v <= down[k] + 2 || k == count - 1 {
                    // On this staff, or off the top or bottom of the page.
                    x = px[k] + (v - down[k]) * unit[k] * dirX[k]
                    y = py[k] + (v - down[k]) * unit[k] * dirY[k]
                } else {
                    // Between this staff's bottom line and the next one's top.
                    let x0 = px[k] + 2 * unit[k] * dirX[k], y0 = py[k] + 2 * unit[k] * dirY[k]
                    let x1 = px[k + 1] - 2 * unit[k + 1] * dirX[k + 1], y1 = py[k + 1] - 2 * unit[k + 1] * dirY[k + 1]
                    let f = (v - (down[k] + 2)) / ((down[k + 1] - 2) - (down[k] + 2))
                    x = x0 + (x1 - x0) * f
                    y = y0 + (y1 - y0) * f
                }
                mapX[j * nodesX + i] = x
                mapY[j * nodesX + i] = y
            }
        }

        var out = [UInt8](repeating: 255, count: outWidth * outHeight)
        let cellD = Double(cell)
        // A picture drawn much bigger than it came (a screenshot, a picture
        // out of a message) is read through sixteen neighbours, which keeps
        // an edge where four smear it. Measured on clean pictures of our six
        // charts at 130, 150, 170 and 220 pixels an inch: 102 wrong bars
        // became 65, seven of the 24 pictures read better and one worse.
        // A photo already near the size it is drawn at reads a little
        // worse that way (61 of 78 shots right against 64), so it keeps
        // the four.
        let cubic = usual < coarsestSpace
        image.pixels.withUnsafeBufferPointer { source in
            out.withUnsafeMutableBufferPointer { o in
                for y in 0..<outHeight {
                    let j = y / cell
                    let fy = Double(y - j * cell) / cellD
                    for x in 0..<outWidth {
                        let i = x / cell
                        let fx = Double(x - i * cell) / cellD
                        let a = j * nodesX + i, b = a + nodesX
                        let topX = mapX[a] + (mapX[a + 1] - mapX[a]) * fx, bottomX = mapX[b] + (mapX[b + 1] - mapX[b]) * fx
                        let topY = mapY[a] + (mapY[a + 1] - mapY[a]) * fx, bottomY = mapY[b] + (mapY[b + 1] - mapY[b]) * fx
                        let sx = topX + (bottomX - topX) * fy, sy = topY + (bottomY - topY) * fy
                        guard sx >= 0, sy >= 0, sx < Double(w - 1), sy < Double(h - 1) else { continue }
                        let ix = Int(sx), iy = Int(sy)
                        let ax = sx - Double(ix), ay = sy - Double(iy)
                        let at = iy * w + ix
                        if cubic, ix >= 1, iy >= 1, ix < w - 2, iy < h - 2 {
                            // Catmull-Rom: through the four samples each way.
                            let x0 = ((2 - ax) * ax - 1) * ax / 2, x1 = ((3 * ax - 5) * ax * ax + 2) / 2
                            let x2 = ((4 - 3 * ax) * ax + 1) * ax / 2, x3 = (ax - 1) * ax * ax / 2
                            let y0 = ((2 - ay) * ay - 1) * ay / 2, y1 = ((3 * ay - 5) * ay * ay + 2) / 2
                            let y2 = ((4 - 3 * ay) * ay + 1) * ay / 2, y3 = (ay - 1) * ay * ay / 2
                            var sum = 0.0
                            var r = at - w - 1
                            sum += y0 * (x0 * Double(source[r]) + x1 * Double(source[r + 1]) + x2 * Double(source[r + 2]) + x3 * Double(source[r + 3]))
                            r += w
                            sum += y1 * (x0 * Double(source[r]) + x1 * Double(source[r + 1]) + x2 * Double(source[r + 2]) + x3 * Double(source[r + 3]))
                            r += w
                            sum += y2 * (x0 * Double(source[r]) + x1 * Double(source[r + 1]) + x2 * Double(source[r + 2]) + x3 * Double(source[r + 3]))
                            r += w
                            sum += y3 * (x0 * Double(source[r]) + x1 * Double(source[r + 1]) + x2 * Double(source[r + 2]) + x3 * Double(source[r + 3]))
                            if sum < 0 { sum = 0 }
                            if sum > 255 { sum = 255 }
                            o[y * outWidth + x] = UInt8(Int(sum + 0.5))
                            continue
                        }
                        let top = Double(source[at]) + (Double(source[at + 1]) - Double(source[at])) * ax
                        let bottom = Double(source[at + w]) + (Double(source[at + w + 1]) - Double(source[at + w])) * ax
                        o[y * outWidth + x] = UInt8(Int(top + (bottom - top) * ay + 0.5))
                    }
                }
            }
        }
        var lines: [(rows: [Double], x0: Int, x1: Int)] = []
        for k in 0..<count {
            let rows = (0..<5).map { (down[k] + Double($0 - 2) + topMargin + 2) * space }
            func place(_ x: Double) -> Int {
                Int((((along(k, at: x) - zero[k]) / whole[k] * pageWidth + sideMargin) * space).rounded())
            }
            // In from each end by a space: the end itself is a barline.
            lines.append((rows, place(staves[k].left) + Int(space), place(staves[k].right) - Int(space)))
        }
        return Resampled(image: GrayImage(width: outWidth, height: outHeight, pixels: out), space: space, lines: lines,
                         widthCorrection: pageWidth / longest)
    }

    // MARK: - Arithmetic

    /// The middle value; of an even count, the upper of the middle two.
    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[values.count / 2]
    }

    /// A least squares polynomial through the kept points, lowest power
    /// first, by the normal equations and elimination with pivoting. Always
    /// four numbers back, the unused ones zero.
    static func leastSquares(_ xs: [Double], _ ys: [Double], _ keep: [Bool], degree: Int) -> [Double] {
        let n = degree + 1
        var a = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
        for i in 0..<xs.count where keep[i] {
            var powers = [Double](repeating: 1, count: 2 * n)
            for p in 1..<(2 * n) { powers[p] = powers[p - 1] * xs[i] }
            for r in 0..<n {
                for c in 0..<n { a[r][c] += powers[r + c] }
                a[r][n] += powers[r] * ys[i]
            }
        }
        for column in 0..<n {
            var pivot = column
            for r in (column + 1)..<max(n, column + 1) where abs(a[r][column]) > abs(a[pivot][column]) { pivot = r }
            if pivot != column { a.swapAt(pivot, column) }
            guard abs(a[column][column]) > 1e-12 else { continue }
            for r in 0..<n where r != column {
                let f = a[r][column] / a[column][column]
                if f == 0 { continue }
                for c in column...n { a[r][c] -= f * a[column][c] }
            }
        }
        var out = [Double](repeating: 0, count: 4)
        for r in 0..<n where abs(a[r][r]) > 1e-12 { out[r] = a[r][n] / a[r][r] }
        return out
    }
}
