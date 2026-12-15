import AVFoundation
import Foundation

struct Vocal: Equatable {
    var name: String
    var speed: Double
    var colour: Double
    static let voices:[AVSpeechSynthesisVoice] = {
        let en = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en") && $0.identifier.hasPrefix("com.apple.voice.") && !$0.voiceTraits.contains(.isPersonalVoice)
        }
        return en.sorted { a,b in
            if (a.name == "Daniel") != (b.name == "Daniel") { return a.name == "Daniel" }
            if (a.language == "en-GB") != (b.language == "en-GB") {return a.language == "en-GB"}
            if a.quality != b.quality {return a.quality.rawValue > b.quality.rawValue}
            return a.name < b.name
        }
    }()
    static var preferred:String {
        let upgraded=voices.filter { $0.language=="en-GB" && $0.quality != .default &&
            ($0.gender == .male || $0.name=="Daniel" || $0.name=="Oliver") }
        let best=upgraded.first(where:{$0.quality == .premium}) ?? upgraded.first ?? voices.first
        return best?.identifier ?? AVSpeechSynthesisVoice(language:"en-GB")?.identifier ?? ""
    }
    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        let grade = v.quality == .premium ? " · Premium" : (v.quality == .enhanced ? " · Enhanced" : "")
        return v.name + " · " + String(v.language.suffix(2)).replacingOccurrences(of:"GB",with:"UK") + grade
    }
    func utterance(_ s:String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string:s)
        u.voice = AVSpeechSynthesisVoice(identifier:name.contains(":bm_") || name.contains(":bf_") ? Self.preferred : name) ?? AVSpeechSynthesisVoice(language:"en-GB")
        u.rate = Float(0.475 * speed)
        // Leave the natural inflection intact, particularly on questions.
        let shift=s.last == "?" ? 0.035 : 0.055
        u.pitchMultiplier = Float(1.0 - shift*colour)
        u.volume = 0.94
        return u
    }
}

private final class PCMCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var samples=[Float]()
    private var rate=0.0
    private var finished=false
    func collect(_ input:AVAudioBuffer, effect:Double, done:@escaping(Data?)->Void) {
        lock.lock(); defer {lock.unlock()}
        guard !finished else {return}
        guard let buffer = input as? AVAudioPCMBuffer, buffer.frameLength > 1 else {
            finished=true
            if rate < 8000 || samples.count < 256 || !samples.contains(where:{abs($0)>0.001}) {done(nil); return}
            let pcm=samples, hz=rate
            DispatchQueue.global(qos:.userInitiated).async {
                let result=Signal.render(Signal.phrased(pcm,hz:hz),hz:hz,colour:effect)
                done(Signal.wave(result,hz:hz))
            }
            return
        }
        let n=Int(buffer.frameLength), step=buffer.stride
        rate=buffer.format.sampleRate
        if let p=buffer.floatChannelData?[0] {
            for i in 0..<n {samples.append(p[i*step])}
        } else if let p=buffer.int16ChannelData?[0] {
            for i in 0..<n {samples.append(Float(p[i*step])/32768)}
        } else if let p=buffer.int32ChannelData?[0] {
            for i in 0..<n {samples.append(Float(p[i*step])/2147483648)}
        }
    }
}

