// Copyright 2026 Amit Prasad. Licensed under the Apache License 2.0: see LICENSE and NOTICE.
// Lets the teleprompter follow your voice: Ear turns the microphone into words (on this Mac only), Follower finds those words in the script.
import Speech
import NaturalLanguage

/// Knows how far you are in the script. It copes with misheard words, words you add or skip, skipped lines, and lines you say again.
struct Follower {
    let words: [String], ranges: [NSRange]; var at = 0                        // at: the word you say next
    init(_ text: String) {
        let t = text as NSString, r = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}\\p{M}'’]+").matches(in: text, range: NSRange(location: 0, length: t.length)).map(\.range)
        ranges = r; words = r.map { Self.plain(t.substring(with: $0)) }
    }
    static func plain(_ s: String) -> String { String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }
    static func same(_ a: String, _ b: String) -> Bool {
        if a == b { return true }; let x = Array(a), y = Array(b), n = min(x.count, y.count); guard n >= 4, abs(x.count - y.count) <= 3 else { return false }
        if zip(x, y).prefix(while: ==).count >= max(4, n - 1) { return true }               // build, building
        var row = Array(0...y.count); for i in 1...x.count { var old = row[0]; row[0] = i; for j in 1...y.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, old + (x[i - 1] == y[j - 1] ? 0 : 1)); old = up } }
        return row[y.count] <= (n > 7 ? 2 : 1)
    }
    /// How many of the last words heard line up with the script when the last one is script word `e`.
    private func hits(_ h: ArraySlice<String>, endingAt e: Int) -> Int {
        var i = h.endIndex - 1, j = e, good = 0, bad = 0; guard Self.same(h[i], words[j]) else { return 0 }
        while i >= h.startIndex, j >= 0, bad < 3 {
            if Self.same(h[i], words[j]) { good += 1; i -= 1; j -= 1 } else { bad += 1; if i > h.startIndex, Self.same(h[i - 1], words[j]) { i -= 1 } else if j > 0, Self.same(h[i], words[j - 1]) { j -= 1 } else { i -= 1; j -= 1 } } }
        return good
    }
    mutating func hear(_ heard: [String]) {
        let all = heard.suffix(9).map(Self.plain).filter { !$0.isEmpty }; guard !all.isEmpty, !words.isEmpty else { return }
        var best = (score: 0.0, to: at)
        for drop in 0...min(1, all.count - 1) {                               // the newest word is often still half heard: also try without it
            let h = all.dropLast(drop).suffix(8)
            for e in max(0, at - 60)..<min(words.count, at + 45) {
                let n = hits(h, endingAt: e), move = e + 1 - at, need = move == 0 || move == 1 ? 1 : move < 0 ? 4 : move <= 3 ? 2 : move <= 12 ? 3 : 4
                guard n >= need else { continue }
                let score = Double(n) - Double(abs(move)) * (move < 0 ? 0.03 : 0.02) - Double(drop) * 0.6; if score > best.score { best = (score, e + 1) } } }
        at = best.to
    }
}

/// Speech recognition that never leaves the Mac. It gets the same sound as the recording.
final class Ear {
    private let lock = NSLock(); private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, recogniser: SFSpeechRecognizer?, round = 0, quick = 0, past: [String] = [], now: [String] = [], hints: [String] = []
    var heard: (([String]) -> Void)?, gaveUp: ((String) -> Void)?

    static var mayAsk: Bool { Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil }
    /// Your Mac's language when the script is written in it, otherwise the script's own language.
    static func recogniser(for text: String) -> SFSpeechRecognizer? {
        let n = NLLanguageRecognizer(); n.processString(text); let l = n.dominantLanguage?.rawValue, mine = Locale.current
        let tries = (l == nil || mine.language.languageCode?.identifier == l ? [mine] : []) + SFSpeechRecognizer.supportedLocales().filter { $0.language.languageCode?.identifier == l ?? "en" }.sorted { $0.identifier > $1.identifier }
        return tries.lazy.compactMap { SFSpeechRecognizer(locale: $0) }.first { $0.supportsOnDeviceRecognition }
    }
    func start(_ text: String, with r: SFSpeechRecognizer) { stop(); recogniser = r; quick = 0; past = []; now = []; var seen = Set<String>(); hints = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 4 && seen.insert($0).inserted }.prefix(100).map { $0 }; listen() }
    func stop() { round += 1; lock.lock(); let r = request; request = nil; lock.unlock(); r?.endAudio(); task?.cancel(); task = nil }
    func feed(_ s: CMSampleBuffer) { lock.lock(); let r = request; lock.unlock(); r?.appendAudioSampleBuffer(s) }
    private func listen() {
        let r = SFSpeechAudioBufferRecognitionRequest(); r.requiresOnDeviceRecognition = true; r.shouldReportPartialResults = true; r.taskHint = .dictation; r.contextualStrings = hints
        round += 1; let mine = round, began = Date(); lock.lock(); request = r; lock.unlock()
        task = recogniser?.recognitionTask(with: r) { [weak self] result, error in DispatchQueue.main.async { guard let self, self.round == mine else { return }
            if let w = result?.bestTranscription.formattedString.split(whereSeparator: \.isWhitespace).map(String.init), !w.isEmpty {
                if w.count + 2 < self.now.count { self.past = Array((self.past + self.now).suffix(9)) }                 // it started a fresh sentence
                self.now = w; self.heard?(Array((self.past + w).suffix(9))) }
            if error != nil || result?.isFinal == true {     // a long silence ends a round: start the next one
                self.past = Array((self.past + self.now).suffix(9)); self.now = []; self.quick = Date().timeIntervalSince(began) < 1 ? self.quick + 1 : 0; self.stop()
                if self.quick > 4 { self.gaveUp?(error?.localizedDescription ?? "it stopped listening") } else { let next = self.round; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if self.round == next { self.listen() } } } } } }
    }
}
