import Foundation

enum Words {
    static func replace(_ pattern: String, in text: String, with value: String) -> String {
        text.replacingOccurrences(of: pattern, with: value, options: .regularExpression)
    }
    static func trim(_ s: String) -> String {
        replace(#"\s+"#, in: s, with: " ").trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func key(_ s: String) -> String {
        trim(replace(#"[^\p{L}\p{N}]+"#, in:s.lowercased(),with:" "))
    }
    static let controls:Set<String> = [
        "control computer","skydive","skydive launcher","skydive composer backdrop","skydive composer drag",
        "speak to skydive","stop skydive","stop and hide composer","voice unavailable","microphone muted","unmute microphone",
        "starting voice","cancel voice connection","dismiss usage notice","expand voice input","instructions","ask skydive",
        "send","pause","resume","stop","listening","thinking","working","connecting","reconnecting","paused","type to skydive",
        "click to speak","copy","copy text","close","close note","erase this drawing","erase drawings in this window",
        "checking this action for safety","action blocked by auto review","continue setup","out of usage","skydive is unavailable",
        "command shift period to stop","usage limit","drag to move","dismiss","done listening","mute microphone","start voice"
    ]
    // Status toasts are often split into independent OCR lines. Match whole UI
    // phrases only. A real answer explaining how to mute a mic must pass.
    static func isMicNotice(_ raw:String) -> Bool {
        let k=key(raw)
        guard k.count <= 110 else {return false}
        if ["mic","microphone","mute","unmute","muted","unmuted","mic muted","mic unmuted",
            "mic on","mic off","voice on","voice off","listening","not listening","listening now",
            "start listening","stop listening","voice paused","microphone access is off",
            "microphone access is on","microphone muted","microphone unmuted",
            "microphone on","microphone off","voice connected","voice disconnected"].contains(k) {return true}
        guard k.contains("mic") || k.contains("mut") || k.contains("listen") else {return false}
        let core = replace(#"^(?:(?:skydive|jarvis|[a-z0-9]|status|audio|voice|notification) )?(?:(?:your|the) )?"#,in:k,with:"")
        let normal = replace(#" (?:d|cmd d|command d|click to (?:un)?mute|press (?:command |cmd )?d to (?:un)?mute)$"#,in:core,with:"")
        if normal.range(of:#"^(?:(?:mic(?:rophone)?|input|you|you re|you ve|i ve|i m|you have|voice input) )?(?:(?:is|was|has been|are|re|s|ve) )?(?:now )?(?:turned |switched )?(?:un ?mut(?:e|ed)|mut(?:e|ed)|off|on|disabled|enabled|listening|not listening|active|inactive)(?: (?:your |the )?mic(?:rophone)?)?$"#,options:.regularExpression) != nil {return true}
        return normal.range(of:#"^(?:(?:click|tap|press(?: (?:cmd|command))?(?: d)?) to )?(?:un ?mute|mute)(?: (?:your |the )?mic(?:rophone)?)?$"#,options:.regularExpression) != nil
    }
    static func filtered(_ value:String) -> String {
        let parts = value.components(separatedBy:.newlines).flatMap {
            $0.components(separatedBy:" • ").flatMap { $0.components(separatedBy:" | ") }
        }
        return parts.compactMap { candidate($0) }.joined(separator:" ")
    }
    static func isResponseWindow(_ name: String) -> Bool {
        let n = key(name)
        return !["skydive launcher","skydive composer backdrop","skydive composer drag","skydive settings","preferences","settings","welcome to skydive","skydive setup","skydive feedback","skydive shortcut","send feedback","skydive diagnostics","skydive session log"].contains(n)
    }
    static func candidate(_ s:String) -> String? {
        let line = trim(s)
        let k = key(line)
        guard !k.isEmpty, !isMicNotice(line), !controls.contains(k), !k.hasPrefix("out of usage until "),
              !k.hasPrefix("finish signing in to chatgpt"), !k.hasPrefix("skydive uses your chatgpt account"),
              line.range(of:#"(?i)^\s*(?:you|user|instructions?|your prompt)\s*:"# , options:.regularExpression) == nil
        else { return nil }
        return line
    }
    static func speech(_ s:String) -> String {
        var x = replace(#"(?is)```.*?(?:```|$)"#,in:s,with:" Code block. ")
        x = replace(#"\[([^\]]+)\]\(https?://[^\)]+\)"#,in:x,with:"$1")
        x = replace(#"(?i)\b(?:https?://|www\.)\S+"#,in:x,with:"link")
        x = replace(#"(?im)^\s*(?:assistant|skydive)\s*:\s*"#,in:x,with:"")
        x = replace(#"(?m)^\s*(?:#{1,6}\s+|[-•>]\s+)"#,in:x,with:"")
        x = replace(#"(\*\*|__|`|~~|\[\[|\]\])"#,in:x,with:"")
        x = replace(#"(?i)\bJ\.?A\.?R\.?V\.?I\.?S\b"#,in:x,with:"Jarvis")
        for (symbol,word) in [("⌘"," Command "),("⇧"," Shift "),("⌥"," Option "),("⌃"," Control "),("↩"," Return "),("→"," then "),("…",", ")] {
            x = x.replacingOccurrences(of:symbol,with:word)
        }
        return trim(x)
    }
    // Keep the first utterance short. Prefer sentence and word boundaries.
    static func chunks(_ s:String, limit:Int = 230) -> [String] {
        var result:[String] = []
        var tail = s[...]
        while tail.count > limit {
            let region = tail.prefix(limit)
            // Avoid treating decimal points and punctuation inside words as pauses.
            let gaps=region.indices.filter { idx in
                guard region[idx].isWhitespace,idx>region.startIndex else {return false}
                return region.distance(from:region.startIndex,to:idx)>limit/5
            }
            let sentence=gaps.last(where:{".!?".contains(region[region.index(before:$0)])})
            let clause=gaps.last(where:{",:;—".contains(region[region.index(before:$0)])})
            let cut=sentence ?? clause ?? gaps.last ?? region.index(before:region.endIndex)
            result.append(trim(String(tail[...cut])))
            tail = tail[tail.index(after:cut)...].drop(while: { $0.isWhitespace })
        }
        if !tail.isEmpty { result.append(trim(String(tail))) }
        return result.filter{!$0.isEmpty}
    }
}

// The tracker has no dependency on the screen, speech service or wall clock.
// An empty frame is distinct from a failed capture. Only the former clears old text.
struct ReplyTracker {
    private var pending = ""
    private var since = 0.0
    private var lastNonempty = -100.0
    private var accepted = ""
    private var seen: [(String,Double)] = []
    private var initial = true

    mutating func update(_ value:String, at now: Double) -> String? {
        let text = Words.filtered(value)
        let k = Words.key(text)
        defer { initial = false }
        if k.isEmpty {
            pending = ""
            if now - lastNonempty > 1.1 { accepted = ""; seen.removeAll() }
            return nil
        }
        lastNonempty = now
        if initial { // A note already open when the user enables reading is not a new reply.
            accepted = text
            seen = [(k,now)]
            return nil
        }
        if pending != text { pending = text; since = now; return nil }
        let complete = text.last.map { ".!?…”。".contains($0) } ?? false
        guard now-since >= (complete ? 0.085 : 0.235) else { return nil }
        seen.removeAll { now - $0.1 > 18 }
        let old = Words.key(accepted)
        if old == k || seen.contains(where:{$0.0==k}) { return nil }
        let oldWords = old.split(separator:" "), newWords = k.split(separator:" ")
        if oldWords.starts(with:newWords), newWords.count >= 3 { return nil }
        var speak = text
        if !old.isEmpty {
            if text.hasPrefix(accepted) {
                speak = String(text.dropFirst(accepted.count))
            } else {
                var overlap = min(oldWords.count, newWords.count)
                while overlap > 0 && !oldWords.suffix(overlap).elementsEqual(newWords.prefix(overlap)) { overlap -= 1 }
                if overlap == oldWords.count || overlap >= 3 {
                    // Use original word spans so punctuation and contractions survive.
                    let spans = try! NSRegularExpression(pattern:#"[\p{L}\p{N}]+"#)
                    let matches = spans.matches(in:text,range:NSRange(text.startIndex...,in:text))
                    if overlap < matches.count, let range = Range(matches[overlap].range,in:text) { speak = String(text[range.lowerBound...]) }
                    else { return nil }
                } else if newWords.count >= 6, newWords.count == oldWords.count,
                          zip(newWords,oldWords).filter({$0 != $1}).count <= 1,
                          newWords.last == oldWords.last, newWords.last(where:{Int($0) != nil}) == oldWords.last(where:{Int($0) != nil}) {
                    // Suppress a one-word OCR wobble in a longer, otherwise unchanged line.
                    return nil
                }
            }
        }
        accepted = text
        seen.append((k,now))
        if seen.count > 30 { seen.removeFirst() }
        let cleaned = Words.speech(speak)
        return Words.key(cleaned).isEmpty ? nil : cleaned
    }
}

// One short, in-memory echo check lets an announcement or a direct reply
// take precedence over a subsequent rendering of that answer.
struct EchoGuard {
    private var last:[(String,Double)] = []
    mutating func remember(_ text:String, at t:Double) {
        last.removeAll {t - $0.1 > 12}
        let k=Words.key(Words.speech(text))
        if !k.isEmpty {last.append((k,t))}
        if last.count > 10 {last.removeFirst()}
    }
    mutating func matches(_ text:String, at t:Double) -> Bool {
        last.removeAll {t - $0.1 > 12}
        let k=Words.key(Words.speech(text))
        return last.contains {$0.0==k || (k.count>=18 && $0.0.hasPrefix(k+" "))}
    }
    mutating func clear() {last.removeAll()}
}
