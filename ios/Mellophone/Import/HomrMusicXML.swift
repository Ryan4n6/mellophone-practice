import Foundation

/// One symbol as homr's decoder says it (#100): a note, a rest, a barline, a
/// clef. The words are homr's own vocabulary (`note_8.`, `rest_4`,
/// `keySignature_-1`, `barline`), kept as text so this file needs nothing of
/// the engine.
struct HomrToken: Equatable {
    var rhythm: String
    var pitch: String = "."
    var lift: String = "."
    var position: String = "."
    /// Where the symbol is across the picture, 0 at the left edge and 1 at
    /// the right; nil where the engine did not say.
    var x: Double?
}

/// homr's symbols for ONE line of music, written as MusicXML (#100).
///
/// The website's engine (homr-web) hands over MusicXML, and
/// `MusicXMLScore` turns that into a `Score` on both products. The engine in
/// this app is a Swift port of homr that stops one step earlier, at the
/// symbols, so this file writes the MusicXML homr would have: then a photo
/// read on a phone and a photo read in a browser go through the same
/// converter and the same tests, and there is one place that decides what a
/// reading means.
///
/// It writes what a band part needs and no more: the upper staff, chords as
/// chords, key, meter, clef, repeats, numbered endings and multi-bar rests.
/// Grace notes, dynamics, slurs and a piano's left hand are left out, as
/// `MusicXMLScore` would leave them out on the way back in.
enum HomrMusicXML {

    /// Divisions of a quarter note. 10080 holds every length homr can say
    /// (down to a 128th, dotted twice, and its triplets) as a whole number.
    static let divisions = 10080.0

    private struct Head {
        var rest: Bool
        var step: String
        var alter: Int
        var octave: Int
        var quarters: Double
        var chord: Bool
        var x: Double?
    }

    private struct Measure {
        var heads: [Head] = []
        var newSystem = false
        var key: Int?
        /// The bottom number of a time signature printed here. homr reads
        /// only that; the top number is worked out from the bars.
        var unit: Int?
        var clef: (sign: String, line: Int)?
        var repeatStart = false
        var repeatEnd = false
        var ending: Int?
        var multiRest: Int?

        var hasMusic: Bool { !heads.isEmpty || multiRest != nil }
        /// How long the bar is, in quarter notes: a chord's other notes add
        /// nothing.
        var quarters: Double { heads.filter { !$0.chord }.reduce(0) { $0 + $1.quarters } }
    }

    /// The MusicXML, and one x per `<note>` in it, in order.
    static func write(_ tokens: [HomrToken]) -> (xml: String, columns: [Double?]) {
        let measures = measures(from: tokens)
        let beats = meters(of: measures)
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<score-partwise version=\"4.0\">\n"
        xml += "<part-list><score-part id=\"P1\"><part-name>Part</part-name></score-part></part-list>\n<part id=\"P1\">\n"
        var columns: [Double?] = []
        var unit = 4

        for (index, measure) in measures.enumerated() {
            xml += "<measure number=\"\(index + 1)\">\n"
            if measure.newSystem, index > 0 { xml += "<print new-system=\"yes\"/>\n" }
            if let printed = measure.unit { unit = printed }

            var attributes = ""
            if index == 0 { attributes += "<divisions>\(number(divisions))</divisions>" }
            if let key = measure.key ?? (index == 0 ? 0 : nil) { attributes += "<key><fifths>\(key)</fifths></key>" }
            if let top = beats[index] { attributes += "<time><beats>\(top)</beats><beat-type>\(unit)</beat-type></time>" }
            if let clef = measure.clef ?? (index == 0 ? ("G", 2) : nil) {
                attributes += "<clef number=\"1\"><sign>\(clef.sign)</sign><line>\(clef.line)</line></clef>"
            }
            if let bars = measure.multiRest {
                attributes += "<measure-style><multiple-rest>\(bars)</multiple-rest></measure-style>"
            }
            if !attributes.isEmpty { xml += "<attributes>\(attributes)</attributes>\n" }

            if measure.repeatStart || measure.ending != nil {
                xml += "<barline location=\"left\">"
                if let ending = measure.ending { xml += "<ending number=\"\(ending)\" type=\"start\"/>" }
                if measure.repeatStart { xml += "<repeat direction=\"forward\"/>" }
                xml += "</barline>\n"
            }

            for head in measure.heads {
                xml += "<note>"
                if head.chord { xml += "<chord/>" }
                if head.rest {
                    xml += "<rest/>"
                } else {
                    xml += "<pitch><step>\(head.step)</step>"
                    if head.alter != 0 { xml += "<alter>\(head.alter)</alter>" }
                    xml += "<octave>\(head.octave)</octave></pitch>"
                }
                xml += "<duration>\(number(head.quarters * divisions))</duration><voice>1</voice><staff>1</staff></note>\n"
                columns.append(head.x)
            }

            if measure.repeatEnd { xml += "<barline location=\"right\"><repeat direction=\"backward\"/></barline>\n" }
            xml += "</measure>\n"
        }
        xml += "</part>\n</score-partwise>\n"
        return (xml, columns)
    }

    // MARK: - Symbols to bars

