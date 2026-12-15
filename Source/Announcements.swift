import AppKit
import ApplicationServices

// macOS delivers these events directly from a cooperating application.
// Registration is limited to Skydive, without a system-wide observer.
@MainActor final class AnnouncementReader {
    private var observers:[pid_t:AXObserver]=[:]
    private var known:Set<pid_t>=[]
    var receive:((String)->Void)?
    func refresh() {
        let ids=Set(SkydiveReader.ids.flatMap {NSRunningApplication.runningApplications(withBundleIdentifier:$0)}.map(\.processIdentifier))
        for pid in known.subtracting(ids) {
            if let ob=observers.removeValue(forKey:pid) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(ob),.commonModes)
            }
        }
        for pid in ids.subtracting(known) {
            var raw:AXObserver?
            let result=AXObserverCreateWithInfoCallback(pid,{ _,_,notification,info,context in
                guard let context,notification as String == "AXAnnouncementRequested",
                      let value=(info as NSDictionary)["AXAnnouncementKey"] else {return}
                let text = (value as? String) ?? (value as? NSAttributedString)?.string ?? ""
                let content=Words.filtered(text)
                guard !content.isEmpty else {return}
                MainActor.assumeIsolated {
                    let receiver=Unmanaged<AnnouncementReader>.fromOpaque(context).takeUnretainedValue()
                    receiver.receive?(content)
                }
            },&raw)
            guard result == .success,let observer=raw else {continue}
            let element=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element,0.15)
            if AXObserverAddNotification(observer,element,"AXAnnouncementRequested" as CFString,Unmanaged.passUnretained(self).toOpaque()) == .success {
                CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
                observers[pid]=observer
            }
        }
        known=ids
    }
    func stop() {
        for ob in observers.values {CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(ob),.commonModes)}
        observers.removeAll(); known.removeAll()
    }
}
