import Foundation

enum Signal {
    // Two-pole filters for the voice band, retuned to the actual sample rate.
    private struct Filter {
        let b0:Float, b1:Float, b2:Float, a1:Float, a2:Float
        var z1:Float=0, z2:Float=0
        init(_ frequency:Double,_ hz:Double,_ q:Double,boost:Double?=nil) {
            let w=2*Double.pi*min(frequency,0.44*hz)/hz
            let c=cos(w), a=sin(w)/(2*q)
            if let gain=boost {
                let scale=pow(10,gain/40)
                let d=1+a/scale
                b0=Float((1+a*scale)/d);b1=Float(-2*c/d);b2=Float((1-a*scale)/d)
                a1=Float(-2*c/d);a2=Float((1-a/scale)/d)
            } else {
                let d=1+a
                b0=Float((1+c)/(2*d));b1=Float(-(1+c)/d);b2=b0
                a1=Float(-2*c/d);a2=Float((1-a)/d)
            }
        }
        mutating func process(_ x:Float)->Float {
            let y=x*b0+z1
            z1=x*b1-y*a1+z2
            z2=x*b2-y*a2
            return y
        }
    }

    // Keep the consonants clear without emphasising hiss. A quiet, filtered
    // reflection adds colour without the amplitude modulation of the first preset.
    static func render(_ samples:[Float], hz:Double, colour:Double) -> [Float] {
        guard hz >= 8000, !samples.isEmpty else {return samples}
        let amount=Float(max(0,min(1,colour)))
        var rumble=Filter(68,hz,0.707)
        var warmth=Filter(190,hz,0.81,boost:2.1)
        var boxy=Filter(790,hz,1.04,boost:-1.25)
        var detail=Filter(2870,hz,0.89,boost:1.35)
        let split=Float(1-exp(-2*Double.pi*min(4400,hz*0.35)/hz))
        let attack=Float(1-exp(-1/(hz*0.006)))
        let release=Float(1-exp(-1/(hz*0.145)))
        let hissAttack=Float(1-exp(-1/(hz*0.0015)))
        let hissRelease=Float(1-exp(-1/(hz*0.036)))
        var body:Float=0,level:Float=0,hiss:Float=0,reflected:Float=0
        let tap=Int(hz*0.015)
        let fade=max(1,Int(hz*0.003))
        var out=[Float](repeating:0,count:samples.count)
        for i in samples.indices {
            let x=samples[i].isFinite ? samples[i] : 0
            let tone=detail.process(boxy.process(warmth.process(rumble.process(x))))
            body += split*(tone-body)
            let high=tone-body
            let h=abs(high)
            hiss += (h>hiss ? hissAttack : hissRelease)*(h-hiss)
            let tame=min(Float(0.40),max(0,(hiss-0.020)*5.5))
            let clean=tone-tame*high
            let power=clean*clean
            level += (power>level ? attack : release)*(power-level)
            let rms=sqrt(max(0,level))
            let gain:Float=1.13/sqrt(1+max(0,rms-0.115)*5.2)
            let delayed:Float = i>=tap ? samples[i-tap] : 0
            reflected += 0.31*(delayed-reflected)
            let wet=clean*gain+0.072*reflected*amount
            var value=x+amount*(wet-x)
            if abs(value)>0.72 {
                let soft:Float=0.72+0.18*tanh((abs(value)-0.72)/0.18)
                value=value<0 ? -soft : soft
            }
            let ramp=Float(min(fade,i,samples.count-i-1))/Float(fade)
            out[i]=value*ramp
        }
        return out
    }

    // Remove only excess boundary silence. Pauses inside sentences stay intact.
    static func phrased(_ pcm:[Float],hz:Double)->[Float] {
        guard let start=pcm.firstIndex(where:{abs($0)>0.0012}),
              let end=pcm.lastIndex(where:{abs($0)>0.0012}) else {return pcm}
        let lo=max(0,start-Int(hz*0.028)), hi=min(pcm.count,end+1+Int(hz*0.14))
        return Array(pcm[lo..<hi])
    }

    static func wave(_ samples:[Float], hz:Double) -> Data {
        var data=Data()
        func ascii(_ s:String) {data.append(contentsOf:s.utf8)}
        func int<T:FixedWidthInteger>(_ n:T) { var n=n.littleEndian; withUnsafeBytes(of:&n) {data.append(contentsOf:$0)} }
        ascii("RIFF"); int(UInt32(36+samples.count*2)); ascii("WAVEfmt "); int(UInt32(16))
        int(UInt16(1)); int(UInt16(1)); int(UInt32(hz)); int(UInt32(hz*2)); int(UInt16(2)); int(UInt16(16))
        ascii("data"); int(UInt32(samples.count*2))
        let pcm=samples.map { Int16(max(-1,min(1,$0))*32767).littleEndian }
        pcm.withUnsafeBytes { data.append(contentsOf:$0) }
        return data
    }
}
