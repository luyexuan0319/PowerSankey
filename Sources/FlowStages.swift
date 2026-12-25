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
    static let crestStop:CGFloat = 0.51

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
    // Drawer ease-out. Solve x for elapsed time before evaluating position.
    static func revealDestinations(_ fraction:Double)->Double {
        bezier(parameter(for:fraction,0.32,0),0.72,1)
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
    func crestTime(at edge:CGFloat)->Double {
        timeAtCenter(edge-width*(FlowStageTiming.crestStop-0.5))
    }
    func arrives(at edge:CGFloat, charging:Bool=false)->Double {
        // Charging terminates at the Mac's inlet and keeps its original cue.
        if charging {return timeAtCenter(edge-width*0.18)}
        // The receiver plays the source envelope backwards. Reflect the end
        // of the source flash around the two local sweep crests so the whole
        // envelope, including the peak, has the same offset on both sides.
        let sourceEnd=handoff(at:leading)+FlowGlassEnvelope.send
        return crestTime(at:edge)+(crestTime(at:leading)-sourceEnd)
    }
    func handoff(at entry:CGFloat)->Double {
        // Do not dab off as soon as the faint leading shoulder touches.
        // Wait until the vertical sweep is well inside its bright region at the seam.
        timeAtCenter(entry-width*0.085)
    }
}

// A measured path survives folding. Only visible receivers have an edge
// which can actually meet the travelling light.
struct FlowPulsePaths: Equatable {
    var routes=Set<String>()
    var receiverEdges=[String:CGFloat]()
    var inlet:CGFloat?
    var chargingPath:String?
    // All displayed loads terminate at the same x. The charging battery
    // shares the Mac's inlet instead.
    var outlet:CGFloat? {receiverEdges.first{$0.key != chargingPath}?.value}
}

// A joint can move faster than the wave. After its leading edge arrives,
// carry the passage with the glass so no point on the joint is swept twice.
private struct FlowJoint {
    var position:CGFloat?
    private var reached:CGFloat?
    var shift:CGFloat {
        guard let position,let reached else{return 0}
        return max(0,position-reached)
    }

    mutating func follow(_ next:CGFloat?, front:CGFloat?) {
        if let next,let front {
            let edge=min(position ?? next,next)
            if front>=edge {reached=min(reached ?? edge,edge)}
        }
        position=next
    }
}

struct EmittedFlowPacket {
    private(set) var routes:Set<String>
    private(set) var arrivals:[String:Double]
    let transit:FlowTransitGeometry
    private var inlet=FlowJoint()
    private var outlet=FlowJoint()
    var hubShift:CGFloat {inlet.shift}
    var outletShift:CGFloat {min(hubShift,outlet.shift)}

    init(paths:FlowPulsePaths, transit:FlowTransitGeometry) {
        self.transit=transit
        inlet.position=paths.inlet
        outlet.position=paths.outlet
        routes=paths.routes
        arrivals=Dictionary(uniqueKeysWithValues:paths.receiverEdges.map { id,edge in
            (id,transit.arrives(at:edge,charging:id==paths.chargingPath))
        })
    }

    mutating func follow(_ paths:FlowPulsePaths, elapsed:Double) {
        let crest=transit.wave(at:elapsed)
        let front=crest.map{$0+transit.width*0.5}
        inlet.follow(paths.inlet,front:front)
        outlet.follow(paths.outlet,front:front)
        // Real removal is final for this round. A new sensor reading cannot
        // add a route to light already in flight.
        routes.formIntersection(paths.routes)
        arrivals=arrivals.filter { id, time in
            routes.contains(id) && (time<=elapsed || paths.receiverEdges[id] != nil)
        }
        for (id,edge) in paths.receiverEdges where routes.contains(id) {
            // Keep a delivered envelope on its original timeline, even if
            // the receiver now moves away or briefly disappears.
            if let time=arrivals[id], time<=elapsed { continue }
            let charging=id==paths.chargingPath
            if !charging, arrivals[id]==nil,
               (crest ?? .infinity) > min(transit.trailing,edge-outletShift) {
                // A sliver emerging at the right edge cannot extend an
                // emitted wave beyond its original destination.
                routes.remove(id)
                continue
            }
            let expected=transit.arrives(at:edge-(charging ? hubShift:outletShift),charging:charging)
            // A moving edge may cross the shoulder in one display frame.
            // Begin here instead of jumping into the middle of a flash.
            arrivals[id]=max(elapsed,expected)
        }
    }
}

@MainActor final class FlowStageClock: ObservableObject {
    @Published private(set) var start: Double?
    @Published private(set) var packet:EmittedFlowPacket?
    private(set) var cycles=0
    private var wake: DispatchWorkItem?
    private var release: DispatchWorkItem?
    private var sourceSignature:String?
    private var currentPaths=FlowPulsePaths()
    private var currentTransit:FlowTransitGeometry?
    private var generation=0

    func update(source:String?, paths:FlowPulsePaths = FlowPulsePaths(), transit:FlowTransitGeometry? = nil) {
        let changed=paths != currentPaths
        currentPaths=paths
        currentTransit=transit
        if source != sourceSignature {
            sourceSignature=source
            generation+=1
            wake?.cancel();wake=nil
            release?.cancel();release=nil
            start=nil
            packet=nil
            if source != nil {schedule(after:FlowStageTiming.openingDelay)}
        } else if changed, let start, var sent=packet {
            sent.follow(paths,elapsed:CACurrentMediaTime()-start)
            packet=sent
        }
    }

    private func scheduleRelease(at epoch:Double, ticket:Int) {
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.generation==ticket,self.start==epoch,self.sourceSignature != nil,
                  let geometry=self.currentTransit else{return}
            self.release=nil
            self.packet=EmittedFlowPacket(paths:self.currentPaths,transit:geometry)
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
