import Foundation
import SwiftUI
import CoreGraphics

@main struct GlassEnvelopeTest {
    // Use the two shipping chart widths. Move the inlet, charging battery and
    // outlet through one complete emission without sleeping or changing macOS.
    static func verifyDisclosureLight(width:Double) {
        func paths(_ amount:Double) -> FlowPulsePaths {
            let inlet=width-43-(width/2-19)*amount
            var p=FlowPulsePaths()
            p.inlet=inlet
            p.routes=["input","battery","chip"]
            p.chargingPath="battery"
            p.receiverEdges["battery"]=inlet
            if amount>=0.035 {p.receiverEdges["chip"]=width-44.2*amount}
            return p
        }
        func emit(_ p:FlowPulsePaths) -> EmittedFlowPacket {
            let hub=p.inlet!+24
            let g=FlowTransitGeometry(leading:44.2,hub:hub,trailing:max(hub+19,p.outlet ?? 0),
                                      width:min(113,(p.inlet!-44.2)*1.13))
            return EmittedFlowPacket(paths:p,transit:g)
        }
        let open=paths(1), closed=paths(0)
        let full=emit(open)
        let chargingTime=full.arrivals["battery"]!
        precondition(abs(full.transit.wave(at:chargingTime)!-(open.inlet!-full.transit.width*0.18))<0.08)
        precondition(full.arrivals["chip"]==full.transit.arrives(at:open.outlet!))
        var early=emit(closed)
        early.follow(open,elapsed:0.62)
        precondition(early.arrivals["chip"]==early.transit.arrives(at:open.outlet!))
        var late=emit(closed)
        late.follow(open,elapsed:2.03)
        precondition(late.arrivals["chip"]==nil && !late.routes.contains("chip"))
        var lost=emit(open), unplugged=closed
        unplugged.routes.remove("chip")
        lost.follow(unplugged,elapsed:0.65)
        lost.follow(open,elapsed:0.90)
        precondition(!lost.routes.contains("chip") && lost.arrivals["chip"]==nil)

        // Begin either gesture on every frame. A flash that already reached
        // a receiver cannot be rescheduled by a fold or a quick reversal.
        let fps=60.0
        let duration=0.4, turn=7.0/fps
        let atTurn=FlowStageTiming.revealDestinations(turn/duration)
        var lo=0.0, hi=1.0
        for _ in 0..<20 {
            let t=(lo+hi)/2
            if FlowStageTiming.revealDestinations(t)<1-atTurn {lo=t}else{hi=t}
        }
        let returnPhase=(lo+hi)/2
        for opening in [false,true] {
            for toggle in 0...Int(FlowStageTiming.active*fps) {
                for reverse in [false,true] {
                    var packet:EmittedFlowPacket?
                    var first=[String:Double]()
                    var previousHub:CGFloat?
                    var previousOutlet:CGFloat?
                    for i in Int(FlowStageTiming.prime*fps)...Int(FlowStageTiming.active*fps) {
                        let t=Double(i)/fps
                        let since=Double(i-toggle)/fps
                        let fraction=reverse && since>turn
                            ? 1-FlowStageTiming.revealDestinations(returnPhase+(since-turn)/duration)
                            : FlowStageTiming.revealDestinations(since/duration)
                        let p=paths(opening ? fraction:1-fraction)
                        if packet==nil {packet=emit(p)}
                        packet!.follow(p,elapsed:t)
                        let sent=packet!
                        precondition(sent.routes.contains("input"))
                        if let x=sent.transit.wave(at:t) {
                            // The moving glass must not catch and replay the same crest.
                            let entry=x+sent.hubShift-p.inlet!
                            if let last=previousHub {precondition(entry>=last-1e-7)}
                            if entry >= -sent.transit.width/2 {previousHub=entry}
                            if let edge=p.outlet, sent.routes.contains("chip"){
                                let exit=x+sent.outletShift-edge
                                if let last=previousOutlet {precondition(exit>=last-1e-7)}
                                if exit >= -sent.transit.width/2 {previousOutlet=exit}
                            }
                        }
                        for (id,arrival) in sent.arrivals where t>=arrival && first[id]==nil {
                            first[id]=arrival
                        }
                        for (id,arrival) in first {precondition(sent.arrivals[id]==arrival)}
                    }
                    precondition(first["battery"] != nil)
                }
            }
        }
    }

