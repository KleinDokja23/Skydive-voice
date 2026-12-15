import SwiftUI

private let ice=Color(red:0.43,green:0.87,blue:0.97)
private let panel=Color(red:0.052,green:0.080,blue:0.120)
private let soft=Color(red:0.69,green:0.76,blue:0.82)

private struct Wave:View {
    let running:Bool
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/24,paused:!running)) { t in
            Canvas { ctx,size in
                let time = running ? t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1000)*5 : 0.0
                let count=65
                for i in 0..<count {
                    let x=Double(i)/Double(count-1)
                    let falloff=pow(sin(.pi*x),1.65)
                    let r=abs(cos(29*x+time)+0.54*sin(72*x-time*1.3)+0.22*sin(104*x+time))
                    let h=3+falloff*(running ? 41.5:31.0)*r
                    let rect=CGRect(x:x*(size.width-3),y:(size.height-h)/2,width:3,height:h)
                    ctx.fill(Path(roundedRect:rect,cornerRadius:1.5),with:.color(ice.opacity(0.28+0.69*falloff)))
                }
            }
        }.frame(height:76).accessibilityHidden(true)
    }
}

private struct Action:ButtonStyle {
    var primary=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .frame(maxWidth:.infinity,minHeight:36)
            .foregroundStyle(primary ? panel : Color.white)
            .background(primary ? ice : .white.opacity(0.105),in:RoundedRectangle(cornerRadius:10))
            .opacity(configuration.isPressed ? 0.62 : 1)
            .contentShape(Rectangle())
    }
}
struct Panel:View {
    @ObservedObject var m:Model
    @State private var info=false
    @State private var instructions=false
    @State private var downloads=false
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:9) {
                Image(systemName:"waveform.circle.fill").font(.system(size:27)).foregroundStyle(ice)
                VStack(alignment:.leading,spacing:1) {
                    Text("JARVIS").font(.system(size:14,weight:.bold,design:.rounded)).tracking(2.6)
                    Text("Voice for Skydive · 1.3").font(.system(size:11.5)).foregroundStyle(soft)
                }
                Spacer()
                Button { info=true } label:{Image(systemName:"info.circle").font(.system(size:17))}
                    .buttonStyle(.plain).foregroundStyle(soft).help("Setup, privacy and voice checks").accessibilityLabel("Setup and voice checks")
                    .popover(isPresented:$info,arrowEdge:.trailing){HelpPanel(m:m)}
            }
            VStack(spacing:3) {
                Wave(running:m.state=="speaking")
                Text(m.title).font(.system(size:23,weight:.semibold,design:.rounded))
                Text(m.subtitle).font(.system(size:12)).foregroundStyle(soft)
                    .multilineTextAlignment(.center).frame(height:31,alignment:.top).lineLimit(2).padding(.top,2)
            }.padding(.horizontal,7).padding(.top,4)
            HStack(spacing:9) {
                if m.state=="idle" {
                    Button {m.preview()} label:{ Label("Preview voice",systemImage:"play.fill") }.buttonStyle(Action(primary:true))
                    Button {m.clipboard()} label:{ Label("Read clipboard",systemImage:"doc.on.clipboard") }.buttonStyle(Action()).help("Speak copied text   ⌃⌥J")
                } else {
                    Button {m.pause()} label:{Label(m.state=="paused" ? "Resume":"Pause",systemImage:m.state=="paused" ? "play.fill":"pause.fill")}.buttonStyle(Action(primary:true))
                    Button {m.stop()} label:{Label("Stop",systemImage:"stop.fill")}.buttonStyle(Action()).help("Stop speech   ⌃⌥.")
                }
            }
            HStack(spacing:10) {
                Button {m.openDirect?()} label:{
                    Label("Direct reply",systemImage:"text.bubble").font(.system(size:13,weight:.medium))
                }.buttonStyle(.plain)
                if m.directKey {Text("⌃⌥K").font(.system(size:12)).foregroundStyle(soft)}
                Spacer()
                Button("Set up with Skydive"){instructions=true}.buttonStyle(.plain).foregroundStyle(ice)
                    .font(.system(size:12,weight:.medium))
                    .popover(isPresented:$instructions,arrowEdge:.trailing) {
                        VStack(alignment:.leading,spacing:11){
                            Text("Direct replies").font(.headline)
                            if m.directKey {
                                Text("Paste this into Skydive for one session or add it to Skydive’s custom instructions. The shortcut opens a local input field. Auto-read can stay off.")
                                Text(DirectBox.instructions).textSelection(.enabled).foregroundStyle(.secondary)
                                Button("Copy instructions"){ m.copyInstructions(); instructions=false }.buttonStyle(.borderedProminent).tint(ice).foregroundStyle(panel)
                            } else {
                                Text("Control–Option–K is in use. Free that shortcut and reopen Jarvis Voice, or use the Direct reply button.")
                            }
                        }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true).frame(width:280,alignment:.leading).padding(18).preferredColorScheme(.dark)
                    }
            }.padding(.top,16)
            Divider().padding(.vertical,16)
            HStack {
                Text("Auto-read Skydive").font(.system(size:14,weight:.semibold))
                Spacer()
                Toggle("Auto-read Skydive",isOn:Binding(get:{m.auto || m.waiting},set:{enabled in
                    if enabled {m.enable()} else {m.off()}
                })).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(ice)
            }
            if m.waiting {
                HStack {
                    Text("Allow Jarvis Voice, then reopen it if asked.").foregroundStyle(soft).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Button("Open Settings"){m.mode.openSettings()}.controlSize(.small)
                }.frame(height:58)
            } else {
                Picker("Read from",selection:$m.mode) {
                    ForEach(SourceMode.allCases,id:\.self) {v in Text(v.rawValue).tag(v)}
                }.labelsHidden().pickerStyle(.segmented).padding(.top,10).disabled(m.auto)
                HStack {
                    Text(m.mode == .overlay ? "Uses Screen Recording for Skydive windows only." : "Receives announcements and reads accessible text.")
                        .font(.system(size:11.5)).foregroundStyle(soft)
                    Spacer()
                }.padding(.top,7)
            }
            Divider().padding(.vertical,18)
            HStack {
                Text("Voice").font(.system(size:14,weight:.semibold))
                Spacer()
                Picker("Voice",selection:$m.voice) {
                    ForEach(m.engines){ engine in
                        ForEach(engine.voices,id:\.self){ value in
                            Text(engine.label(value)).tag(engine.key(value))
                        }
                    }
                    ForEach(Vocal.voices,id:\.identifier){v in Text(Vocal.label(v)).tag(v.identifier)}
                }.labelsHidden().frame(width:210)
            }
            HStack(spacing:7) {
                if m.installing != nil {ProgressView().controlSize(.small)}
                Text(m.installNote.isEmpty ? (m.engines.isEmpty ? "Add Kokoro or Paradee" : "On-device voices") : m.installNote)
                    .foregroundStyle(soft).font(.system(size:11.5)).lineLimit(2)
                Spacer()
                Button(m.installing != nil ? "Details" : "Voice packs") {downloads=true}
                    .buttonStyle(.plain).foregroundStyle(ice).font(.system(size:12,weight:.semibold))
                    .popover(isPresented:$downloads,arrowEdge:.trailing) { VoicePacks(m:m) }
            }.padding(.top,10)
            control("Speed",value:$m.speed,bounds:0.75...1.35,step:0.05,unit:String(format:"%.2f×",m.speed))
            control("Effect",value:$m.colour,bounds:0...1,step:0.01,unit:"\(Int((m.colour*100).rounded()))%")
            Divider().padding(.top,18).padding(.bottom,13)
            HStack(spacing:15) {
                Button("Reset voice"){m.restore()}
                Spacer()
                if m.auto {Button("Read now"){m.readVisible()}.disabled(!m.canRead)}
                Button("Replay"){m.replay()}.disabled(!m.hasLast)
                Menu {
                    Button("Speak clipboard   ⌃⌥J"){m.clipboard()}
                    Button("Clear last reply"){m.forget()}.disabled(!m.hasLast)
                    Divider()
                    Button("Quit Jarvis Voice"){NSApp.terminate(nil)}
                } label:{Image(systemName:"ellipsis.circle").font(.system(size:16))}
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("More options")
            }.buttonStyle(.plain).font(.system(size:12,weight:.medium)).foregroundStyle(soft)
        }
        .padding(.horizontal,25).padding(.top,13).padding(.bottom,20).frame(width:425)
        .background(RadialGradient(colors:[Color(red:0.063,green:0.19,blue:0.25),panel],center:UnitPoint(x:0.5,y:0.20),startRadius:8,endRadius:220))
        .foregroundStyle(.white).tint(ice).preferredColorScheme(.dark)
    }
    func control(_ label:String,value:Binding<Double>,bounds:ClosedRange<Double>,step:Double,unit:String)->some View {
        HStack(spacing:13) {
            Text(label).frame(width:50,alignment:.leading).foregroundStyle(soft)
            Slider(value:value,in:bounds,step:step).controlSize(.small).accessibilityLabel(label)
            Text(unit).monospacedDigit().frame(width:47,alignment:.trailing)
        }.font(.system(size:13)).padding(.top,13)
    }
}

