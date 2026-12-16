import Foundation

/// One page as a recognition engine read it (#100): the music as MusicXML,
/// and where on the page the engine found it.
///
/// A photo of a page is not read by this app's own reader. That reader was
/// built on our own engraving and read none of ten real pictures (#100), so a
/// photo goes to homr (https://github.com/liebharc/homr), which was trained
/// on camera pictures, and what homr says is kept beside the chart in this
/// shape. MusicXML is the hand-over on purpose: any engine that writes it can
/// stand in, and nothing of the engine's code is in this file.
struct PageReading: Codable, Equatable {
    /// A staff's box on the page: centre and size as fractions of the page,
    /// y down, the way a picture is measured.
    struct StaffBox: Codable, Equatable {
        var cx: Double
        var cy: Double
        var w: Double
        var h: Double
        /// How much further down the page the staff is at its right end than
        /// at its left, as a fraction of the page's height; negative where it
        /// climbs. A photo is seldom level, and a box cannot say so. With a
        /// tilt, `cy` is the staff's height at `cx` and `h` is the staff's
        /// own height, top line to bottom line. Absent from an engine that
        /// does not say, and the staff is then taken as level.
        var tilt: Double?
    }

    var musicXml: String
    /// Top to bottom.
    var staves: [StaffBox]
    /// One entry per `<note>` of the MusicXML, in order: the x of its head as
    /// a fraction of the page's width, or nil where the engine could not say.
    var columns: [Double?]
    /// The kept page, in PDF points.
    var width: Double
    var height: Double
}

/// What is kept beside a chart that was read by an engine: one reading per
/// page, and which engine it was.
struct ChartReading: Codable, Equatable {
    var engine: String
    var pages: [PageReading]
}

/// MusicXML to the app's `Score` (#100).
///
/// It reads what an engine writes about ONE line of music, which is what a
/// band part is: the first part, its first staff. Chords are a divisi, top
/// note first, as `ScoreBuilder` has them. It is not a MusicXML importer for
/// files out of a notation program, and two things say so: a multi-bar rest
/// is one measure here (homr writes it that way, a notation program writes
/// every bar), and words, dynamics and tempo marks are not looked for,
/// because no engine we use writes them.
///
/// The web app carries this file line for line (`musicXmlScore` in
/// index.html), and `scripts/check-score.js` holds the two together on
/// `scripts/score-golden/reading-*.json`.
enum MusicXMLScore {

