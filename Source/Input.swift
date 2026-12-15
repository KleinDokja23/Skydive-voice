import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision

enum SourceMode:String, CaseIterable {
    case overlay = "On-screen notes"
    case access = "Text events"
    var granted: Bool {
        switch self {
        case .overlay: return CGPreflightScreenCaptureAccess()
        case .access: return AXIsProcessTrusted()
        }
    }
    var permission: String { self == .overlay ? "Screen Recording" : "Accessibility" }
    func request() {
        switch self {
        case .overlay: _ = CGRequestScreenCaptureAccess()
        case .access:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        }
    }
    func openSettings() {
        let suffix = self == .overlay ? "ScreenCapture" : "Accessibility"
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_"+suffix) {NSWorkspace.shared.open(url)}
    }
}

struct Reading {
    var text:String
    var message:String
    var valid = true
    static let missing = Reading(text:"",message:"Open Skydive to begin")
    static let waiting = Reading(text:"",message:"Waiting for a reply")
}

enum Recognizer {
    // Composite only the isolated transparent window. The desktop is never a background.
    static func flatten(_ image:CGImage) -> CGImage {
        let width=image.width,height=image.height
        guard let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return image}
        let bounds=CGRect(x:0,y:0,width:width,height:height)
        c.setFillColor(gray:0.44,alpha:1);c.fill(bounds)
        c.draw(image,in:bounds)
        return c.makeImage() ?? image
    }
    static func read(_ image:CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-GB","en-US"]
        request.usesLanguageCorrection = true
        request.minimumTextHeight=0.003
        try VNImageRequestHandler(cgImage:flatten(image),options:[:]).perform([request])
        let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        var lines=[String]()
        for obs in observations {
            guard let item=obs.topCandidates(1).first, item.confidence >= 0.38,
                  let text=Words.candidate(Words.filtered(item.string)) else {continue}
            if text != lines.last {lines.append(text)}
        }
        return lines.joined(separator:" ")
    }
}