struct HelpPanel:View {
    @ObservedObject var m:Model
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Setup and voice checks").font(.headline)
            Text("Choose a source, then turn on Auto-read. Approve Jarvis Voice in Privacy & Security. Leave Skydive’s answer visible briefly. Use Read now to speak text already on screen.")
            Text("On-screen notes recognises Skydive windows. Text events uses Accessibility to receive announcements when available and check read-only text. Turn off Auto-read to switch. Direct reply works without either permission.")
            Toggle("Include the launcher in visual mode",isOn:$m.includeLauncher).toggleStyle(.checkbox).disabled(m.auto || m.waiting || m.mode != .overlay)
            Text("Only try this if a reply appears inside the launcher. It can also speak your typed prompts. This option resets on quit.").foregroundStyle(.secondary)
            Divider()
            Label(m.audioInfo,systemImage:"speaker.wave.2")
            Label(m.ocrInfo,systemImage:"text.viewfinder")
            Text(m.keysAvailable ? "⌃⌥J reads the clipboard.  ⌃⌥. stops speech." : "A shortcut is in use. Use the buttons instead.")
            Text("The reader keeps text in memory and reads the clipboard only on request. After installation, speech runs locally without a microphone or internet connection. Use headphones with live voice input.").foregroundStyle(.secondary)
        }.font(.system(size:12)).fixedSize(horizontal:false,vertical:true).frame(width:298,alignment:.leading).padding(18).preferredColorScheme(.dark)
    }
}