    private static func measures(from tokens: [HomrToken]) -> [Measure] {
        var measures: [Measure] = []
        var current = Measure()
        var joinNext = false
        // Octaves between the written and the sounding pitch: a clef with a
        // small 8, or an 8va line, which lasts to its end or the line's.
        var clefOctaves = 0, shiftOctaves = 0
        var ending = 0, lastEndingBar = -10

        // A bar is closed only when there is music in it. What was printed
        // before any note (a clef, a key, a repeat sign after a line break's
        // barline) stays on the bar that is still to come.
        func close() {
            guard current.hasMusic else { return }
            measures.append(current)
            current = Measure()
        }

        for token in tokens {
            let rhythm = token.rhythm
            let wasJoined = joinNext
            joinNext = false
            let lower = token.position.hasPrefix("lower")

            if rhythm == "chord" {
                joinNext = true
            } else if rhythm == "newline" {
                // A line of a part ends at a barline. One the engine missed
                // would otherwise glue two bars together across the break.
                close()
                if !measures.isEmpty { current.newSystem = true }
                shiftOctaves = 0
            } else if rhythm == "barline" || rhythm == "doublebarline" || rhythm == "bolddoublebarline" {
                close()
            } else if rhythm == "repeatStart" {
                close()
                current.repeatStart = true
            } else if rhythm == "repeatEnd" || rhythm == "repeatEndStart" {
                if current.hasMusic {
                    current.repeatEnd = true
                } else if !measures.isEmpty {
                    measures[measures.count - 1].repeatEnd = true
                }
                close()
                if rhythm == "repeatEndStart" { current.repeatStart = true }
            } else if rhythm == "voltaStart" {
                // A 2nd ending is the one that starts in the bar after an
                // ending stopped; anything else is a 1st.
                ending = measures.count == lastEndingBar + 1 ? ending + 1 : 1
                current.ending = ending
            } else if rhythm == "voltaStop" || rhythm == "voltaDiscontinue" {
                lastEndingBar = current.hasMusic ? measures.count : measures.count - 1
            } else if rhythm.hasPrefix("clef_") {
                guard !lower else { continue }
                let parts = rhythm.dropFirst(5).split(separator: "_")
                guard let shape = parts.first, let sign = shape.first, let line = Int(shape.dropFirst()) else { continue }
                current.clef = (String(sign), line)
                clefOctaves = parts.contains("8va") ? 1 : parts.contains("8vb") ? -1 : 0
            } else if rhythm.hasPrefix("keySignature_") {
                current.key = Int(rhythm.dropFirst(13))
            } else if rhythm.hasPrefix("timeSignature/") {
                current.unit = Int(rhythm.dropFirst(14))
            } else if rhythm == "octaveShift_8va" {
                shiftOctaves = 1
            } else if rhythm == "octaveShift_8vb" {
                shiftOctaves = -1
            } else if rhythm == "octaveShiftStop" {
                shiftOctaves = 0
            } else if rhythm.hasPrefix("rest_"), rhythm.hasSuffix("m"), let bars = Int(rhythm.dropFirst(5).dropLast()) {
                close()
                current.multiRest = bars
            } else if rhythm.hasPrefix("note_") || rhythm.hasPrefix("rest_") {
                guard !lower, let quarters = quarters(of: String(rhythm.dropFirst(5))) else { continue }
                let joined = wasJoined && !current.heads.isEmpty
                if rhythm.hasPrefix("rest_") {
                    // A rest sharing a beat with a note is another voice
                    // resting, and one line of music has one voice.
                    if !joined { current.heads.append(Head(rest: true, step: "", alter: 0, octave: 4, quarters: quarters, chord: false, x: token.x)) }
                    continue
                }
                guard let letter = token.pitch.first, "ABCDEFG".contains(letter), let octave = Int(token.pitch.dropFirst()) else { continue }
                // homr's accidental is the note's own, with the key already in
                // it: a B in F major comes as B flat whether or not a flat is
                // printed on it.
                let alter: Int
                switch token.lift {
                case "#": alter = 1
                case "##": alter = 2
                case "b": alter = -1
                case "bb": alter = -2
                default: alter = 0
                }
                current.heads.append(Head(rest: false, step: String(letter), alter: alter,
                                          octave: octave + clefOctaves + shiftOctaves, quarters: quarters,
                                          chord: joined, x: token.x))
            }
            // Anything else (a dynamic, a word homr learns later) is not music
            // a part plays, and is passed over.
        }
        close()
        return measures
    }

    /// A length in homr's kern spelling, in quarter notes: `4` a quarter,
    /// `8.` a dotted eighth, `12` a triplet eighth, `0` a breve. nil for a
    /// grace note (`8G`), which takes no time.
    private static func quarters(of kern: String) -> Double? {
        guard !kern.contains("G") else { return nil }
        let digits = kern.prefix { $0.isNumber }
        guard let base = Int(digits), base >= 0 else { return nil }
        var length = base == 0 ? 8.0 : 4.0 / Double(base)
        var add = length
        for _ in kern.dropFirst(digits.count) where true {
            add /= 2
            length += add
        }
        return length
    }

    // MARK: - The top number of the time signature

    /// The beats in a bar, for the bars a `<time>` is written in: the first,
    /// and each one a time signature is printed in.
    ///
    /// homr reads the bottom number and not the top, so the top is what most
    /// of the bars under that signature add up to. Most, and not the first,
    /// because the first bar of a part is often a pickup.
    private static func meters(of measures: [Measure]) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var starts = measures.indices.filter { measures[$0].unit != nil }
        if starts.first != 0 { starts.insert(0, at: 0) }
        var unit = 4
        for (number, start) in starts.enumerated() where start < measures.count {
            unit = measures[start].unit ?? unit
            let end = number + 1 < starts.count ? starts[number + 1] : measures.count
            var counts: [Int: Int] = [:]
            for measure in measures[start..<end] where !measure.heads.isEmpty {
                let top = Int((measure.quarters * Double(unit) / 4).rounded())
                if top >= 1 { counts[top, default: 0] += 1 }
            }
            // The commonest length; of two as common, the longer, since a
            // short bar is the unusual one.
            let top = counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
            result[start] = top ?? (unit == 8 ? 6 : 4)
        }
        return result
    }

    /// A whole number without a decimal point, anything else to four places.
    private static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.4f", value)
    }
}
