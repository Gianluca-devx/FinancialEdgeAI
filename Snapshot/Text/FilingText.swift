//
//  FilingText.swift
//  Snapshot
//
//  The HTML of a filing as plain text, one block per line (spec Logic).
//

import Foundation

/// Turns the HTML of a filing (an inline XBRL `.htm`) into plain text, one block per line.
///
/// One pass over the UTF-8 bytes, with no regular expression. The spec's six steps, in order:
/// 1. `script`, `style` and `ix:header` are dropped with their content (comments, `<!…>` and `<?…?>` too);
/// 2. white space, line breaks included, collapses to single spaces;
/// 3. the end of a block (`</p> </div> </tr> </li> </h1>`…`</h6> </table>`, and `<br>`) becomes a line break, and the end
///    of a cell (`</td> </th>`) a space;
/// 4. the other tags are dropped;
/// 5. named, decimal and hexadecimal entities are decoded, `&nbsp;` included;
/// 6. each line is trimmed and empty lines are dropped.
///
/// White space here is every Unicode space, raw or from an entity: a no-break space (`&nbsp;`, `&#160;` or the raw
/// character) becomes an ordinary space like the others, so a run of spaces collapses to one even when tags or entities
/// sat between them. No word and no line changes because of this; the text is only free of double spaces.
/// Invalid UTF-8 bytes are read as Windows-1252 (old filings), and numeric references 128 to 159 as HTML5 reads them.
nonisolated enum FilingText {
    static func plainText(fromHTML data: Data) -> String {
        let bytes: [UInt8] = data.withUnsafeBytes { raw in
            var scanner = HTMLScanner(input: raw.bindMemory(to: UInt8.self))
            scanner.run()
            return scanner.output
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// MARK: - The scanner

/// The one-pass state machine of `FilingText`. The output is valid UTF-8 with no leading, trailing or double spaces on
/// a line and no empty line.
private nonisolated struct HTMLScanner {
    private let input: UnsafeBufferPointer<UInt8>
    private(set) var output: [UInt8] = []
    private var position = 0
    /// White space was seen since the last visible character: one space is written before the next one on the line.
    private var pendingSpace = false

    init(input: UnsafeBufferPointer<UInt8>) {
        self.input = input
        output.reserveCapacity(input.count / 3)
    }

    mutating func run() {
        let count = input.count
        if count >= 3, input[0] == 0xEF, input[1] == 0xBB, input[2] == 0xBF { position = 3 }   // a byte-order mark
        while position < count {
            let byte = input[position]
            switch byte {
            case 0x3C:                                      // <
                tag()
            case 0x26:                                      // &
                entity()
            case 0x20, 0x09, 0x0A, 0x0D, 0x0C, 0x0B:
                pendingSpace = true
                position += 1
            case 0x00..<0x80:
                if byte >= 0x20 && byte != 0x7F { writeVisible(byte) }   // other control characters are dropped
                position += 1
            default:
                nonASCII()
            }
        }
        if output.last == 0x0A { output.removeLast() }
    }

    // MARK: Output

    private mutating func writeVisible(_ byte: UInt8) {
        if pendingSpace {
            if let last = output.last, last != 0x0A { output.append(0x20) }
            pendingSpace = false
        }
        output.append(byte)
    }

    private mutating func lineBreak() {
        pendingSpace = false
        if let last = output.last, last != 0x0A { output.append(0x0A) }
    }

    /// Writes a decoded character: white space becomes a pending space, invisible format characters are dropped.
    private mutating func write(scalar value: UInt32) {
        if Self.isSpace(value) {
            pendingSpace = true
            return
        }
        if Self.isInvisible(value) { return }
        let scalar = Unicode.Scalar(value) ?? "\u{FFFD}"
        for unit in scalar.utf8 { writeVisible(unit) }
    }

    private static func isSpace(_ value: UInt32) -> Bool {
        switch value {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: true
        default: false
        }
    }

    /// Control characters (C0 and C1; U+0085 is a space, checked first), the soft hyphen, zero-width characters,
    /// direction marks and the byte-order mark.
    private static func isInvisible(_ value: UInt32) -> Bool {
        switch value {
        case 0x00...0x08, 0x0E...0x1F, 0x7F...0x9F, 0xAD, 0x200B...0x200F, 0x2060, 0xFEFF: true
        default: false
        }
    }

    // MARK: Non-ASCII bytes

    /// A UTF-8 sequence, or a Windows-1252 byte when the sequence is not valid.
    private mutating func nonASCII() {
        if let (value, length) = validSequence(at: position) {
            if Self.isSpace(value) || Self.isInvisible(value) {
                write(scalar: value)
            } else {
                for offset in 0..<length { writeVisible(input[position + offset]) }
            }
            position += length
        } else {
            write(scalar: Self.windows1252(input[position]))
            position += 1
        }
    }

    /// The scalar value and length of the well-formed UTF-8 sequence at `index`, or nil.
    private func validSequence(at index: Int) -> (UInt32, Int)? {
        let lead = input[index]
        let length: Int
        var lower: UInt8 = 0x80, upper: UInt8 = 0xBF
        switch lead {
        case 0xC2...0xDF: length = 2
        case 0xE0: length = 3; lower = 0xA0
        case 0xE1...0xEC, 0xEE...0xEF: length = 3
        case 0xED: length = 3; upper = 0x9F
        case 0xF0: length = 4; lower = 0x90
        case 0xF1...0xF3: length = 4
        case 0xF4: length = 4; upper = 0x8F
        default: return nil
        }
        guard index + length <= input.count else { return nil }
        var value = UInt32(lead) & (length == 2 ? 0x1F : length == 3 ? 0x0F : 0x07)
        for offset in 1..<length {
            let byte = input[index + offset]
            if offset == 1 {
                guard byte >= lower && byte <= upper else { return nil }
            } else {
                guard byte >= 0x80 && byte <= 0xBF else { return nil }
            }
            value = value << 6 | UInt32(byte & 0x3F)
        }
        return (value, length)
    }

    /// Windows-1252, the encoding of many older filings; bytes 0xA0 to 0xFF are Latin-1.
    private static func windows1252(_ byte: UInt8) -> UInt32 {
        guard byte >= 0x80 && byte <= 0x9F else { return UInt32(byte) }
        return c1Table[Int(byte - 0x80)]
    }

    /// Windows-1252 0x80 to 0x9F; the five undefined bytes keep their Latin-1 value, as HTML5 does.
    private static let c1Table: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
    ]

    // MARK: Tags

    private static func isLetter(_ byte: UInt8) -> Bool { (byte | 0x20) >= 0x61 && (byte | 0x20) <= 0x7A }

    private static func isNameByte(_ byte: UInt8) -> Bool {
        isLetter(byte) || (byte >= 0x30 && byte <= 0x3A) || byte == 0x2D || byte == 0x5F || byte == 0x2E   // 0-9 : - _ .
    }

    private static func isASCIISpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }

    /// At a `<`: a comment, a declaration, a tag, or a literal `<` when no tag follows.
    private mutating func tag() {
        let count = input.count
        var index = position + 1
        guard index < count else {
            writeVisible(0x3C)
            position += 1
            return
        }
        switch input[index] {
        case 0x21:                                          // <!
            if index + 2 < count, input[index + 1] == 0x2D, input[index + 2] == 0x2D {
                position = indexAfter(sequence: [0x2D, 0x2D, 0x3E], from: index + 3)
            } else {
                position = indexAfter(byte: 0x3E, from: index)
            }
            return
        case 0x3F:                                          // <?
            position = indexAfter(byte: 0x3E, from: index)
            return
        default:
            break
        }
        var closing = false
        if input[index] == 0x2F {                           // </
            closing = true
            index += 1
        }
        guard index < count, Self.isLetter(input[index]) else {
            writeVisible(0x3C)
            position += 1
            return
        }
        let nameStart = index
        while index < count, Self.isNameByte(input[index]) { index += 1 }
        let nameEnd = index
        // The end of the tag; a `>` inside a quoted attribute value (a quote right after `=`) does not end it. An
        // unclosed quote is read as a plain character. The scan stays linear: a search that finds no closing quote
        // means none follows, so no later tag searches for that quote again.
        var lastVisible: UInt8 = 0
        var afterEquals = false
        while index < count {
            let byte = input[index]
            if byte == 0x3E { break }
            if afterEquals, byte == 0x22 || byte == 0x27, let close = firstIndex(of: byte, from: index + 1) {
                index = close + 1
                lastVisible = byte
                afterEquals = false
                continue
            }
            if !Self.isASCIISpace(byte) {
                lastVisible = byte
                afterEquals = byte == 0x3D
            }
            index += 1
        }
        position = min(index + 1, count)
        let selfClosing = lastVisible == 0x2F
        handle(nameStart..<nameEnd, closing: closing, selfClosing: selfClosing)
    }

    private mutating func handle(_ name: Range<Int>, closing: Bool, selfClosing: Bool) {
        let ends = closing || selfClosing   // `<div/>` is an empty block, so it ends one
        switch name.count {
        case 1:
            if ends && nameIs(name, "p") { lineBreak() }
        case 2:
            if nameIs(name, "br") {
                lineBreak()
            } else if nameIs(name, "td") || nameIs(name, "th") {
                if ends { pendingSpace = true }
            } else if ends && (nameIs(name, "tr") || nameIs(name, "li") || isHeading(name)) {
                lineBreak()
            }
        case 3:
            if ends && nameIs(name, "div") { lineBreak() }
        case 5:
            if ends && nameIs(name, "table") {
                lineBreak()
            } else if !ends && nameIs(name, "style") {
                skipContent(of: name)
            }
        case 6:
            if !ends && nameIs(name, "script") { skipContent(of: name) }
        case 9:
            if !ends && nameIs(name, "ix:header") { skipContent(of: name) }
        default:
            break
        }
    }

    /// `h1` to `h6`.
    private func isHeading(_ name: Range<Int>) -> Bool {
        (input[name.lowerBound] | 0x20) == 0x68 && input[name.lowerBound + 1] >= 0x31 && input[name.lowerBound + 1] <= 0x36
    }

    /// The tag name equals `lowercase`, ignoring ASCII case.
    private func nameIs(_ name: Range<Int>, _ lowercase: StaticString) -> Bool {
        guard name.count == lowercase.utf8CodeUnitCount else { return false }
        let expected = lowercase.utf8Start
        for offset in 0..<name.count {
            let byte = input[name.lowerBound + offset]
            let folded = Self.isLetter(byte) ? byte | 0x20 : byte
            if folded != expected[offset] { return false }
        }
        return true
    }

    /// Skips to just after the closing tag of the element whose name is in `name` (the rest of the input if none).
    private mutating func skipContent(of name: Range<Int>) {
        let count = input.count
        var index = position
        while let open = firstIndex(of: 0x3C, from: index) {
            let candidate = open + 2
            if open + 1 < count, input[open + 1] == 0x2F, candidate + name.count <= count,
               matchesName(at: candidate, name),
               candidate + name.count == count || !Self.isNameByte(input[candidate + name.count]) {
                position = indexAfter(byte: 0x3E, from: candidate + name.count)
                return
            }
            index = open + 1
        }
        position = count
    }

    private func matchesName(at index: Int, _ name: Range<Int>) -> Bool {
        for offset in 0..<name.count {
            let a = input[index + offset], b = input[name.lowerBound + offset]
            if (Self.isLetter(a) ? a | 0x20 : a) != (Self.isLetter(b) ? b | 0x20 : b) { return false }
        }
        return true
    }

    private func firstIndex(of byte: UInt8, from start: Int) -> Int? {
        var index = start
        while index < input.count {
            if input[index] == byte { return index }
            index += 1
        }
        return nil
    }

    private func indexAfter(byte: UInt8, from start: Int) -> Int {
        firstIndex(of: byte, from: start).map { $0 + 1 } ?? input.count
    }

    private func indexAfter(sequence: [UInt8], from start: Int) -> Int {
        var index = start
        while let first = firstIndex(of: sequence[0], from: index) {
            if first + sequence.count <= input.count {
                var matches = true
                for offset in 1..<sequence.count where input[first + offset] != sequence[offset] {
                    matches = false
                    break
                }
                if matches { return first + sequence.count }
            } else {
                return input.count
            }
            index = first + 1
        }
        return input.count
    }

    // MARK: Entities

    /// At an `&`: a decimal, hexadecimal or named reference ending with `;`, or a literal `&`.
    private mutating func entity() {
        let count = input.count
        let start = position + 1
        let limit = min(count, start + 34)
        var index = start
        if index < limit, input[index] == 0x23 {             // &#
            index += 1
            var hex = false
            if index < limit, input[index] | 0x20 == 0x78 {  // x or X
                hex = true
                index += 1
            }
            let digitsStart = index
            var value: UInt32 = 0
            while index < limit, let digit = Self.digit(input[index], hex: hex) {
                if value <= 0x10FFFF { value = value * (hex ? 16 : 10) + digit }
                index += 1
            }
            if index > digitsStart, index < count, input[index] == 0x3B {
                write(scalar: Self.numericReference(value))
                position = index + 1
                return
            }
        } else {
            while index < limit, Self.isLetter(input[index]) || (input[index] >= 0x30 && input[index] <= 0x39) {
                index += 1
            }
            if index > start, index < count, input[index] == 0x3B,
               let value = Self.namedEntities[String(decoding: UnsafeBufferPointer(rebasing: input[start..<index]),
                                                     as: UTF8.self)] {
                write(scalar: value)
                position = index + 1
                return
            }
        }
        writeVisible(0x26)
        position += 1
    }

    private static func digit(_ byte: UInt8, hex: Bool) -> UInt32? {
        switch byte {
        case 0x30...0x39: UInt32(byte - 0x30)
        case 0x61...0x66 where hex: UInt32(byte - 0x61 + 10)
        case 0x41...0x46 where hex: UInt32(byte - 0x41 + 10)
        default: nil
        }
    }

    /// HTML5's reading of a numeric reference: 128 to 159 as Windows-1252, invalid values as U+FFFD.
    private static func numericReference(_ value: UInt32) -> UInt32 {
        switch value {
        case 0, 0xD800...0xDFFF, 0x110000...: 0xFFFD
        case 0x80...0x9F: windows1252(UInt8(value))
        default: value
        }
    }

    /// The named references a filing uses: all of Latin-1, and the common punctuation and symbols.
    private static let namedEntities: [String: UInt32] = [
        "amp": 0x26, "lt": 0x3C, "gt": 0x3E, "quot": 0x22, "apos": 0x27,
        "AMP": 0x26, "LT": 0x3C, "GT": 0x3E, "QUOT": 0x22,
        "nbsp": 0xA0, "iexcl": 0xA1, "cent": 0xA2, "pound": 0xA3, "curren": 0xA4, "yen": 0xA5, "brvbar": 0xA6,
        "sect": 0xA7, "uml": 0xA8, "copy": 0xA9, "ordf": 0xAA, "laquo": 0xAB, "not": 0xAC, "shy": 0xAD, "reg": 0xAE,
        "macr": 0xAF, "deg": 0xB0, "plusmn": 0xB1, "sup2": 0xB2, "sup3": 0xB3, "acute": 0xB4, "micro": 0xB5,
        "para": 0xB6, "middot": 0xB7, "cedil": 0xB8, "sup1": 0xB9, "ordm": 0xBA, "raquo": 0xBB, "frac14": 0xBC,
        "frac12": 0xBD, "frac34": 0xBE, "iquest": 0xBF, "Agrave": 0xC0, "Aacute": 0xC1, "Acirc": 0xC2, "Atilde": 0xC3,
        "Auml": 0xC4, "Aring": 0xC5, "AElig": 0xC6, "Ccedil": 0xC7, "Egrave": 0xC8, "Eacute": 0xC9, "Ecirc": 0xCA,
        "Euml": 0xCB, "Igrave": 0xCC, "Iacute": 0xCD, "Icirc": 0xCE, "Iuml": 0xCF, "ETH": 0xD0, "Ntilde": 0xD1,
        "Ograve": 0xD2, "Oacute": 0xD3, "Ocirc": 0xD4, "Otilde": 0xD5, "Ouml": 0xD6, "times": 0xD7, "Oslash": 0xD8,
        "Ugrave": 0xD9, "Uacute": 0xDA, "Ucirc": 0xDB, "Uuml": 0xDC, "Yacute": 0xDD, "THORN": 0xDE, "szlig": 0xDF,
        "agrave": 0xE0, "aacute": 0xE1, "acirc": 0xE2, "atilde": 0xE3, "auml": 0xE4, "aring": 0xE5, "aelig": 0xE6,
        "ccedil": 0xE7, "egrave": 0xE8, "eacute": 0xE9, "ecirc": 0xEA, "euml": 0xEB, "igrave": 0xEC, "iacute": 0xED,
        "icirc": 0xEE, "iuml": 0xEF, "eth": 0xF0, "ntilde": 0xF1, "ograve": 0xF2, "oacute": 0xF3, "ocirc": 0xF4,
        "otilde": 0xF5, "ouml": 0xF6, "divide": 0xF7, "oslash": 0xF8, "ugrave": 0xF9, "uacute": 0xFA, "ucirc": 0xFB,
        "uuml": 0xFC, "yacute": 0xFD, "thorn": 0xFE, "yuml": 0xFF,
        "OElig": 0x152, "oelig": 0x153, "Scaron": 0x160, "scaron": 0x161, "Yuml": 0x178, "fnof": 0x192, "circ": 0x2C6,
        "tilde": 0x2DC, "ensp": 0x2002, "emsp": 0x2003, "thinsp": 0x2009, "zwnj": 0x200C, "zwj": 0x200D,
        "lrm": 0x200E, "rlm": 0x200F, "ndash": 0x2013, "mdash": 0x2014, "horbar": 0x2015, "lsquo": 0x2018,
        "rsquo": 0x2019, "sbquo": 0x201A, "ldquo": 0x201C, "rdquo": 0x201D, "bdquo": 0x201E, "dagger": 0x2020,
        "Dagger": 0x2021, "bull": 0x2022, "hellip": 0x2026, "permil": 0x2030, "prime": 0x2032, "Prime": 0x2033,
        "lsaquo": 0x2039, "rsaquo": 0x203A, "oline": 0x203E, "frasl": 0x2044, "euro": 0x20AC, "trade": 0x2122,
        "larr": 0x2190, "uarr": 0x2191, "rarr": 0x2192, "darr": 0x2193, "harr": 0x2194, "minus": 0x2212,
        "le": 0x2264, "ge": 0x2265, "ne": 0x2260, "infin": 0x221E, "check": 0x2713, "squ": 0x25A1, "square": 0x25A1,
        "loz": 0x25CA, "spades": 0x2660, "clubs": 0x2663, "hearts": 0x2665, "diams": 0x2666, "NewLine": 0x0A,
        "Tab": 0x09,
    ]
}
