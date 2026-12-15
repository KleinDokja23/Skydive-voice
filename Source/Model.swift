import SwiftUI
import AVFoundation

@MainActor final class Model:ObservableObject {
    private let speaker=Speaker()
    private let announcements=AnnouncementReader()
    private var immediate=EchoGuard()
    private var regular=EchoGuard()
    var openDirect:(()->Void)?
    @Published var directKey=true
    @Published var engines=NeuralEngine.allCases.filter{$0.available}
    @Published var installing:NeuralEngine?
    @Published var installNote=""
    @Published var installFailed=false
    func install(_ engine:NeuralEngine) {
        guard installing == nil else {return}
        installing=engine;installFailed=false;installNote="Starting setup…"
        engine.install(report:{ [weak self] text in self?.installNote=text },done:{ [weak self] ok in
            guard let self else {return}
            self.installing=nil
            self.engines=NeuralEngine.allCases.filter{$0.available}
            if ok {
                self.installNote=engine.rawValue+" installed on this Mac"
                self.voice=engine.key(engine.voices[0])
                self.audioInfo="Use Preview voice to hear "+engine.label(engine.voices[0])
            } else {
                self.installFailed=true
                if !self.installNote.hasPrefix("Failed") {self.installNote="Setup stopped. Check your connection or setup log."}
            }
        })
    }
    func revealSetup() { NSWorkspace.shared.open(NeuralEngine.root) }
    private var loop:Task<Void,Never>?
    private var resetMessage:Task<Void,Never>?
    private var last=""
    private var current=""
    private var lastSpoken:TimeInterval = -100
    private let defaults=UserDefaults.standard
    @Published var auto=false
    @Published var waiting=false
    @Published var hasLast=false
    @Published var canRead=false
    @Published var status="Manual mode"
    @Published var mode:SourceMode = .overlay {didSet {defaults.set(mode.rawValue,forKey:"mode")}}
    @Published var includeLauncher=false
    @Published var voice=Vocal.preferred {didSet {defaults.set(voice,forKey:"voice")}}
    @Published var speed=1.10 {didSet {defaults.set(speed,forKey:"speed")}}
    @Published var colour=0.62 {didSet {defaults.set(colour,forKey:"colour")}}
    @Published var state="idle"
    @Published var audioInfo="Preparing the local voice…"
    @Published var ocrInfo="Testing on a sample note…"
    @Published var tip=""
    @Published var keysAvailable=true
    var sound:Vocal {Vocal(name:voice,speed:speed,colour:colour)}
    var title:String {
        if state=="speaking" {return "Speaking"}
        if state=="paused" {return "Paused"}
        if state=="preparing" {return "Preparing voice"}
        if waiting {return "Permission needed"}
        return auto ? "Following Skydive" : "Ready to speak"
    }
    var subtitle:String {
        if !tip.isEmpty {return tip}
        if waiting {return "Enable Jarvis Voice in "+mode.permission+"."}
        if auto {return status}
        return "Preview the voice or read copied text."
    }
    init() {
        if let v=defaults.string(forKey:"voice"),Vocal.voices.contains(where:{$0.identifier==v}) || NeuralEngine.hasVoice(v) {voice=v}
        if defaults.object(forKey:"speed") != nil {
            let bump=defaults.bool(forKey:"v11Speed") ? 0.0 : 0.10
            speed=min(1.35,max(0.75,defaults.double(forKey:"speed")+bump))
        }
        defaults.set(speed,forKey:"speed")
        defaults.set(true,forKey:"v11Speed")
        if defaults.object(forKey:"colour") != nil {colour=min(1,max(0,defaults.double(forKey:"colour")))}
        mode=SourceMode(rawValue:defaults.string(forKey:"mode") ?? "") ?? .overlay
        announcements.receive={ [weak self] text in
            guard let self,self.auto,self.mode == .access else {return}
            self.receive(text,explicit:false)
        }
        speaker.state={ [weak self] value in self?.state=value }
        speaker.health={ [weak self] value in
            self?.audioInfo=value
            if value.hasPrefix("Neural voice unavailable") {self?.announce(value)}
        }
    }
    func testDevices() {
        speaker.prepare(sound)
        let sample=Recognizer.sample()
        Task.detached(priority:.utility){ [weak self] in
            let result = try? Recognizer.read(sample)
            let success = Words.key(result ?? "")=="voice check complete"
            await self?.reportOCR(success)
        }
    }
    func reportOCR(_ success:Bool) {ocrInfo = success ? "Sample note recognised" : "Sample failed. Try Text events."}
    func restore() {voice=Vocal.preferred; speed=1.10; colour=0.62}
    func announce(_ s:String) {
        tip=s;resetMessage?.cancel()
        resetMessage=Task { [weak self] in
            try? await Task.sleep(nanoseconds:3_000_000_000)
            if !Task.isCancelled { self?.tip="" }
        }
    }
    func preview() {
        tip="";speaker.speak(Speaker.sample,settings:sound,interrupt:true)
    }
    func play(_ text:String, append:Bool=false) {
        let clean=Words.speech(String(text.prefix(20000)))
        guard !Words.key(clean).isEmpty else {announce("No readable words found.");return}
        tip="";last=clean;hasLast=true
        speaker.speak(clean,settings:sound,interrupt:!append)
    }
    func receive(_ text:String,explicit:Bool) {
        let content=Words.filtered(text)
        guard !content.isEmpty else {
            if explicit {announce("Skipped a status message.")}
            return
        }
        let now=ProcessInfo.processInfo.systemUptime
        if !explicit && (immediate.matches(content,at:now) || regular.matches(content,at:now)) {return}
        immediate.remember(content,at:now)
        play(content,append:!explicit && now-lastSpoken<25)
        lastSpoken=now
        announce(explicit ? "Direct reply received" : "Text event from Skydive")
    }
    func copyInstructions() {
        let p=NSPasteboard.general
        p.clearContents()
        if p.setString(DirectBox.instructions,forType:.string) { announce("Skydive instructions copied.") }
    }
    func clipboard() {
        let p=NSPasteboard.general
        let privateTypes=["org.nspasteboard.ConcealedType","org.nspasteboard.TransientType","org.nspasteboard.AutoGeneratedType"]
        if p.types?.contains(where:{privateTypes.contains($0.rawValue)})==true {announce("Private clipboard item skipped.");return}
        guard let s=p.string(forType:.string),!s.isEmpty else {announce("Copy a text reply first.");return}
        play(s)
    }
    func replay() {if hasLast {play(last)}}
    func readVisible() {if !current.isEmpty {play(current)}}
    func pause() {speaker.togglePause()}
    func stop() {speaker.stop()}
    func forget() {
        stop();last="";hasLast=false;immediate.clear();regular.clear()
        announce("Cleared the last spoken reply.")
    }
    func off() {
        loop?.cancel();loop=nil
        announcements.stop();regular.clear();immediate.clear();lastSpoken = -100
        auto=false;waiting=false;current="";canRead=false
        status="Manual mode";tip="";stop()
    }
    func enable() {
        off()
        let source=mode, extended=includeLauncher
        if !source.granted {
            waiting=true
            source.request()
        }
        loop=Task { [weak self] in
            while !source.granted && !Task.isCancelled {
                try? await Task.sleep(nanoseconds:1_000_000_000)
            }
            guard !Task.isCancelled else {return}
            self?.waiting=false;self?.auto=true;self?.status="Connecting to Skydive…"
            let capture=SkydiveReader()
            var track=ReplyTracker()
            var lastRefresh:Double = -100
            while !Task.isCancelled {
                if !source.granted {
                    self?.off()
                    self?.announce("Access was turned off.")
                    return
                }
                let started=ProcessInfo.processInfo.systemUptime
                if source == .access && started-lastRefresh > 1.5 {
                    self?.announcements.refresh()
                    lastRefresh=started
                }
                let value=await capture.poll(mode:source,includeLauncher:extended)
                guard !Task.isCancelled else {return}
                self?.status=value.message
                if value.valid {
                    self?.current=value.text
                    self?.canRead = !value.text.isEmpty
                    let time=ProcessInfo.processInfo.systemUptime
                    if let reply=track.update(value.text,at:time),
                       self?.immediate.matches(reply,at:time) != true,
                       self?.immediate.matches(value.text,at:time) != true {
                        self?.regular.remember(reply,at:time)
                        let continuation = (self?.lastSpoken ?? 0) + 25 > time
                        self?.play(reply,append:continuation)
                        self?.lastSpoken=time
                        if !value.text.isEmpty {self?.last=Words.speech(value.text)}
                    }
                }
                let interval:Double
                if value.message == Reading.missing.message {interval=1}
                else if !value.valid {interval=0.5}
                else if source == .access {interval=0.115}
                else {interval=value.text.isEmpty ? 0.195 : 0.135}
                let spent=ProcessInfo.processInfo.systemUptime-started
                let delay=UInt64(max(0.045,interval-spent)*1_000_000_000)
                try? await Task.sleep(nanoseconds:delay)
            }
        }
    }
}
