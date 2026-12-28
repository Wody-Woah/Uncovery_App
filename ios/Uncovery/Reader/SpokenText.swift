import Foundation
import NaturalLanguage

/// Rewrites text the way a person would read it aloud, for the natural voices. Their engine can't
/// read digits (every number comes out as "ex-ex"), garbles curly apostrophes ("isn’t", "God’s"),
/// ignores grammar ("live out" vs "a live song"), and cuts any phrase longer than about five
/// seconds at whatever word it reaches. This fixes all of that before the text gets there.
nonisolated enum SpokenText {
    static func normalize(_ input: String) -> String {
        var s = input
        // Straight quotes: the engine can't parse curly ones.
        s = s.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"")
        s = heteronyms(s)
        s = apostrophes(s)
        // 100,000 → 100000
        s = replace(s, #"(?<=\d),(?=\d{3}\b)"#) { _ in "" }
        // #1 → number 1
        s = replace(s, #"#(\d+)"#) { "number \($0[1])" }
        s = references(s)
        // Clock times: 3:00 a.m. → three ay em, at 6:30 → at six thirty, by 7:00 → by seven o clock.
        s = replace(s, #"(?i)\b(\d{1,2})(?::(\d{2}))?\s?([ap])\.?m\.?(?=[^\w]|$)"#) { m in
            guard let h = Int(m[1]) else { return m[0] }
            return "\(words(h))\(minutes(m[2])) \(m[3].lowercased() == "a" ? "ay" : "pee") em"
        }
        s = replace(s, #"(?i)\b(at|by|around|until|till|about|before|after|from|to|since)\s+(\d{1,2}):(\d{2})\b"#) { m in
            guard let h = Int(m[2]) else { return m[0] }
            return "\(m[1]) " + (m[3] == "00" ? "\(words(h)) o clock" : "\(words(h))\(minutes(m[3]))")
        }
        // Any other N:M is a reference whose book was named earlier ("Genesis 1:1, 1:27", "(3:2)").
        s = replace(s, #"\b(\d+):(\d+)\b"#) { "\($0[1]), verse \($0[2])" }
        // Number ranges: 10-14 → 10 to 14 (but keep 12-step, 13-year-old).
        s = replace(s, #"\b(\d+)\s*[-–]\s*(\d+)\b"#) { "\($0[1]) to \($0[2])" }
        // Symbols.
        s = replace(s, #"\$(\d+(?:\.\d+)?)"#) { "\($0[1]) dollars" }
        s = replace(s, #"(\d+(?:\.\d+)?)\s?%"#) { "\($0[1]) percent" }
        s = s.replacingOccurrences(of: "&", with: " and ")
        // Ordinals: 1st, 2nd, 3rd, 24th.
        s = replace(s, #"\b(\d+)(st|nd|rd|th)\b"#) { m in
            guard let n = Int(m[1]) else { return m[0] }
            return ordinal(n)
        }
        // Years read as years: 1985 → nineteen eighty-five, 1905 → nineteen oh five.
        s = replace(s, #"\b(1[1-9])(\d{2})s?\b"#) { m in
            guard let hi = Int(m[1]), let lo = Int(m[2]) else { return m[0] }
            let plural = m[0].hasSuffix("s")
            let tail = lo == 0 ? "hundred" : lo < 10 ? "oh \(words(lo))" : words(lo)
            let year = "\(words(hi)) \(tail)"
            guard plural else { return year }
            return year.hasSuffix("y") ? String(year.dropLast()) + "ies" : year + "s"
        }
        // Decimals and every remaining number.
        s = replace(s, #"\d+\.\d+"#) { m in
            let parts = m[0].split(separator: ".")
            return "\(words(Int(parts[0]) ?? 0)) point \(parts[1].map { words(Int(String($0)) ?? 0) }.joined(separator: " "))"
        }
        s = replace(s, #"\d+"#) { m in Int(m[0]).map(words) ?? m[0] }
        // "a" and "an": the engine says "ay" whenever its tagger misreads them, and these two words
        // can't be overridden by name, so they become placeholders said "uh" and "un".
        s = replace(s, #"(?<![\w.'-])([Aa]n?)(?![\w.'-])"#) { m in m[1].count == 1 ? "qqa" : "qqan" }
        return s
    }

    /// Bible references, only after a book name so clock times are left alone:
    /// Matthew 11:28-30 → Matthew 11, verses 28 through 30; 1 John 4:19 → 1 John 4, verse 19.
    /// Also used for the phone voice.
    static func references(_ input: String) -> String {
        // 1 John → First John, 2 Corinthians → Second Corinthians.
        let numbered = replace(input, #"\b([1-3])\s+(Samuel|Kings|Chronicles|Corinthians|Thessalonians|Timothy|Peter|John)\b"#) { m in
            "\(["First", "Second", "Third"][(Int(m[1]) ?? 1) - 1]) \(m[2])"
        }
        return replace(numbered, #"\b([A-Z][a-z]+\.?)\s+(\d+):(\d+)(?:\s*[-–]\s*(\d+))?\b"#) { m in
            m[4].isEmpty ? "\(m[1]) \(m[2]), verse \(m[3])" : "\(m[1]) \(m[2]), verses \(m[3]) through \(m[4])"
        }
    }

    private static func minutes(_ mm: String) -> String {
        guard let n = Int(mm), n > 0 else { return "" }
        return n < 10 ? " oh \(words(n))" : " \(words(n))"
    }

    // MARK: Apostrophes

    /// Contractions as reference Kokoro says them. The engine never looks up a word containing an
    /// apostrophe, so each becomes a placeholder word ("qqisnt") with its own pronunciation.
    static let contractions: [String: String] = [
        "aren't": "ˌɑɹnt",
        "can't": "kˈænt",
        "couldn't": "kˈʊdᵊnt",
        "didn't": "dˈɪdᵊnt",
        "doesn't": "dˈʌzᵊnt",
        "don't": "dˈOnt",
        "hadn't": "hˈædᵊnt",
        "hasn't": "hˈæzᵊnt",
        "haven't": "hˈævᵊnt",
        "he'll": "hil",
        "he's": "hiz",
        "here's": "hˈɪɹz",
        "i'd": "ˌId",
        "i'll": "ˌIl",
        "i'm": "ˌIm",
        "i've": "ˌIv",
        "isn't": "ˈɪzᵊnt",
        "it'll": "ˈɪTᵊl",
        "it's": "ɪts",
        "let's": "lˈɛts",
        "must've": "mˈʌstəv",
        "she'd": "ʃid",
        "shouldn't": "ʃˈʊdᵊnt",
        "someone's": "sˈʌmwˌʌnz",
        "something's": "sˈʌmθˌɪŋz",
        "that's": "ðˈæts",
        "there's": "ðˈɛɹz",
        "they'd": "ðAd",
        "they'll": "ðAl",
        "they're": "ðɛɹ",
        "they've": "ðAv",
        "wasn't": "wˈʌzᵊnt",
        "we'd": "wid",
        "we'll": "wil",
        "we're": "wɪɹ",
        "we've": "wiv",
        "weren't": "wˌɜɹnt",
        "what's": "wˌʌts",
        "who's": "hˌuz",
        "won't": "wˈOnt",
        "wouldn't": "wˈʊdᵊnt",
        "you'd": "jud",
        "you'll": "jul",
        "you're": "jʊɹ",
        "you've": "juv"
    ]

    /// Pronunciations for the placeholder words this file writes; added to the engine at load.
    static var placeholderPronunciations: [String: String] {
        var out: [String: String] = [:]
        for (word, ipa) in contractions { out[placeholder(word)] = ipa }
        for h in heteronymTable { out[h.verbKey] = h.verb; out[h.otherKey] = h.other }
        out["qqa"] = "ɐ"
        out["qqan"] = "ɐn"
        return out
    }

    private static func placeholder(_ contraction: String) -> String {
        "qq" + contraction.filter(\.isLetter).lowercased()
    }

    private static func apostrophes(_ s: String) -> String {
        replace(s, #"\b([A-Za-z]+)'([A-Za-z]+)\b|\b([A-Za-z]+s)'(?=\W|$)"#) { m in
            if !m[3].isEmpty { return m[3] }                          // parents' → parents
            let word = m[0].lowercased()
            if contractions[word] != nil { return placeholder(word) }  // isn't → qqisnt
            // God's → Gods (a possessive sounds just like the plural); other unknowns lose the mark.
            return m[1] + m[2]
        }
    }

    // MARK: Words spelled alike, said differently

    private struct Heteronym {
        let word: String
        let verb: String   // as a verb
        let other: String  // as a noun or adjective
        var verbKey: String { "qqhv" + word }
        var otherKey: String { "qqho" + word }
    }

    private static let heteronymTable: [Heteronym] = [
        .init(word: "live", verb: "lˈɪv", other: "lˈIv"),
        .init(word: "lives", verb: "lˈɪvz", other: "lˈIvz"),
        .init(word: "close", verb: "klˈOz", other: "klˈOs"),
        .init(word: "use", verb: "jˈuz", other: "jˈus"),
        .init(word: "tear", verb: "tˈɛɹ", other: "tˈɪɹ"),
        .init(word: "tears", verb: "tˈɛɹz", other: "tˈɪɹz"),
        .init(word: "wound", verb: "wˈWnd", other: "wˈund"),
        .init(word: "present", verb: "pɹizˈɛnt", other: "pɹˈɛzᵊnt"),
        .init(word: "abuse", verb: "əbjˈuz", other: "əbjˈus"),
        .init(word: "excuse", verb: "ɪkskjˈuz", other: "ɪkskjˈus"),
        .init(word: "record", verb: "ɹəkˈɔɹd", other: "ɹˈɛkəɹd"),
        .init(word: "content", verb: "kəntˈɛnt", other: "kˈɑntɛnt"),
    ]

    /// Picks verb or noun/adjective sounds from the sentence's grammar (Apple's on-device tagger).
    private static func heteronyms(_ s: String) -> String {
        let table = Dictionary(uniqueKeysWithValues: heteronymTable.map { ($0.word, $0) })
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = s
        var out = ""
        var last = s.startIndex
        tagger.enumerateTags(in: s.startIndex..<s.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            guard let h = table[s[range].lowercased()] else { return true }
            // "Content" as an adjective ("be content") is said like the verb.
            let verbish = tag == .verb || (h.word == "content" && tag == .adjective)
            out += s[last..<range.lowerBound] + (verbish ? h.verbKey : h.otherKey)
            last = range.upperBound
            return true
        }
        return out + s[last...]
    }

    // MARK: Pieces short enough to say in one breath

    /// About 48 letters fit in the engine's five-second window. Longer sentences are cut at the
    /// most natural point (punctuation, then before "and", "but", "who"…, then before "in", "of"…),
    /// as evenly as possible, so a pause never lands in the middle of a phrase.
    static func pieces(_ sentence: String, limit: Int = 46) -> [String] {
        let text = sentence.trimmingCharacters(in: .whitespaces)
        guard text.count > limit else { return text.isEmpty ? [] : [text] }
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.count > 1 else { return [text] }
        let joiners: Set<String> = ["and", "but", "or", "so", "because", "that", "which", "who", "whom", "when",
                                    "while", "if", "as", "until", "since", "where", "though", "although", "yet"]
        let preps: Set<String> = ["in", "of", "for", "with", "without", "into", "through", "to", "from", "on",
                                  "at", "by", "before", "after", "about", "than", "like", "over", "under"]
        var best: (score: Double, cut: Int)?
        let total = Double(text.count)
        var leftLen = 0
        for i in 1..<words.count {
            leftLen += words[i - 1].count + (i > 1 ? 1 : 0)
            let rightLen = text.count - leftLen - 1
            guard leftLen >= 8, rightLen >= 8 else { continue }
            let prev = words[i - 1], next = words[i].lowercased().trimmingCharacters(in: .punctuationCharacters)
            let rank: Double = prev.last.map { ",;:—–".contains($0) } == true ? 3
                : joiners.contains(next) ? 2 : preps.contains(next) ? 1 : 0
            let balance = 1 - abs(Double(leftLen) - Double(rightLen)) / total
            let score = rank * 2 + balance
            if best == nil || score > best!.score { best = (score, i) }
        }
        guard let cut = best?.cut else { return [text] }
        return pieces(words[..<cut].joined(separator: " "), limit: limit)
            + pieces(words[cut...].joined(separator: " "), limit: limit)
    }

    private static let spell: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    /// twenty-four → twenty-fourth
    private static func ordinal(_ n: Int) -> String {
        let w = words(n)
        let irregular = ["one": "first", "two": "second", "three": "third", "five": "fifth",
                         "eight": "eighth", "nine": "ninth", "twelve": "twelfth"]
        let parts = w.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        guard let lastWord = parts.last else { return w }
        let fixed = irregular[lastWord] ?? (lastWord.hasSuffix("y") ? String(lastWord.dropLast()) + "ieth" : lastWord + "th")
        return String(w.dropLast(lastWord.count)) + fixed
    }

    private static func words(_ n: Int) -> String {
        spell.string(from: NSNumber(value: n)) ?? String(n)
    }

    /// Regex replace where the closure gets the whole match and its groups.
    private static func replace(_ s: String, _ pattern: String, _ with: ([String]) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let groups = (0..<m.numberOfRanges).map { i -> String in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            out += with(groups)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}
