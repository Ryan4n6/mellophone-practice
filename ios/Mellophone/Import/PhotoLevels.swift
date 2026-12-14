import Foundation

/// The ink level of a flattened photo, settled by reading it (#98).
///
/// A photo has no one right place to cut ink from paper. The flattener sets
/// a level from the staff lines' thickness, and that is close, but the
/// reader's measurements were taken on clean pages and some of them are a
/// pixel wide: on one flattened photo the thin and thick lines of a repeat
/// barline read as a 1/1 time signature at one level and as a barline a
/// notch darker and a notch lighter, and a half note on a ledger line was
/// lost at one level and found at the next. No one level is safe from all
/// of them, and a different bar trips at each.
///
/// So the page is read at five levels, bar by bar, and the level kept is the
/// one that agrees most often with what most of the readings say. Measured
/// on 48 simulated photos of six charts: the best single level read 28 of
/// them with every bar right and 49 bars wrong in all; the level chosen
/// this way read 35 and 30, and 38 was the most any choice could have had.
///
/// It costs five readings of the page, once, when the picture is added. The
/// page that is kept is cut at the level chosen, and from then on it is read
/// like any other picture of a page.
enum PhotoLevels {

    /// The levels tried, as cuts of the flattener's page, whose own level
    /// is the middle one.
    static let cuts = [110, 135, 160, 185, 210]

    /// The page cut where its readings agree, and which cut that was.
    static func settle(_ page: PhotoFlattener.Flattened) -> (page: PhotoFlattener.Flattened, cut: Int) {
        guard page.changed, let space = page.space else { return (page, PhotoFlattener.inkLevel) }
        let reads = cuts.map { bars(of: page.image, space: space, cut: $0) }
        let agreed = agreement(reads)
        let chosen = pick(agreed)
        Log.score.info("[PHOTO] ink level: bars read at cuts \(cuts.map(String.init).joined(separator: " "), privacy: .public) are \(reads.map { String($0.count) }.joined(separator: " "), privacy: .public), agreeing on \(agreed.map(String.init).joined(separator: " "), privacy: .public), kept \(cuts[chosen], privacy: .public)")
        guard cuts[chosen] != PhotoFlattener.inkLevel else { return (page, PhotoFlattener.inkLevel) }
        let image = PhotoFlattener.recut(page.image, at: cuts[chosen])
        return (PhotoFlattener.Flattened(image: image, space: page.space, staves: page.staves, changed: true), cuts[chosen])
    }

    /// What one reading of the page says, a line for each bar: every note,
    /// rest and clap with its length in thousandths of a beat.
    static func bars(of image: GrayImage, space: Double, cut: Int) -> [Int: String] {
        let scale = space / PicturePages.spacePoints
        var ink = [UInt8](repeating: 0, count: image.width * image.height)
        image.pixels.withUnsafeBufferPointer { px in
            ink.withUnsafeMutableBufferPointer { out in
                var i = 0
                while i < px.count { if Int(px[i]) < cut { out[i] = 1 }; i += 1 }
            }
        }
        let bitmap = InkBitmap(width: image.width, height: image.height, ink: ink, scale: scale,
                               pageHeight: Double(image.height) / scale)
        guard let font = MusicFontTable.forFont(RasterRecognizer.fontName) else { return [:] }
        let score = ScoreBuilder.build(pages: [RasterRecognizer.read(bitmap)], font: font)
        var out: [Int: String] = [:]
        for event in score.events {
            let name = event.isRest ? "r" : event.isClap ? "x" : event.writtenName
            out[event.measure, default: ""] += "\(name):\(Int((event.durationBeats * 1000).rounded())) "
        }
        return out
    }

    /// For each reading, how many bars it reads the way most readings do. A
    /// bar no two readings agree on counts for nobody.
    static func agreement(_ reads: [[Int: String]]) -> [Int] {
        var agreed = [Int](repeating: 0, count: reads.count)
        var numbers = Set<Int>()
        for read in reads { numbers.formUnion(read.keys) }
        for bar in numbers {
            var tally: [String: Int] = [:]
            for read in reads { tally[read[bar] ?? "", default: 0] += 1 }
            let most = tally.values.max() ?? 0
            guard most > 1 else { continue }
            for (n, read) in reads.enumerated() where tally[read[bar] ?? ""] == most { agreed[n] += 1 }
        }
        return agreed
    }

    /// The reading that agrees most; between equals the one nearest the
    /// middle, which is the flattener's own level, and then the darker.
    static func pick(_ agreed: [Int]) -> Int {
        let middle = agreed.count / 2
        var chosen = middle
        for n in agreed.indices where agreed[n] > agreed[chosen]
            || (agreed[n] == agreed[chosen] && abs(n - middle) < abs(chosen - middle)) {
            chosen = n
        }
        return chosen
    }
}