    static func build(_ reading: ChartReading) -> Score {
        var events: [ScoreEvent] = []
        var systems: [SystemPlace] = []
        var meters: [Int: Double] = [:]
        var units: [Int: Int] = [:]
        var repeats = Repeats()
        var first: (key: Int, time: (beats: Int, unit: Int), clef: Clef)?
        var voiceCount = 0
        var measure = 0
        var onset = 0.0
        // What carries from one page to the next: a part does not print its
        // key and meter again at the top of page two.
        var divisions = 1.0
        var key = 0
        var time = (beats: 4, unit: 4)
        var clef = Clef.treble
        var leftOut = 0

        for (pageIndex, page) in reading.pages.enumerated() {
            let elements = XML.parse(page.musicXml)
            // Every <note> of the document has a column, whichever part it is in.
            var noteNumber = 0
            let part = elements.first { $0.name == "score-partwise" }?.children.first { $0.name == "part" }
            let lines = lineBoxes(page)
            var line = 0
            /// What was read on each line of this page: its bars, and the x of
            /// what stands in them.
            var onLine: [[(measure: Int, lo: Double?, hi: Double?)]] = Array(repeating: [], count: max(lines.count, 1))
            let firstSystem = systems.count
            var pageEvents: [(event: Int, line: Int, column: Double?, step: Int?)] = []
            var pageFirstMeasure = true

            for node in part?.children ?? [] where node.name == "measure" {
                measure += 1
                var multiRest = 1
                var cursor = 0.0, reach = 0.0, lastOnset = 0.0
                var heads: [(onset: Double, duration: Double, rest: Bool, clap: Bool, step: String, alter: Int,
                             octave: Int, tied: Bool, column: Double?)] = []

                for child in node.children {
                    switch child.name {
                    case "print":
                        // The first measure of a page starts its first line whether
                        // or not the engine says so.
                        if child.attributes["new-system"] == "yes", !pageFirstMeasure { line += 1 }
                    case "attributes":
                        if let d = child.number("divisions"), d > 0 { divisions = d }
                        if let fifths = child.child("key")?.number("fifths") { key = Int(fifths) }
                        if let t = child.child("time"), let beats = t.number("beats"), let unit = t.number("beat-type"),
                           beats >= 1, unit >= 1 {
                            time = (Int(beats), Int(unit))
                        }
                        // The clef of staff 1: a grand staff's second clef is the
                        // left hand's, and that staff is not read.
                        if let c = child.children.first(where: { $0.name == "clef" && ($0.attributes["number"] ?? "1") == "1" }),
                           let sign = c.text("sign") {
                            clef = sign == "F" ? .bass : .treble
                        }
                        if let rest = child.child("measure-style")?.number("multiple-rest"), rest >= 2 {
                            multiRest = Int(rest)
                        }
                    case "barline":
                        if let direction = child.child("repeat")?.attributes["direction"] {
                            if direction == "forward" { repeats.starts.insert(measure) } else { repeats.ends.insert(measure) }
                        }
                        if let ending = child.child("ending"), ending.attributes["type"] == "start" {
                            let times = (ending.attributes["number"] ?? "").split { !$0.isNumber }.compactMap { Int($0) }
                            if !times.isEmpty { repeats.endings[measure] = times }
                        }
                    case "backup":
                        cursor -= child.number("duration") ?? 0
                    case "forward":
                        cursor += child.number("duration") ?? 0
                        reach = max(reach, cursor)
                    case "note":
                        let column = noteNumber < page.columns.count ? page.columns[noteNumber] : nil
                        noteNumber += 1
                        // A grace note takes no time, and a part plays without it.
                        if child.child("grace") != nil { continue }
                        let duration = child.number("duration") ?? 0
                        let chord = child.child("chord") != nil
                        let at = chord ? lastOnset : cursor
                        if !chord { lastOnset = cursor; cursor += duration; reach = max(reach, cursor) }
                        guard (child.number("staff") ?? 1) == 1 else { leftOut += 1; continue }
                        let pitch = child.child("pitch")
                        let tied = (child.children + (child.child("notations")?.children ?? []))
                            .contains { ($0.name == "tie" || $0.name == "tied") && $0.attributes["type"] == "stop" }
                        heads.append((at, duration, child.child("rest") != nil, child.child("unpitched") != nil,
                                      pitch?.text("step") ?? "", Int(pitch?.number("alter") ?? 0),
                                      Int(pitch?.number("octave") ?? 4), tied, column))
                    default:
                        break
                    }
                }
                pageFirstMeasure = false
                if first == nil { first = (key, time, clef) }
                let unit = Double(time.unit) / 4 / divisions
                let beatsPerMeasure = Double(time.beats)
                let lineIndex = min(line, max(lines.count - 1, 0))

                // A bar with nothing in it is a bar of rest: it is on the page
                // and the bar numbers count it.
                if heads.isEmpty {
                    heads.append((0, beatsPerMeasure / unit, true, false, "", 0, 4, false, nil))
                    reach = max(reach, beatsPerMeasure / unit)
                }
                var bars: [(measure: Int, lo: Double?, hi: Double?)] = []

                // A multi-bar rest, one bar at a time, as the page's own bar
                // numbers count it (ScoreBuilder does the same).
                if multiRest > 1 {
                    let column = heads.first?.column
                    for bar in 0..<multiRest {
                        pageEvents.append((events.count, lineIndex, column, nil))
                        events.append(ScoreEvent(note: nil, writtenName: "", outOfRangeName: nil,
                                                 onsetBeats: onset, durationBeats: beatsPerMeasure,
                                                 measure: measure + bar, voice: 0))
                        meters[measure + bar] = beatsPerMeasure
                        units[measure + bar] = time.unit
                        onset += beatsPerMeasure
                        bars.append((measure + bar, bar == 0 ? column : nil, bar == 0 ? column : nil))
                    }
                    measure += multiRest - 1
                    if lineIndex < onLine.count { onLine[lineIndex].append(contentsOf: bars) }
                    continue
                }

                meters[measure] = beatsPerMeasure
                units[measure] = time.unit
                // One moment at a time, top note first. Sorted by when and then
                // by the order written, so two voices of one staff land where
                // they sound.
                let moments = Dictionary(grouping: heads.indices, by: { heads[$0].onset }).sorted { $0.key < $1.key }
                var lo: Double?, hi: Double?
                for (when, group) in moments {
                    var sounding = group.filter { !heads[$0].rest }
                    // A rest in one voice under a note in the other is not a rest.
                    if sounding.isEmpty { sounding = [group[0]] }
                    sounding.sort { a, b in
                        let pa = midi(heads[a].step, heads[a].alter, heads[a].octave)
                        let pb = midi(heads[b].step, heads[b].alter, heads[b].octave)
                        return pa == pb ? a < b : pa > pb
                    }
                    voiceCount = max(voiceCount, sounding.count)
                    for (voice, index) in sounding.enumerated() {
                        let head = heads[index]
                        let beats = head.rest && head.duration == 0 ? beatsPerMeasure : head.duration * unit
                        var event: ScoreEvent
                        var step: Int?
                        if head.rest || head.clap || head.step.isEmpty {
                            event = ScoreEvent(note: nil, writtenName: "", outOfRangeName: nil,
                                               onsetBeats: onset + when * unit, durationBeats: beats,
                                               measure: measure, voice: voice)
                            event.isClap = head.clap && !head.rest
                        } else {
                            let name = spell(head.step, head.alter, head.octave)
                            let resolved = resolve(name: name, midi: midi(head.step, head.alter, head.octave), alter: head.alter)
                            if resolved == nil {
                                let bar = measure
                                Log.score.info("[OMR] \(name, privacy: .public) in measure \(bar, privacy: .public) is outside the table, kept as a named event")
                            }
                            event = ScoreEvent(note: resolved, writtenName: name,
                                               outOfRangeName: resolved == nil ? name : nil,
                                               onsetBeats: onset + when * unit, durationBeats: beats,
                                               measure: measure, voice: voice, tiedFromPrevious: head.tied)
                            step = diatonic(head.step, head.octave)
                        }
                        if let x = head.column { lo = min(lo ?? x, x); hi = max(hi ?? x, x) }
                        pageEvents.append((events.count, lineIndex, head.column, step))
                        events.append(event)
                    }
                }
                onset += reach * unit
                if lineIndex < onLine.count { onLine[lineIndex].append((measure, lo, hi)) }
            }

            // Where each line is on the kept page, and each bar on its line.
            for (index, box) in lines.enumerated() {
                let left = (box.cx - box.w / 2) * page.width, right = (box.cx + box.w / 2) * page.width
                // PDF space has y up, a picture has it down.
                let top = (1 - (box.cy - box.h / 2)) * page.height
                let bottom = (1 - (box.cy + box.h / 2)) * page.height
                let halfSpace = (top - bottom) / 8
                let above = index > 0 ? (1 - (lines[index - 1].cy + lines[index - 1].h / 2)) * page.height : page.height
                let below = index + 1 < lines.count ? (1 - (lines[index + 1].cy - lines[index + 1].h / 2)) * page.height : 0
                // Half way to the next line, and never more than five spaces:
                // ledger lines and what is printed under the staff, not the
                // title over the first line.
                // A tilted staff's ends are that much over and under its
                // middle, and the strip has to hold all of it.
                let lean = abs(box.tilt ?? 0) / 2 * page.height
                let inkTop = min(top + lean + inkReach * halfSpace, (top + above) / 2)
                let inkBottom = max(bottom - lean - inkReach * halfSpace, (bottom + below) / 2)
                systems.append(SystemPlace(page: pageIndex, lineYs: (0..<5).map { bottom + Double($0) * 2 * halfSpace },
                                           xRange: left...max(left, right), halfSpace: halfSpace,
                                           inkTop: inkTop, inkBottom: inkBottom,
                                           bars: barSpans(onLine[index], left: left, right: right, width: page.width)))
            }
            // Each event on its line: its head's x where the engine gave one,
            // and its height from its own pitch, which is exact where the x
            // is only close.
            let bottomStep = clef == .bass ? 18 : 30   // G2, E4: the bottom line
            for (lineIndex, _) in lines.enumerated() {
                let mine = pageEvents.filter { $0.line == lineIndex }
                let place = systems[firstSystem + lineIndex]
                let known = mine.indices.filter { mine[$0].column != nil }
                for (k, entry) in mine.enumerated() {
                    let x: Double
                    if let column = entry.column {
                        x = column * page.width
                    } else {
                        // Between its neighbours that have one, by position.
                        let before = known.last { $0 < k }, after = known.first { $0 > k }
                        let x0 = before.map { mine[$0].column! * page.width } ?? place.xRange.lowerBound
                        let x1 = after.map { mine[$0].column! * page.width } ?? place.xRange.upperBound
                        let i0 = before ?? -1, i1 = after ?? mine.count
                        x = x0 + (x1 - x0) * Double(k - i0) / Double(i1 - i0)
                    }
                    // How far the staff has dropped by this x on a tilted
                    // page. Without it the box around the playing note sat
                    // most of a staff off the note at both ends of a line.
                    let box = lines[lineIndex]
                    let drop = box.w > 0 ? (box.tilt ?? 0) * (x / page.width - box.cx) / box.w * page.height : 0
                    let level = entry.step.map { place.bottomLineY + Double($0 - bottomStep) * place.halfSpace } ?? place.lineYs[2]
                    let y = level - drop
                    events[entry.event].place = NotePlace(system: firstSystem + lineIndex, x: x, y: y)
                }
            }
            let pageNumber = pageIndex + 1, bars = measure, found = lines.count, printed = line + 1
            Log.score.info("[OMR] page \(pageNumber, privacy: .public): \(found, privacy: .public) line(s) placed, \(printed, privacy: .public) written, through bar \(bars, privacy: .public)")
            if found != printed {
                Log.score.error("[OMR] page \(pageNumber, privacy: .public): the engine wrote \(printed, privacy: .public) line(s) and boxed \(found, privacy: .public), so the boxes on the page may sit on the wrong line")
            }
        }
        if leftOut > 0 {
            Log.score.info("[OMR] \(leftOut, privacy: .public) note(s) on a second staff were left out: one line is read")
        }

        let opening = first ?? (0, (4, 4), .treble)
        var score = Score(events: events, timeSignature: opening.time, keySignature: opening.key,
                          clef: opening.clef, voiceCount: voiceCount,
                          suspectMeasures: suspectMeasures(in: events, meters: meters),
                          unreadableSymbols: [], beatUnits: units, tempos: [], systems: systems, repeats: repeats)
        score.fromPictures = true
        let count = events.count, suspect = score.suspectMeasures.count, engine = reading.engine
        Log.score.info("[OMR] \(count, privacy: .public) events over \(measure, privacy: .public) measures from \(engine, privacy: .public), \(suspect, privacy: .public) suspect")
        return score
    }

