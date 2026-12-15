import AppKit

@MainActor final class DirectBox: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    static let instructions = """
    For spoken replies, press Control+Option+K once and wait for the “Jarvis Voice — Direct reply” window. If it does not open, click Direct reply in Jarvis Voice. Only if its “Reply to speak” field is focused, enter the answer as one line there and press Return once. Never type the answer into another app. Do not also draw that reply on screen. Skip microphone mute and unmute notices. If the field does not appear, reply normally.
    """
    private var previous:NSRunningApplication?
    private let box = NSPanel(contentRect:NSRect(x:0,y:0,width:494,height:120),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    private let textField=NSTextField()
    private let speak=NSButton()
    private var prepared=false
    var onReply:((String)->Void)?
    func present() {
        if !prepared {setup()}
        if !box.isVisible {
            previous=NSWorkspace.shared.frontmostApplication
            textField.stringValue=""
            box.center()
        }
        NSApp.activate(ignoringOtherApps:true)
        box.makeKeyAndOrderFront(nil)
        box.makeFirstResponder(textField)
        textField.selectText(nil)
    }
    private func setup() {
        prepared=true
        box.title="Jarvis Voice — Direct reply"
        box.isFloatingPanel=true;box.level = .floating
        box.isReleasedWhenClosed=false;box.hidesOnDeactivate=true
        box.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        box.appearance=NSAppearance(named:.darkAqua);box.delegate=self
        box.backgroundColor=NSColor(red:0.052,green:0.080,blue:0.120,alpha:1)
        textField.frame=NSRect(x:18,y:63,width:458,height:34)
        textField.bezelStyle = .roundedBezel
        textField.font = .systemFont(ofSize:16)
        textField.placeholderString="Reply to speak"
        textField.setAccessibilityLabel("Reply to speak")
        textField.usesSingleLineMode=true
        textField.delegate=self; textField.target=self; textField.action = #selector(submit)
        box.contentView?.addSubview(textField)
        let note=NSTextField(labelWithString:"Return to speak   ·   Esc to cancel")
        note.textColor = .secondaryLabelColor
        note.frame=NSRect(x:21,y:24,width:290,height:20)
        box.contentView?.addSubview(note)
        speak.title="Speak";speak.bezelStyle = .rounded;speak.keyEquivalent="\r"
        speak.frame=NSRect(x:364,y:15,width:115,height:36)
        speak.target=self;speak.action = #selector(submit)
        box.contentView?.addSubview(speak)
        box.initialFirstResponder=textField
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector)->Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {dismiss();return true}
        if selector == #selector(NSResponder.insertNewline(_:)) {submit();return true}
        return false
    }
    @objc private func submit() {
        guard box.isVisible else {return}
        let line=(textField.currentEditor()?.string ?? textField.stringValue)
        guard !Words.trim(line).isEmpty else {return}
        dismiss()
        onReply?(line)
    }
    func windowWillClose(_ notification: Notification) {textField.stringValue="";previous=nil}
    private func dismiss() {
        let app=previous
        previous=nil;box.orderOut(nil);textField.stringValue=""
        if let app,app.processIdentifier != ProcessInfo.processInfo.processIdentifier, !app.isTerminated {
            app.activate(options:[])
        }
    }
}
