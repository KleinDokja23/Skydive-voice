import Foundation
import Darwin

enum NeuralEngine:String, CaseIterable, Identifiable {
    case paradee="Paradee",kokoro="Kokoro"
    var id:String { rawValue.lowercased() }
    var size:String {self == .paradee ? "8.5 MB" : "354 MB"}
    var voices:[String] {
        self == .paradee ? ["bm_fable","bf_isabella"] : ["bm_george","bm_fable","bm_daniel","bm_lewis","bf_isabella"]
    }
    func label(_ v:String)->String {rawValue+" · "+String(v.dropFirst(3)).capitalized}
    func key(_ v:String)->String {id+":"+v}
    static var root:URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/JarvisVoice/Neural-v1",isDirectory:true)
    }
    static var python:URL {root.appendingPathComponent("runtime/bin/python")}
    static func script(_ name:String)->URL? {Bundle.main.url(forResource:name,withExtension:"py")}
    var available:Bool {
        let files=self == .kokoro ? ["installed","kokoro-v1.0.onnx","voices-v1.0.bin"] : ["installed","paradee_int8.onnx","config.json","tokenizer.json"]
        return FileManager.default.isExecutableFile(atPath:Self.python.path) && files.allSatisfy {
            FileManager.default.fileExists(atPath:Self.root.appendingPathComponent(id+"/"+$0).path)
        }
    }
    static func hasVoice(_ value:String)->Bool {
        allCases.contains { e in e.voices.contains(where:{e.key($0)==value}) && e.available }
    }

    func install(report:@escaping(String)->Void,done:@escaping(Bool)->Void) {
        let engine=self
        DispatchQueue.global(qos:.utility).async {
            guard let script=Self.script("Install") else {DispatchQueue.main.async{done(false)};return}
            let process=Process(), output=Pipe()
            process.executableURL=URL(fileURLWithPath:"/usr/bin/python3")
            process.arguments=["-I","-u",script.path,engine.id]
            process.standardInput=FileHandle.nullDevice;process.standardOutput=output
            do {
                try FileManager.default.createDirectory(at:Self.root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let url=Self.root.appendingPathComponent("setup.log")
                FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600])
                let log=try FileHandle(forWritingTo:url)
                defer {try? log.close()}
                process.standardError=log
                try process.run()
                while true {
                    let data=output.fileHandleForReading.availableData
                    if data.isEmpty { break }
                    if let message=String(data:data,encoding:.utf8)?.split(separator:"\n").last {
                        let line=String(message)
                        DispatchQueue.main.async{report(line)}
                    }
                }
                process.waitUntilExit()
                let success=process.terminationStatus==0 && engine.available
                DispatchQueue.main.async{done(success)}
            } catch {DispatchQueue.main.async{done(false)}}
        }
    }
}

// A single Python process serves framed requests over anonymous pipes.
// Starting a new utterance does not require loading the weights again.
final class NeuralSpeech: @unchecked Sendable {
    private let serial=DispatchQueue(label:"JarvisVoice.inference",qos:.userInitiated)
    private var child:Process?
    private var writer:FileHandle?
    private var reader:FileHandle?
    enum Fault:Error {case offline,invalidAudio}
    private func ensureProcess() throws {
        if child?.isRunning==true {return}
        discard()
        guard let script=NeuralEngine.script("Speak") else {throw Fault.offline}
        let p=Process(),input=Pipe(),output=Pipe()
        p.executableURL=NeuralEngine.python
        p.arguments=["-I","-u",script.path]
        p.standardInput=input;p.standardOutput=output;p.standardError=FileHandle.nullDevice
        p.environment=["PATH":"/usr/bin:/bin:/usr/sbin:/sbin","LANG":"en_US.UTF-8",
                       "HOME":FileManager.default.homeDirectoryForCurrentUser.path,
                       "TMPDIR":NSTemporaryDirectory()]
        p.currentDirectoryURL=NeuralEngine.root
        _=fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
        try p.run()
        child=p;writer=input.fileHandleForWriting;reader=output.fileHandleForReading
    }
    private func discard() {
        try? writer?.close()
        try? reader?.close()
        if let task=child,task.isRunning {task.terminate()}
        reader=nil;writer=nil;child=nil
    }
    private func receive(_ size:Int,from h:FileHandle,until end:TimeInterval) throws -> Data {
        var data=Data();data.reserveCapacity(size)
        var ev=pollfd(fd:h.fileDescriptor,events:Int16(POLLIN),revents:0)
        while data.count<size {
            let remaining=end-ProcessInfo.processInfo.systemUptime
            guard remaining>0, Darwin.poll(&ev,1,Int32(remaining*1000))>0,
                  let part=try h.read(upToCount:min(32768,size-data.count)),!part.isEmpty else {throw Fault.offline}
            data.append(part)
        }
        return data
    }
    func render(_ text:String,_ settings:Vocal,complete:@escaping(Data?)->Void) {
        serial.async { [self] in
            do {
                try ensureProcess()
                guard let writer,let reader else {throw Fault.offline}
                var req=try JSONSerialization.data(withJSONObject:["text":text,"speed":settings.speed,"voice":settings.name])
                req.append(10)
                try writer.write(contentsOf:req)
                let end=ProcessInfo.processInfo.systemUptime+25
                let header=try receive(8,from:reader,until:end)
                let n=header.withUnsafeBytes {Int(UInt32(littleEndian:$0.loadUnaligned(as:UInt32.self)))}
                let hz=header.withUnsafeBytes {Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)))}
                guard n>0,n<=11520000,n%4==0,hz==24000 else {throw Fault.invalidAudio}
                let pcm=try receive(n,from:reader,until:end)
                var samples=[Float](repeating:0,count:n/4)
                _=samples.withUnsafeMutableBytes {pcm.copyBytes(to:$0)}
                let rate=Double(hz)
                let trimmed=Signal.phrased(samples,hz:rate)
                let result=Signal.render(trimmed,hz:rate,colour:settings.colour*0.66)
                complete(Signal.wave(result,hz:rate))
            } catch {discard();complete(nil)}
        }
    }
}