final class Speaker:NSObject,AVAudioPlayerDelegate,AVSpeechSynthesizerDelegate {
    static let sample = "Good morning, sir. All systems are online. What shall we work on today?"
    private let neural=NeuralSpeech()
    private var renderer:AVSpeechSynthesizer?
    private var direct:AVSpeechSynthesizer?
    private var player:AVAudioPlayer?
    private var sequence=0
    private var queue:[(String,Vocal)] = []
    private var sample:(Vocal,Data)?
    private var ready:(String,Vocal,Data?)?
    private var busy=false
    private var paused=false
    private var active=false
    var state:((String)->Void)?
    var health:((String)->Void)?
    func prepare(_ settings:Vocal) {
        guard !busy && !active else {return}
        render(Self.sample, settings){ [weak self] data in
            guard let self else {return}
            if let data, let audio=try? AVAudioPlayer(data:data),audio.duration>0.2 {
                self.sample=(settings,data)
                self.health?(String(format:"Voice ready · %.1f s preview",audio.duration))
            } else {
                self.health?("Using direct macOS speech")
            }
        }
    }
    func stop() {
        sequence += 1; queue.removeAll(); ready=nil
        player?.stop(); player=nil
        direct?.delegate=nil; direct?.stopSpeaking(at:.immediate); direct=nil
        renderer?.stopSpeaking(at:.immediate); renderer=nil
        busy=false; paused=false; active=false; state?("idle")
    }
    func togglePause() {
        guard active else {return}
        paused.toggle()
        if paused {
            player?.pause()
            if let direct, direct.isSpeaking {direct.pauseSpeaking(at:.immediate)}
            state?("paused")
        } else {
            if let p=player {p.play(); state?("speaking"); prefetch()}
            else if let d=direct {if d.isPaused {d.continueSpeaking()}; state?("speaking")}
            else {next()}
        }
    }
    func speak(_ text:String, settings:Vocal, interrupt:Bool) {
        if interrupt || (!active && busy) {stop()}
        queue += Words.chunks(text).map{($0,settings)}
        if !active {active=true; next()} else {prefetch()}
    }
    // Prepare just one phrase during playback to avoid gaps in longer answers.
    private func prefetch() {
        guard player != nil,!paused,!busy,ready == nil,!queue.isEmpty else {return}
        let (s,v)=queue.removeFirst()
        render(s,v){ [weak self] data in
            guard let self else {return}
            self.ready=(s,v,data)
            if self.player == nil && self.direct == nil {self.next()}
        }
    }
    private func next() {
        if paused {return}
        if let (s,v,data)=ready {
            ready=nil; play(data,s,v);return
        }
        if busy {state?("preparing");return}
        guard !queue.isEmpty else {active=false; state?("idle"); return}
        let (s,v) = queue.removeFirst()
        state?("preparing")
        if s == Self.sample, let (sv,data) = sample, sv == v {
            play(data,s,v)
        } else {
            render(s,v){ [weak self] data in self?.play(data,s,v) }
        }
    }
    private func render(_ s:String,_ v:Vocal, completion:@escaping(Data?)->Void) {
        busy=true; sequence += 1
        let current=sequence, collector=PCMCollector()
        let finish:(Data?)->Void = { [weak self] data in
            DispatchQueue.main.async {
                guard let self, self.sequence == current, self.busy else {return}
                self.busy=false; self.renderer=nil; completion(data)
            }
        }
        if v.name.hasPrefix("kokoro:") || v.name.hasPrefix("paradee:") {
            neural.render(s,v) { [weak self] data in
                DispatchQueue.main.async {
                    guard let self,self.sequence==current,self.busy else {return}
                    if let data { finish(data) }
                    else {
                        self.health?("Neural voice unavailable · using macOS")
                        self.busy=false
                        let backup=Vocal(name:Vocal.preferred,speed:v.speed,colour:v.colour)
                        self.render(s,backup,completion:completion)
                    }
                }
            }
            return
        }
        let synth=AVSpeechSynthesizer()
        renderer=synth
        synth.write(v.utterance(s)){ buffer in collector.collect(buffer,effect:v.colour,done:finish) }
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in
            guard let self, self.sequence == current, self.busy else {return}
            self.renderer?.stopSpeaking(at:.immediate)
            finish(nil)
        }
    }
    private func play(_ data:Data?,_ text:String,_ v:Vocal) {
        if let data, let p=try? AVAudioPlayer(data:data),p.duration>0.05 {
            player=p; p.delegate=self; p.volume=0.87
            if paused {return}
            if p.play() { state?("speaking"); prefetch(); return }
            player=nil
        }
        if paused {queue.insert((text,v),at:0);return}
        health?("Direct speech · effect unavailable")
        let synth=AVSpeechSynthesizer()
        direct=synth; synth.delegate=self
        synth.speak(v.utterance(text)); state?("speaking")
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.player === player else {return}
            if !flag { self.health?("Check your sound output") }
            self.player=nil; self.next()
        }
    }
    func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            guard let self,self.direct === synthesizer else {return}
            self.direct=nil; self.next()
        }
    }
    func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didCancel utterance: AVSpeechUtterance) {
        speechSynthesizer(synthesizer,didFinish:utterance)
    }
}
