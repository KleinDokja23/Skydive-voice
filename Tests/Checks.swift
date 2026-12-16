import Foundation
import AppKit

@main
struct Checks {
    static func main() throws {
        var count=0
        func check(_ expr: @autoclosure () -> Bool,_ label:String) {
            guard expr() else { fatalError("Failure: "+label) }
            count+=1
        }
        check(!Words.isResponseWindow("Skydive Launcher"),"exclude composer")
        check(!Words.isResponseWindow("Skydive composer backdrop"),"exclude backdrop")
        check(!Words.isResponseWindow("Skydive composer drag"),"exclude frame")
        check(Words.isResponseWindow(""),"untitled note")
        check(Words.candidate("Control computer") == nil,"ignore placeholder")
        check(Words.candidate("LISTENING…") == nil,"ignore state")
        check(Words.candidate("You: Say hello") == nil,"ignore user prompt")
        check(Words.speech("**Open** [Settings](https://example.com) → ⌘D") == "Open Settings then Command D","clean link and symbols")
        check(Words.speech("J.A.R.V.I.S is online.")=="Jarvis is online.","natural name")
        let long=String(repeating:"First sentence. Second sentence, sir. ",count:31)
        check(Words.chunks(long).joined(separator:" ")==Words.trim(long),"chunk content")
        check(Words.chunks(String(repeating:"x",count:801)).map(\.count)==[230,230,230,111],"chunk limit")
        var t=ReplyTracker()
        func update(_ x:String,_ at:Double,_ expect:String?=nil) {
            let result=t.update(x,at:at)
            check(result==expect,"at \(at) expected \(String(describing:expect)), found \(String(describing:result))")
        }
        update("Previous note",0)
        update("Previous note",1)
        update("Previous note",2)
        update("",4)
        update("Voice",5)
        update("Voice check",5.3)
        update("Voice check complete.",5.6)
        update("Voice check complete.",6,"Voice check complete.")
        update("Voice check complete.",7)
        update("Voice check complete. Now you're ready.",8)
        update("Voice check complete. Now you're ready.",8.4,"Now you're ready.")
        update("Voice check complete.",9)
        update("Voice check complete.",9.5)
        update("Now you're ready. Give it a try.",10)
        update("Now you're ready. Give it a try.",10.5,"Give it a try.")
        update("",11)
        update("Now you're ready. Give it a try.",11.4)
        update("Now you're ready. Give it a try.",12)
        update("",14)
        update("Voice check complete.",15)
        update("Voice check complete.",15.5,"Voice check complete.")
        for mic in ["Muted", "Unmuted", "Mic muted", "Mic on", "Mic off", "🎙️ Microphone muted.",
                    "Microphone is now unmuted", "Your microphone has been muted.", "You’re muted",
                    "You are now unmuted", "Listening…", "Skydive is listening", "Mic: OFF", "MIC UNMUTED",
                    "Unmute microphone", "Mute", "Click to unmute", "Turned off microphone", "Microphone muted ⌘D",
                    "You unmuted your microphone", "Your mic is on", "Press ⌘D to unmute", "Mic muted • Click to unmute",
                    "Microphone\nMuted", "Muted.\nControl computer", "Microphone is off", "You’ve muted your microphone.",
                    "Unmute your mic", "Microphone access is off", "Voice disconnected", "Microphone unmuted."] {
            check(Words.filtered(mic).isEmpty,"mic status: "+mic)
        }
        for phrase in ["To mute your microphone, click here.", "How do I unmute?", "Your microphone is on the left.",
                       "This palette uses muted colours.", "The microphone picks up sound.", "I am listening to the recording."] {
            check(Words.filtered(phrase)==phrase,"legitimate answer: "+phrase)
        }
        check(Words.filtered("Muted\nThe timer is running.\nMicrophone unmuted")=="The timer is running.","mixed mic and reply")
        check(Words.filtered("Microphone muted • The timer is running.")=="The timer is running.","inline status")
        update("",17)
        update("Still here.",17.1)
        update("Still here.",17.20,"Still here.")
        update("Still here.\nMic muted",17.45)
        update("Still here.\nMic muted",18.05)
        update("Still here.\nMic unmuted",18.4)
        update("Still here.",18.8)
        update("",20.2)
        update("A short answer",20.4)
        update("A short answer",20.66,"A short answer")

        // Feed two stable frames per reading, just as Auto-read does.
        func revision(_ first: String, _ next: String, _ expected: String?) {
            t = ReplyTracker()
            update("", 0)
            update(first, 1)
            update(first, 1.4, first)
            update(next, 2)
            update(next, 2.4, expected)
            update(next, 3)
        }
        revision("The meeting is on Monday at noon.", "The meeting is on Tuesday at noon.",
                 "The meeting is on Tuesday at noon.")
        update("The meeting is on Monday at noon.", 4)
        update("The meeting is on Monday at noon.", 4.4, "The meeting is on Monday at noon.")
        revision("The answer is 5.", "The answer is -5.", "The answer is -5.")
        revision("The answer is 5.", "The answer is .5.", "The answer is .5.")
        revision("The answer is −5.", "The answer is 5.", "The answer is 5.")
        revision("The answer is 1", "The answer is 12.", "The answer is 12.")
        revision("It costs 3.", "It costs 3.50.", "It costs 3.50.")
        revision("Turn on the mic", "Turn on the microphone.", "Turn on the microphone.")
        revision("I can", "I can't attend.", "I can't attend.")
        revision("The first result", "The first result is -5.", "is -5.")
        revision("First part done.", "FIRST PART DONE! -2 is next.", "-2 is next.")
        revision("All clear. Check the totals.", "Check the totals. −3 is correct.", "−3 is correct.")
        revision("Hello, again.", "HELLO AGAIN!", nil)
        revision("The meeting is on Monday at noon.", "The meeting is on Monday at noon. Next item.",
                 "Next item.")
        update("The meeting is on Monday at noon.", 4)
        update("The meeting is on Monday at noon.", 4.4)
        // A transient OCR error should never be accepted.
        update("The meeting is on Tuesday at noon.", 5)
        update("The meeting is on Monday at noon. Next item.", 5.04)
        update("The meeting is on Monday at noon. Next item.", 5.5)

        var echo=EchoGuard()
        echo.remember("Ready, sir.",at:10)
        check(echo.matches("Ready sir!",at:10.8),"direct reply echo")
        check(!echo.matches("A different answer.",at:10.8),"independent answer")
        check(!echo.matches("Ready, sir.",at:23),"echo expiry")
        echo.remember("My next answer is ready.",at:24)
        check(echo.matches("My next answer is ready.",at:24.1),"duplicate event")
        echo.clear()
        check(!echo.matches("My next answer is ready.",at:24.2),"clearing echoes")
        echo.remember("The answer is 5.",at:25)
        check(!echo.matches("The answer is -5.",at:25.1),"a sign change is a correction")
        check(!echo.matches("The answer is −5.",at:25.2),"a Unicode minus changes the answer")
        let tone=(0..<22050).map {Float(0.8*sin(2*Double.pi*210*Double($0)/22050))}
        let out=Signal.render(tone,hz:22050,colour:0.62)
        check(out != tone && out.count == tone.count,"effect and duration")
        check(out.allSatisfy{abs($0)<=0.901 && $0.isFinite},"headroom")
        let wav=Signal.wave(out,hz:22050)
        check(wav.count==44144 && String(data:wav.prefix(4),encoding:.ascii)=="RIFF","audio container")
        let url=try store(wav)
        defer { try? FileManager.default.removeItem(at:url) }
        check((try? AVAudioFile(forReading:url))?.length==22050,"decodable audio")
        print("\(count) checks passed")
        if CommandLine.arguments.contains("--ocr") {
            let image=Recognizer.sample()
            let result=try Recognizer.read(image)
            print("Synthetic Skydive note:",result)
            check(Words.key(result)=="voice check complete","OCR result")
            print("Vision passed")
        }
    }
    static func store(_ wave:Data) throws -> URL {
        let path=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("Jarvis-test-\(UUID().uuidString).wav")
        try wave.write(to:path)
        return path
    }

}
import AVFoundation