// All capture targets are checked against the bundle identifiers of the native Skydive apps.
// No full-display filter, screen coordinates, private chat stores or input monitoring.
actor SkydiveReader {
    static let ids:Set<String>=["com.openai.sky.dive","com.openai.sky.dive.agent"]
    private var cache:[CGWindowID:(Int,String)]=[:]

    func poll(mode:SourceMode, includeLauncher:Bool) async -> Reading {
        if Task.isCancelled {return .waiting}
        let apps = Self.ids.flatMap{NSRunningApplication.runningApplications(withBundleIdentifier:$0)}
        if apps.isEmpty {cache.removeAll();return .missing}
        switch mode {
        case .access: return accessible(apps)
        case .overlay:
            do {return try await visual(includeLauncher:includeLauncher)}
            catch {return Reading(text:"",message:"Capture unavailable. Check access or reopen the app.",valid:false)}
        }
    }
    private func visual(includeLauncher:Bool) async throws -> Reading {
        let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        let targets=content.windows.filter { w in
            guard let id=w.owningApplication?.bundleIdentifier, Self.ids.contains(id),
                  w.isOnScreen,w.frame.width>=34,w.frame.height>=12 else {return false}
            let title=w.title ?? ""
            if Words.key(title)=="skydive launcher" {return includeLauncher}
            return Words.isResponseWindow(title)
        }
        cache=cache.filter{ key,_ in targets.contains(where:{$0.windowID==key}) }
        if targets.isEmpty {return .waiting}
        var messages=[String](), succeeded=false
        for w in targets.prefix(10).reversed() {
            try Task.checkCancellation()
            do {
                let filter=SCContentFilter(desktopIndependentWindow:w)
                let cfg=SCStreamConfiguration()
                let scale=min(2.0,3000/max(w.frame.width,w.frame.height))
                cfg.width=max(16,Int(w.frame.width*scale))
                cfg.height=max(16,Int(w.frame.height*scale))
                cfg.showsCursor=false
                cfg.ignoreShadowsSingleWindow=true
                cfg.includeChildWindows=false
                let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg)
                try Task.checkCancellation()
                let text = try autoreleasepool { () throws ->String in
                    if let pixels=image.dataProvider?.data, let ptr=CFDataGetBytePtr(pixels) {
                        var hash=Hasher()
                        hash.combine(image.width);hash.combine(image.height)
                        hash.combine(bytes:UnsafeRawBufferPointer(start:ptr,count:CFDataGetLength(pixels)))
                        let h=hash.finalize()
                        if let last=cache[w.windowID],last.0==h {return last.1}
                        let result=try Recognizer.read(image)
                        cache[w.windowID]=(h,result)
                        return result
                    }
                    return try Recognizer.read(image)
                }
                succeeded=true
                if !text.isEmpty && !messages.contains(text) {messages.append(text)}
            } catch is CancellationError {throw CancellationError()}
            catch {continue} // A short-lived overlay can disappear while capturing.
        }
        if !succeeded {return Reading(text:"",message:"Waiting for a readable window",valid:false)}
        return Reading(text:messages.joined(separator:" "),message:messages.isEmpty ? "Waiting for a reply" : "Skydive text detected")
    }

    private func attr(_ element:AXUIElement,_ name:String) -> CFTypeRef? {
        var out:CFTypeRef?
        if AXUIElementCopyAttributeValue(element,name as CFString,&out) == .success {return out}
        return nil
    }
    private func field(_ element:AXUIElement,_ name:String)->String {
        if let object=attr(element,name) {
            if let s=object as? String {return s}
            if let s=object as? NSAttributedString {return s.string}
        }
        return ""
    }
    private func collect(_ e:AXUIElement,_ depth:Int,_ remaining:inout Int,_ lines:inout [String]) {
        guard depth<16,remaining>0,!Task.isCancelled else {return}
        remaining-=1
        let role=field(e,"AXRole")
        if ["AXButton","AXMenu","AXMenuBar","AXTextField","AXSecureTextField","AXComboBox","AXPopUpButton","AXCheckBox","AXToolbar","AXSlider"].contains(role) {return}
        if role=="AXTextArea" {
            var editable:DarwinBoolean=false
            guard AXUIElementIsAttributeSettable(e,"AXValue" as CFString,&editable) == .success,!editable.boolValue,
                  field(e,"AXDescription") != "Instructions" else {return}
        }
        if ["AXStaticText","AXHeading","AXTextArea"].contains(role) {
            let s=field(e,"AXValue")
            let desc=s.isEmpty ? field(e,"AXDescription") : s
            let text=desc.isEmpty ? field(e,"AXTitle") : desc
            let t=Words.filtered(text)
            if !t.isEmpty,t != lines.last {lines.append(t)}
            return
        }
        let children=attr(e,"AXChildren") as? [AXUIElement] ?? []
        if children.isEmpty && role=="AXGroup" {
            let t=Words.filtered(field(e,"AXDescription"))
            if !t.isEmpty,t != lines.last {lines.append(t)}
        }
        for child in children where remaining>0 {collect(child,depth+1,&remaining,&lines)}
    }
    private func accessible(_ apps:[NSRunningApplication]) -> Reading {
        var lines=[String](), budget=280
        for app in apps where !app.isTerminated {
            let element=AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element,0.18)
            let windows=attr(element,"AXWindows") as? [AXUIElement] ?? []
            for w in windows.reversed() {
                let name=field(w,"AXTitle")
                if Words.key(name) != "skydive launcher" && !Words.isResponseWindow(name) {continue}
                collect(w,0,&budget,&lines)
            }
        }
        return Reading(text:lines.joined(separator:" "),message:lines.isEmpty ? "Waiting for accessible text" : "Skydive text detected")
    }
}

extension Recognizer {
    static func sample() -> CGImage {
        let ctx=CGContext(data:nil,width:920,height:156,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray:0.06,alpha:0.95)
        ctx.fill(CGRect(x:30,y:27,width:846,height:102))
        let str=NSAttributedString(string:"Voice check complete.",attributes:[.font:NSFont.systemFont(ofSize:48,weight:.medium),.foregroundColor:NSColor.white])
        ctx.textPosition=CGPoint(x:62,y:60)
        CTLineDraw(CTLineCreateWithAttributedString(str),ctx)
        return ctx.makeImage()!
    }
}