    // MARK: - The page

    /// How far over and under a staff a line's strip reaches, in half spaces.
    private static let inkReach = 10.0

    /// The staves that are lines of the part. A page of grand staves has two
    /// boxes to a line and the upper one is read; told apart by the count,
    /// since the engine writes one line break per system.
    private static func lineBoxes(_ page: PageReading) -> [PageReading.StaffBox] {
        let breaks = page.musicXml.components(separatedBy: "new-system=\"yes\"").count - 1
        let boxes = page.staves.sorted { $0.cy < $1.cy }
        if boxes.count == 2 * (breaks + 1), breaks + 1 >= 1, boxes.count >= 2 {
            return stride(from: 0, to: boxes.count, by: 2).map { boxes[$0] }
        }
        return boxes
    }

    /// The bars of one line as spans of x. A bar starts half way between the
    /// last head of the bar before it and its own first; a bar with no head
    /// the engine placed (a bar of a multi-bar rest) shares what is left
    /// evenly with its neighbours.
    private static func barSpans(_ bars: [(measure: Int, lo: Double?, hi: Double?)],
                                 left: Double, right: Double, width: Double) -> [BarSpan] {
        guard !bars.isEmpty else { return [] }
        var edges = [Double?](repeating: nil, count: bars.count + 1)
        edges[0] = left
        edges[bars.count] = max(left, right)
        for i in 1..<max(bars.count, 1) {
            if let hi = bars[i - 1].hi, let lo = bars[i].lo { edges[i] = (hi + lo) / 2 * width }
        }
        let known = edges.indices.filter { edges[$0] != nil }
        for i in edges.indices where edges[i] == nil {
            let a = known.last { $0 < i }!, b = known.first { $0 > i }!
            edges[i] = edges[a]! + (edges[b]! - edges[a]!) * Double(i - a) / Double(b - a)
        }
        // An engine's x can run backwards by a hair where two bars are tight.
        for i in 1..<edges.count { edges[i] = max(edges[i]!, edges[i - 1]!) }
        return bars.indices.map { BarSpan(measure: bars[$0].measure, x0: edges[$0]!, x1: edges[$0 + 1]!) }
    }

