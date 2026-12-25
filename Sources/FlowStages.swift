import AppKit
import QuartzCore
import SwiftUI

// A visual clock only: neither renderer can send commands, start a new round,
// retint labels, or rewrite a measurement. A fresh source resets the timeline.
enum FlowStageTiming {
    static let prime = 0.30
    static let passage = 2.10
    static let active = 2.48
    static let rest = 0.52
    static let openingDelay = 0.28

    static func smooth(_ x:Double)->Double {
        let v=max(0,min(1,x));return v*v*(3-2*v)
    }
    private static func bezier(_ t:Double,_ a:Double,_ b:Double)->Double {
        let r=1-t
        return 3*r*r*t*a + 3*r*t*t*b + t*t*t
    }
    private static func parameter(for value:Double,_ a:Double,_ b:Double)->Double {
        guard value>0 && value<1 else {return min(1,max(0,value))}
        var lo=0.0,hi=1.0
        for _ in 0..<13 {
            let p=(lo+hi)*0.5
            if bezier(p,a,b)<value {lo=p} else {hi=p}
        }
        return (lo+hi)*0.5
    }
    static func travel(_ fraction:Double)->Double {
        bezier(parameter(for:fraction,0.714,0.211),0.121,0.888)
    }
    static func timeFraction(for distance:Double)->Double {
        bezier(parameter(for:distance,0.121,0.888),0.714,0.211)
    }
}

struct FlowTransitGeometry {
    let leading:CGFloat
    let hub:CGFloat
    let trailing:CGFloat
    let width:CGFloat
    private var pad:CGFloat {width*0.66}
    private var from:CGFloat {leading-pad}
    private var distance:CGFloat {max(1,trailing-leading+2*pad)}

    // The release is after the source has already brightened; transport still
    // travels with the approved waveform, curve, palette and vertical angle.
    func wave(at seconds:Double)->CGFloat? {
        let t=(seconds-FlowStageTiming.prime)/FlowStageTiming.passage
        guard t>=0 && t<1 else{return nil}
        return from+FlowStageTiming.travel(t)*distance
    }
    private func timeAtCenter(_ x:CGFloat)->Double {
        let progress=(x-from)/distance
        return FlowStageTiming.prime+FlowStageTiming.passage*FlowStageTiming.timeFraction(for:progress)
    }
    func arrives(at edge:CGFloat)->Double {timeAtCenter(edge-width*0.18)}
    func handoff(at entry:CGFloat)->Double {
        // Do not dab off as soon as the faint leading shoulder touches.
        // Wait until the vertical sweep is well inside its bright region at the seam.
        timeAtCenter(entry-width*0.085)
    }
}

struct EmittedFlowPacket {
    let routes:Set<String>
    let transit:FlowTransitGeometry
}

@MainActor final class FlowStageClock: ObservableObject {
    @Published private(set) var start: Double?
    @Published private(set) var packet:EmittedFlowPacket?
    private(set) var cycles=0
    private var wake: DispatchWorkItem?
    private var release: DispatchWorkItem?
    private var sourceSignature:String?
    private var currentRoutes=Set<String>()
    private var currentTransit:FlowTransitGeometry?
    private var generation=0

    func update(source:String?, routes:Set<String> = [], transit:FlowTransitGeometry? = nil) {
        currentRoutes=routes
        currentTransit=transit
        if source != sourceSignature {
            sourceSignature=source
            generation+=1
            wake?.cancel();wake=nil
            release?.cancel();release=nil
            start=nil
            packet=nil
            if source != nil {schedule(after:FlowStageTiming.openingDelay)}
        } else if let sent=packet {
            // Intersection is monotone for this emitted round. A removed
            // route cannot rejoin, even if the same port reappears this round.
            let surviving=sent.routes.intersection(routes)
            if surviving != sent.routes {packet=EmittedFlowPacket(routes:surviving,transit:sent.transit)}
        }
    }

    private func scheduleRelease(at epoch:Double, ticket:Int) {
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.generation==ticket,self.start==epoch,self.sourceSignature != nil,
                  let geometry=self.currentTransit else{return}
            self.release=nil
            self.packet=EmittedFlowPacket(routes:self.currentRoutes,transit:geometry)
        }
        release=work
        DispatchQueue.main.asyncAfter(deadline:.now()+FlowStageTiming.prime,execute:work)
    }

    private func schedule(after delay:Double) {
        let ticket=generation
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.sourceSignature != nil,self.generation==ticket else{return}
            self.wake=nil
            if self.start==nil {
                self.cycles+=1
                let epoch=CACurrentMediaTime()
                self.packet=nil
                self.start=epoch
                self.scheduleRelease(at:epoch,ticket:ticket)
                self.schedule(after:FlowStageTiming.active)
            } else {
                self.release?.cancel();self.release=nil
                self.start=nil
                self.packet=nil
                self.schedule(after:FlowStageTiming.rest)
            }
        }
        wake=work
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:work)
    }
}
