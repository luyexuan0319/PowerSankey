import SwiftUI

// The two sides are true time reversals of one envelope. A curved charge,
// a short, shallow settle up to the optical seam, then a different release.
// Values and their first derivatives meet continuously at every phase boundary.
enum FlowGlassEnvelope {
    static let build: Double = 0.40
    static let settle: Double = 0.10
    static let send: Double = 0.25
    static let duration = build+settle+send
    static let contactLevel = 0.88

    private static func charge(_ fraction:Double)->Double {
        let x=max(0,min(1,fraction))
        return x*x*x*(10+x*(-15+6*x))
    }
    static func source(_ age:Double)->Double {
        guard age>0 && age<duration else{return 0}
        if age<build {return charge(age/build)}
        if age<build+settle {
            return 1-(1-contactLevel)*FlowStageTiming.smooth((age-build)/settle)
        }
        return contactLevel*(1-FlowStageTiming.smooth((age-build-settle)/send))
    }
    static func receiver(_ age:Double)->Double {
        guard age>0 && age<duration else{return 0}
        return source(duration-age)
    }
}

// Only endpoint roles and timing cross the rendering boundary. There is no
// Mac cue: its glass is a spatial mask along the same transmitted sweep.
struct GlassResponseCue: Identifiable {
    enum Role: String {
        case input, consumer, chargingBattery, unallocated
    }

    let id:String
    let role:Role
    let beginsAt:Double
    let handsOffAt:Double?
    let seamX:CGFloat
    let frame:CGRect
    let mask:Path
    var visibility:Double=1

    var receiving:Bool {role != .input}
    var peakAt:Double {
        beginsAt+(receiving ? FlowGlassEnvelope.send+FlowGlassEnvelope.settle:FlowGlassEnvelope.build)
    }
    var endsAt:Double {min(beginsAt+FlowGlassEnvelope.duration,FlowStageTiming.active)}
    func amount(at seconds:Double)->Double {
        guard seconds<endsAt else{return 0}
        let age=seconds-beginsAt
        if !receiving {return FlowGlassEnvelope.source(age)}
        // A reversing outlet can meet the wave just a few frames late.
        // Preserve its contact and peak, fitting only the fade before rest.
        if endsAt<beginsAt+FlowGlassEnvelope.duration && seconds>peakAt {
            let remaining=(endsAt-seconds)/(endsAt-peakAt)
            return visibility*FlowGlassEnvelope.source(FlowGlassEnvelope.build*remaining)
        }
        return visibility*FlowGlassEnvelope.receiver(age)
    }
}

// One restrained fill per native contour, with no dark spot behind the
// static symbol. Neither the symbol’s tint nor opacity animates.
struct GlassNodeResponsePainter {
    let cues:[GlassResponseCue]
    let elapsed:Double
    let appearance:ColorScheme

    private func color(_ role:GlassResponseCue.Role)->SIMD3<Double> {
        switch role {
        case .input:return SIMD3(0.94,0.89,0.78)
        case .consumer, .unallocated:return SIMD3(0.77,0.88,0.94)
        case .chargingBattery:return SIMD3(0.76,0.89,0.83)
        }
    }
    func draw(in context:CGContext) {
        for cue in cues {
            let level=cue.amount(at:elapsed)
            guard level>0.001 else{continue}
            let shade=color(cue.role)
            // Public v1.0.1 glass gain and full-height gradient. The
            // original sender had no horizontal hotspot to reverse.
            let capacity:Double = cue.role == .input ? 0.25 : 0.24
            let alpha=level*capacity*(appearance == .dark ? 1:0.85)
            let b=cue.frame
            drawOpticalGradient(context,path:cue.mask,from:CGPoint(x:b.midX,y:b.minY+0.11*b.height),
                                to:CGPoint(x:b.midX,y:b.maxY),rgb:shade,
                                stops:[(0,alpha),(0.5,alpha*0.86),(1,alpha*0.69)],
                                extends:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
    }
}

let PowerOpticalSpace=CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
func drawOpticalGradient(_ ctx:CGContext,path:Path,from:CGPoint,to:CGPoint,rgb:SIMD3<Double>,
                         stops:[(CGFloat,Double)],extends:CGGradientDrawingOptions=[]) {
    let values:[CGFloat]=stops.flatMap{[rgb.x,rgb.y,rgb.z,max(0,min(1,$0.1))]}
    let locations=stops.map { $0.0 }
    guard let gradient=CGGradient(colorSpace:PowerOpticalSpace,colorComponents:values,
                                  locations:locations,count:stops.count) else{return}
    ctx.saveGState()
    ctx.addPath(path.cgPath)
    ctx.clip()
    ctx.drawLinearGradient(gradient,start:from,end:to,options:extends)
    ctx.restoreGState()
}