    // MARK: - Spelling

    private static let letters = ["C", "D", "E", "F", "G", "A", "B"]
    private static let semitones = [0, 2, 4, 5, 7, 9, 11]

    private static func diatonic(_ step: String, _ octave: Int) -> Int {
        octave * 7 + (letters.firstIndex(of: step) ?? 0)
    }

    private static func midi(_ step: String, _ alter: Int, _ octave: Int) -> Int {
        (octave + 1) * 12 + semitones[letters.firstIndex(of: step) ?? 0] + alter
    }

    /// The name the page spells. A double sharp or flat has no name the app
    /// draws, so it is named as the pitch it sounds.
    private static func spell(_ step: String, _ alter: Int, _ octave: Int) -> String {
        if alter == 0 { return "\(step)\(octave)" }
        if alter == 1 { return "\(step)#\(octave)" }
        if alter == -1 { return "\(step)b\(octave)" }
        let pitch = midi(step, alter, octave)
        let names = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
        return "\(names[((pitch % 12) + 12) % 12])\(pitch / 12 - 1)"
    }

    /// The app's row for a written pitch, by pitch where the spelling has no
    /// row of its own: the rule `ScoreBuilder.resolve` follows.
    private static func resolve(name: String, midi pitch: Int, alter: Int) -> Note? {
        if let exact = Note.named(name) { return exact }
        let candidates = Note.all.filter { midiNumber(of: $0) == pitch }
        let accidental: Accidental = alter > 0 ? .sharp : alter < 0 ? .flat : .natural
        return candidates.first { $0.accidental == accidental } ?? candidates.first
    }

