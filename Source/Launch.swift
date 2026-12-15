import AppKit
import SwiftUI
import Carbon.HIToolbox

@MainActor final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    let model=Model()
    lazy var inbox=DirectBox()
    var window:NSWindow!
    var item:NSStatusItem!
    var hotkeys=[EventHotKeyRef]()
    var eventHandler:EventHandlerRef?
    func applicationDidFinishLaunching(_ notification:Notification) {
        model.openDirect={ [weak self] in self?.openInbox() }
        inbox.onReply={ [weak self] s in self?.model.receive(s,explicit:true) }
        let view=NSHostingView(rootView:Panel(m:model))
        window=NSWindow(contentRect:NSRect(origin:.zero,size:view.fittingSize),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.contentView=view
        window.title="Jarvis Voice";window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        window.appearance=NSAppearance(named:.darkAqua)
        window.backgroundColor=NSColor(red:0.052,green:0.080,blue:0.120,alpha:1)
        window.isMovableByWindowBackground=true;window.isReleasedWhenClosed=false
        window.center()
        let main=NSMenu()
        let appMenu=NSMenu()
        let itemRoot=NSMenuItem()
        main.addItem(itemRoot); itemRoot.submenu=appMenu
        appMenu.addItem(withTitle:"Show Jarvis Voice",action:#selector(show),keyEquivalent:"0").target=self
        let shortcut=appMenu.addItem(withTitle:"Direct reply",action:#selector(openInbox),keyEquivalent:"k")
        shortcut.target=self;shortcut.keyEquivalentModifierMask=[.control,.option]
        appMenu.addItem(withTitle:"Hide Jarvis Voice",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:"Quit Jarvis Voice",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=NSMenu(title:"Edit")
        let editRoot=NSMenuItem();main.addItem(editRoot);editRoot.submenu=edit
        edit.addItem(withTitle:"Cut",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"Copy",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"Paste",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let wm=NSMenu(title:"Window")
        let wmRoot=NSMenuItem();main.addItem(wmRoot);wmRoot.submenu=wm
        wm.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        wm.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        NSApp.mainMenu=main
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"waveform.circle",accessibilityDescription:"Jarvis Voice")
        item.button?.toolTip="Jarvis Voice"
        let menu=NSMenu();menu.delegate=self;item.menu=menu
        bindKeys()
        show()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self] in self?.model.testDevices() }
    }
    func bindKeys() {
        var event=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let result=InstallEventHandler(GetApplicationEventTarget(), { _,e,_ in
            guard let e else {return OSStatus(eventNotHandledErr)}
            var code=EventHotKeyID()
            let status=GetEventParameter(e,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&code)
            guard status==noErr,code.signature==0x4A565331 else {return OSStatus(eventNotHandledErr)}
            let id=code.id
            DispatchQueue.main.async {
                guard let d=NSApp.delegate as? AppDelegate else {return}
                if id==1 {d.model.clipboard()} else if id==3 {d.openInbox()} else {d.model.stop()}
            }
            return noErr
        },1,&event,nil,&eventHandler)
        guard result==noErr else {model.keysAvailable=false;model.directKey=false;return}
        for (key,id) in [(kVK_ANSI_J,1),(kVK_ANSI_Period,2),(kVK_ANSI_K,3)] {
            var ref:EventHotKeyRef?
            let result=RegisterEventHotKey(UInt32(key),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x4A565331,id:UInt32(id)),GetApplicationEventTarget(),0,&ref)
            if result == noErr,let ref { hotkeys.append(ref) }
            else if id==3 {model.directKey=false}
            else {model.keysAvailable=false}
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func action(_ text:String,_ fn:Selector) {menu.addItem(withTitle:text,action:fn,keyEquivalent:"").target=self}
        action("Show Jarvis Voice",#selector(show))
        action((model.auto || model.waiting) ? "Turn off Auto-read":"Turn on Auto-read",#selector(toggle))
        menu.addItem(.separator())
        if model.state != "idle" {
            action(model.state == "paused" ? "Resume":"Pause",#selector(pause))
            action("Stop speech   ⌃⌥.",#selector(stop))
        }
        if model.canRead {action("Read visible reply",#selector(read))}
        if model.hasLast {action("Replay",#selector(replay))}
        action(model.directKey ? "Direct reply   ⌃⌥K" : "Direct reply",#selector(openInbox))
        action("Read clipboard   ⌃⌥J",#selector(pasteText))
        menu.addItem(.separator())
        action("Quit Jarvis Voice",#selector(quit))
    }
    @objc func openInbox() {inbox.present()}
    @objc func show() {NSApp.activate(ignoringOtherApps:true);window.makeKeyAndOrderFront(nil)}
    @objc func toggle() {if model.auto || model.waiting {model.off()} else {show();model.enable()}}
    @objc func stop() {model.stop()}
    @objc func pause() {model.pause()}
    @objc func read() {model.readVisible()}
    @objc func replay() {model.replay()}
    @objc func pasteText() {model.clipboard()}
    @objc func quit() {NSApp.terminate(nil)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {show();return false}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationWillTerminate(_ notification:Notification) {
        model.off()
        for h in hotkeys {UnregisterEventHotKey(h)}
        if let h=eventHandler {RemoveEventHandler(h)}
    }
}
@main struct Launch {
    @MainActor static func main() {
        let app=NSApplication.shared
        let delegate=AppDelegate()
        app.delegate=delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {app.run()}
    }
}