    static func main() {
        for width in [272.0,322.0] {verifyDisclosureLight(width:width)}
        print("Pulse continuity, single delivery, late reveal and physical route removal passed")
        let e=FlowGlassEnvelope.self
        let end=e.duration
        precondition(e.source(-0.02)==0 && e.source(end)==0 && e.receiver(-0.02)==0 && e.receiver(end)==0)
        precondition(e.build != e.send && abs(e.source(e.build)-1)<1e-10)
        precondition(abs(e.source(e.build+e.settle)-e.contactLevel)<1e-12 && e.contactLevel>=0.86)
        precondition(e.source(e.build+e.settle+0.08)>0.64)
        precondition(abs(e.receiver(e.send)-e.contactLevel)<1e-12)
        precondition(abs(e.receiver(e.send+e.settle)-1)<1e-12)
        for i in 1..<1000 {
            let t=end*Double(i)/1000
            let s=e.source(t),r=e.receiver(t)
            precondition((0...1).contains(s) && (0...1).contains(r))
            precondition(abs(r-e.source(end-t))<1e-12)
            let dt=0.00001
            if t<e.build-dt {precondition(e.source(t+dt)>s)}
            if t>e.build+dt && t<end-dt {precondition(e.source(t+dt)<s)}
        }
        // Join slopes: generation, settle, and send do not kink or step.
        for t in [0,e.build,e.build+e.settle,end] {
            let d=1e-6
            let left=(e.source(t)-e.source(t-d))/d
            let right=(e.source(t+d)-e.source(t))/d
            precondition(abs(left-right)<1e-4 && abs(left)<1e-4 && abs(right)<1e-4)
        }
        for (length,width) in [(185.0,76.6),(235.0,104.9),(93.0,46.0),(500.0,113.0)] {
            let g=FlowTransitGeometry(leading:44.2,hub:44.2+length/2,trailing:44.2+length,width:width)
            let t=g.handoff(at:g.leading)
            precondition(abs(g.wave(at:t)!-(g.leading-g.width*0.085))<0.075)
            precondition(t>e.build+e.settle && t<g.arrives(at:g.trailing) && g.arrives(at:g.trailing)+e.duration<FlowStageTiming.active)
            let l=g.crestTime(at:g.leading), r=g.crestTime(at:g.trailing)
            let start=t-e.build-e.settle, arrival=g.arrives(at:g.trailing)
            // Mirror the full response about the brightest point of each
            // sweep, including the rise and the tail on both sides.
            for ms in -750...750 {
                let delta=Double(ms)/1000
                precondition(abs(e.source(l-delta-start)-e.receiver(r+delta-arrival))<1e-10)
            }
            for edge in [g.leading,g.trailing] {
                precondition(abs(g.wave(at:g.crestTime(at:edge))!+g.width*0.01-edge)<0.1)
            }
        }
        let frame=CGRect(x:12,y:8,width:44,height:40)
        let delayed=GlassResponseCue(id:"late",role:.consumer,beginsAt:1.747,handsOffAt:nil,
                                     seamX:frame.minX,frame:frame,mask:Path(frame))
        precondition(delayed.endsAt==FlowStageTiming.active)
        precondition(abs(delayed.amount(at:delayed.peakAt)-1)<1e-9)
        precondition(delayed.amount(at:delayed.endsAt-0.001)<1e-5 && delayed.amount(at:delayed.endsAt)==0)
        func raster(_ role:GlassResponseCue.Role,_ time:Double,_ color:ColorScheme = .dark)->[Int] {
            let w=68,h=56
            let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                space:PowerOpticalSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            let cue=GlassResponseCue(id:"audit",role:role,beginsAt:0,handsOffAt:nil,
                                     seamX:frame.maxX,frame:frame,mask:Path(frame))
            GlassNodeResponsePainter(cues:[cue],elapsed:time,appearance:color).draw(in:ctx)
            let pix=ctx.data!.assumingMemoryBound(to:UInt8.self)
            return [14,32,53].flatMap { x in
                [10,25,46].map { Int(pix[($0*w+x)*4+3]) }
            }
        }
        let dark=raster(.input,e.build), light=raster(.input,e.build,.light)
        for (a,b) in zip(dark[0...2],dark[6...8]) {precondition(abs(a-b)<=1)} // CoreGraphics alpha quantization, no lateral hotspot
        precondition(dark.max()!<=65 && dark.max()!>=62) // .25 historical peak, not +18%
        for (a,b) in zip(dark,light){precondition(abs(Double(a)*0.85-Double(b))<1.4)}
        for t in stride(from:0.005,to:e.duration,by:0.005) {
            let a=raster(.input,t),b=raster(.consumer,e.duration-t)
            for (u,v) in zip(a,b) {precondition(abs(Double(u)*0.96-Double(v))<=1.7)}
        }
        precondition(raster(.consumer,e.duration).allSatisfy{$0==0})
        var footer=BalanceReadoutState(),ribbon=BalanceReadoutState()
        footer.update("18.48 W",routeRevision:1,allowsRolling:true)
        ribbon.update("18.5 W",routeRevision:1,allowsRolling:true)
        let initial=footer.epoch
        footer.update("18.68 W",routeRevision:1,allowsRolling:true)
        ribbon.update("18.6 W",routeRevision:1,allowsRolling:true)
        precondition(footer.epoch==initial && ribbon.epoch==initial)
        footer.update("22.48 W",routeRevision:2,allowsRolling:true)
        ribbon.update("22.5 W",routeRevision:2,allowsRolling:true)
        precondition(footer.epoch==initial+1 && ribbon.epoch==initial+1)
        footer.update("22.48 W",routeRevision:3,allowsRolling:true)
        precondition(footer.epoch==initial+2)
        let cases=[("—","5.00 W"),("0.00 W","2.88 W"),("3.50 W","<0.01 W"),
                   ("−8.01 W","+8.01 W"),("10.48 W","10.86 %")]
        for (old,new) in cases {
            var label=BalanceReadoutState()
            label.update(old,routeRevision:1,allowsRolling:true)
            let revision=label.epoch
            label.update(new,routeRevision:1,allowsRolling:true)
            precondition(label.text==new && label.epoch==revision+1)
        }
        var active=BalanceReadoutState()
        active.update("10.48 W",routeRevision:1,allowsRolling:true)
        let rolling=active.epoch
        // Retarget the same native transition with new rapidly sampled values.
        active.update("10.58 W",routeRevision:1,allowsRolling:true)
        active.update("10.69 W",routeRevision:1,allowsRolling:true)
        precondition(active.epoch==rolling && active.text=="10.69 W")
        active.update("10.71 W",routeRevision:1,allowsRolling:false)
        precondition(active.epoch==rolling+1 && active.text=="10.71 W")
        precondition(PowerNumberToken("−19,07 W",separator:",")?.value == -19.07)
        precondition(PowerNumberToken("١٣٫٢٥ W",separator:"٫")?.value == 13.25)
        precondition(PowerNumberToken("≥ 0,52 W",separator:",")?.head == "≥ ")
        precondition(PowerNumberToken("<0,01 W",separator:",") == nil)
        precondition(PowerNumberToken("12,34 W",separator:".") == nil)
        var french=BalanceReadoutState()
        french.update("10,48 W",routeRevision:7,allowsRolling:true,separator:",")
        let stable=french.epoch
        french.update("10,49 W",routeRevision:7,allowsRolling:true,separator:",")
        precondition(french.epoch==stable)
        french.update("10,86 W",routeRevision:7,allowsRolling:true,separator:",")
        precondition(french.epoch==stable)
        french.update("10.87 W",routeRevision:7,allowsRolling:true,separator:".")
        precondition(french.epoch==stable+1)
        let multi:[(String,String,String)]=[("9.99 W","10.00 W","."),("9.99 W","10.0 W","."),("12.48 W","13.23 W","."),("19.18 W","20.18 W","."),
                    ("99.99 W","100.0 W","."),("10.48 W","10.86 W","."),("−64.57 W","−71.42 W","."),
                    ("٩٩٪؜","١٠٠٪؜","٫"),("80 %","76 %",","),("≈ 26.51 W","≈ 38.40 W",".")]
        for (a,b,sep) in multi{
            precondition(PowerNumberToken.roll(from:a,to:b,separator:sep) == .native)
        }
        precondition(PowerNumberToken.roll(from:"31.2 °C",to:"31.3 °C",separator:".") == .native)
        precondition(PowerNumberToken.roll(from:"57 分鐘",to:"58 分鐘",separator:".") == .native)
        precondition(PowerNumberToken.roll(from:"57 minutes",to:"1 hour 0 minutes",separator:".") == .replace)
        precondition(PowerNumberToken.roll(from:"12,34 W",to:"12.35 W",separator:",") == .replace)
        precondition(PowerNumberToken.roll(from:"10 W · 20%",to:"15 W · 25%",separator:".") == .replace)
        precondition(PowerNumberToken("٨٠٪؜",separator:"٫")?.tail == "٪؜")
        precondition(PowerNumberToken("٣٠٫٢ °C",separator:"٫")?.value == 30.2)
        print("Regional watts, percentage, temperature, duration and native multi-digit transition policy passed")
        print("Atomic route/sign/unknown replacement, unchanged unit and stable native retargeting on a retained residual")
        print("public v1.0.1 source and receiver mirror, native vertical light and visible seam passed")
    }
}