    private static func midiNumber(of note: Note) -> Int? {
        var characters = Array(note.name)
        guard let letter = letters.firstIndex(of: String(characters.removeFirst())) else { return nil }
        var semitone = semitones[letter]
        if characters.first == "#" { semitone += 1; characters.removeFirst() }
        else if characters.first == "b" { semitone -= 1; characters.removeFirst() }
        guard let octave = Int(String(characters)) else { return nil }
        return semitone + (octave + 1) * 12
    }

    /// `ScoreBuilder.suspectMeasures`, the same rule: the top voice of a bar
    /// has to add up to its meter, and a short first or last bar is a pickup.
    private static func suspectMeasures(in events: [ScoreEvent], meters: [Int: Double]) -> Set<Int> {
        var sums: [Int: Double] = [:]
        for event in events where event.voice == 0 { sums[event.measure, default: 0] += event.durationBeats }
        guard let first = sums.keys.min(), let last = sums.keys.max() else { return [] }
        var suspect: Set<Int> = []
        for (bar, sum) in sums {
            guard let expected = meters[bar], abs(sum - expected) > 0.001 else { continue }
            if (bar == first || bar == last) && sum < expected { continue }
            suspect.insert(bar)
        }
        return suspect
    }

    // MARK: - XML

    /// As much of XML as an engine writes: elements, attributes and text.
    /// Written here, and the same in the web app, so the two read one file
    /// the same way; `XMLParser` and a browser's parser do not agree on white
    /// space, and a worker has no parser at all.
    final class XML {
        let name: String
        var attributes: [String: String] = [:]
        var children: [XML] = []
        var value = ""