struct VoicePacks:View {
    @ObservedObject var m:Model
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Local voice packs").font(.headline)
            Text("Choose a model. The first install also downloads a private Python runtime and speech libraries. Keep Jarvis Voice open during setup.").foregroundStyle(.secondary)
            ForEach(NeuralEngine.allCases){ e in
                Divider()
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Text(e.rawValue+" · "+e.size).fontWeight(.semibold)
                        Text(e == .paradee ? "Fable and Isabella" : "George, Fable and 3 more").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(m.engines.contains(e) ? "Reinstall" : "Install "+e.rawValue) {m.install(e)}
                        .disabled(m.installing != nil)
                }
            }
            if !m.installNote.isEmpty {
                Text(m.installNote).fontWeight(.medium)
            }
            if m.installFailed || !m.engines.isEmpty {
                Button("Show files and setup log"){m.revealSetup()}
            }
            Divider()
            Text("Setup downloads from PyPI, GitHub and Hugging Face. Model sizes exclude shared software. No account or API key. Your replies stay on this Mac for speech.").font(.system(size:11.5)).foregroundStyle(.secondary)
        }.font(.system(size:12.5)).frame(width:325,alignment:.leading).fixedSize(horizontal:false,vertical:true).padding(18).preferredColorScheme(.dark)
    }
}