        init(name: String) { self.name = name }

        func child(_ name: String) -> XML? { children.first { $0.name == name } }
        func text(_ name: String) -> String? {
            child(name).map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        func number(_ name: String) -> Double? { text(name).flatMap { Double($0) } }

        static func parse(_ source: String) -> [XML] {
            let root = XML(name: "")
            var stack = [root]
            let text = Array(source.unicodeScalars)
            var i = 0
            func starts(_ s: String) -> Bool {
                let u = Array(s.unicodeScalars)
                return i + u.count <= text.count && Array(text[i..<i + u.count]) == u
            }
            func skip(past end: String) {
                let u = Array(end.unicodeScalars)
                while i < text.count, !(i + u.count <= text.count && Array(text[i..<i + u.count]) == u) { i += 1 }
                i = min(text.count, i + u.count)
            }
            while i < text.count {
                if text[i] != "<" {
                    var run = String.UnicodeScalarView()
                    while i < text.count, text[i] != "<" { run.append(text[i]); i += 1 }
                    stack[stack.count - 1].value += unescape(String(run))
                    continue
                }
                if starts("<?") { skip(past: "?>"); continue }
                if starts("<!--") { skip(past: "-->"); continue }
                if starts("<!") { skip(past: ">"); continue }
                i += 1
                let closing = i < text.count && text[i] == "/"
                if closing { i += 1 }
                var tag = String.UnicodeScalarView()
                var quote: Unicode.Scalar?
                while i < text.count, quote != nil || text[i] != ">" {
                    if text[i] == "\"" || text[i] == "'" {
                        if quote == nil { quote = text[i] } else if quote == text[i] { quote = nil }
                    }
                    tag.append(text[i]); i += 1
                }
                i += 1
                var body = String(tag)
                if closing {
                    if stack.count > 1 { stack.removeLast() }
                    continue
                }
                let empty = body.hasSuffix("/")
                if empty { body.removeLast() }
                let element = XML(name: String(body.prefix { !$0.isWhitespace }))
                var rest = Substring(body.dropFirst(element.name.count))
                while let equals = rest.firstIndex(of: "=") {
                    let key = rest[..<equals].trimmingCharacters(in: .whitespacesAndNewlines)
                    var after = rest[rest.index(after: equals)...].drop { $0.isWhitespace }
                    guard let mark = after.first, mark == "\"" || mark == "'" else { break }
                    after = after.dropFirst()
                    guard let close = after.firstIndex(of: mark) else { break }
                    element.attributes[key] = unescape(String(after[..<close]))
                    rest = after[after.index(after: close)...]
                }
                stack[stack.count - 1].children.append(element)
                if !empty { stack.append(element) }
            }
            return root.children
        }

        private static func unescape(_ s: String) -> String {
            guard s.contains("&") else { return s }
            return s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
    }
}
