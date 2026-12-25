import AppKit
import SwiftUI
import QuartzCore
import CoreText

// One contour per native glass surface. AppKit layers above these shapes are
// symbols, text, and transparent buttons; they do not add a second silhouette.
private enum Contour {
    enum Profile: String {
        case input, output, center
    }
    static let nodeInner: CGFloat = 4
    static let nodeOuter: CGFloat = 14.35
    static let bandInner: CGFloat = 3
    static let bandOuter: CGFloat = 4.3

    static func radii(_ profile: Profile, width: CGFloat, height: CGFloat, band: Bool) -> (left: CGFloat, right: CGFloat) {
        let dimension = max(0, min(width, height))
        let inner = min(band ? bandInner : nodeInner, dimension * (band ? 0.19 : 0.30))
        let outer = min(band ? bandOuter : nodeOuter, dimension * (band ? 0.35 : 0.50))
        switch profile {
        case .input: return (outer, inner)
        case .output: return (inner, outer)
        case .center: return (inner, inner)
        }
    }
}

private enum SharedOutletFan {
    // A longer flush joint with the same gentle progression for
    // confirmed outputs in both ordinary and charging modes.
    static func stem(_ w:CGFloat)->CGFloat {min(13,w*0.15)}
    static func landing(_ w:CGFloat)->CGFloat {min(w*0.89,w-min(4.3,w*0.20))}
    static let parts=8
    static func value(_ t:CGFloat)->CGFloat{t*t*t*(10+t*(-15+6*t))}
    static func slope(_ t:CGFloat)->CGFloat{30*t*t*(1-t)*(1-t)}
    static func amount(_ t:CGFloat)->CGFloat{
        let x=max(0,min(1,t))*CGFloat(parts)
        let i=min(parts-1,Int(x)),u=x-CGFloat(i),v=1-u
        let a=CGFloat(i)/CGFloat(parts),b=CGFloat(i+1)/CGFloat(parts)
        let left=value(a),right=value(b)
        let control1=left+slope(a)/CGFloat(3*parts),control2=right-slope(b)/CGFloat(3*parts)
        return v*v*v*left+3*v*v*u*control1+3*v*u*u*control2+u*u*u*right
    }
    static func fanEdge(_ path:inout Path,x0:CGFloat,x1:CGFloat,from:CGFloat,to:CGFloat,forward:Bool) {
        let indices=forward ? Array(0...parts):Array((0...parts).reversed())
        let dx=x1-x0,dy=to-from
        for (i,j) in zip(indices,indices.dropFirst()){
            let a=CGFloat(i)/CGFloat(parts),b=CGFloat(j)/CGFloat(parts),d=(b-a)/3
            let xa=x0+dx*a,xb=x0+dx*b,ya=from+dy*value(a),yb=from+dy*value(b)
            path.addCurve(to:.init(x:xb,y:yb),
                control1:.init(x:xa+dx*d,y:ya+dy*slope(a)*d),
                control2:.init(x:xb-dx*d,y:yb-dy*slope(b)*d))
        }
    }
    // The path for a single physically present slice, used only when
    // clipping a grouped pulse to the routes admitted at launch.
    static func opticalSlice(_ rect:CGRect, start:CGFloat,end:CGFloat,thickness:CGFloat)->Path {
        let x=rect.minX,b=rect.maxX,w=b-x
        let y=rect.minY+start,z=rect.minY+end,half=thickness*0.5
        let (l,r)=Contour.radii(.output,width:w,height:thickness,band:true)
        let lead=x+stem(w)
        let toward=x+landing(w)
        let tail=min(b-r,toward)
        let j:CGFloat=0.44771525
        var p=Path()
        p.move(to:.init(x:x+l,y:y-half))
        p.addLine(to:.init(x:lead,y:y-half))
        fanEdge(&p,x0:lead,x1:tail,from:y-half,to:z-half,forward:true)
        p.addLine(to:.init(x:b-r,y:z-half))
        p.addCurve(to:.init(x:b,y:z-half+r),
                   control1:.init(x:b-r*j,y:z-half),control2:.init(x:b,y:z-half+r*j))
        p.addLine(to:.init(x:b,y:z+half-r))
        p.addCurve(to:.init(x:b-r,y:z+half),
                   control1:.init(x:b,y:z+half-r*j),control2:.init(x:b-r*j,y:z+half))
        p.addLine(to:.init(x:tail,y:z+half))
        fanEdge(&p,x0:lead,x1:tail,from:y+half,to:z+half,forward:false)
        p.addLine(to:.init(x:x+l,y:y+half))
        p.addCurve(to:.init(x:x,y:y+half-l),
                   control1:.init(x:x+l*j,y:y+half),control2:.init(x:x,y:y+half-l*j))
        p.addLine(to:.init(x:x,y:y-half+l))
        p.addCurve(to:.init(x:x+l,y:y-half),
                   control1:.init(x:x,y:y-half+l*j),control2:.init(x:x+l*j,y:y-half))
        p.closeSubpath()
        return p
    }
}

private enum PulseRoute: String, Sendable { case none, source, load, charge, balance }
private enum PulseSourceNode: String, Sendable { case adapter, battery }

private struct GlassItem: Identifiable, Sendable {
    static let balanceID = "band/Mac→剩余未计量"
    let id: String
    let frame: CGRect
    let start: CGPoint
    let end: CGPoint
    let thickness: CGFloat
    let label: String
    let showLabel: Bool
    let dotted: Bool
    let tintValues: SIMD3<Double>
    let labelY: CGFloat
    let legacyLabelPlacement:Bool
    let formingOptional:Bool
    let profile: String
    let interactive: Bool
    let isBand: Bool
    let pulseRoute: PulseRoute
    let pulseSourceIdentity:String?
    let pulseNodeID:PulseSourceNode?
    let pulseSink:String?
    let fixedInletCollar:ClosedRange<CGFloat>?
    let exactForkWidth:Bool
    let sharedOutletAllowed:Bool
    var pulseEligible: Bool { pulseRoute != .none }
    var pulseVisibility:Double=1

    init?(band raw: [String: Any]) {
        guard let key=raw["key"] as? String,
              let x1=raw["x1"] as? Double, let x2=raw["x2"] as? Double,
              let y1=raw["y1"] as? Double, let y2=raw["y2"] as? Double,
              let w=raw["width"] as? Double, x2>x1,
              [x1,x2,y1,y2,w].allSatisfy({$0.isFinite}) else { return nil }
        let d=(raw["unclampedWidth"] as? Bool == true && w>0) ? w:max(1,w)
        id="band/"+key
        frame=CGRect(x:x1,y:min(y1,y2)-d*0.5,width:x2-x1,height:abs(y2-y1)+d)
        start=CGPoint(x:x1,y:y1)
        end=CGPoint(x:x2,y:y2)
        thickness=d
        label=raw["label"] as? String ?? ""
        showLabel=raw["showLabel"] as? Bool ?? false
        dotted=raw["dotted"] as? Bool ?? false
        let c=raw["color"] as? [Double] ?? []
        tintValues=c.count==3 ? SIMD3(c[0],c[1],c[2]) : SIMD3(0.6,0.65,0.76)
        labelY=raw["labelY"] as? Double ?? (y1+y2)*0.5
        legacyLabelPlacement=raw["legacyLabelPlacement"] as? Bool ?? false;formingOptional=false
        profile=raw["profile"] as? String ?? "center"
        interactive=false
        isBand=true
        pulseRoute=(raw["pulseEligible"] as? Bool == true) && !dotted
            ? (PulseRoute(rawValue:raw["pulseRoute"] as? String ?? "") ?? .none):.none
        pulseSourceIdentity=pulseRoute == .source ? (raw["pulseSourceIdentity"] as? String ?? key):nil
        pulseNodeID=pulseRoute == .source ? PulseSourceNode(rawValue:raw["pulseNodeID"] as? String ?? ""):nil
        pulseSink=raw["pulseSink"] as? String
        exactForkWidth=raw["exactForkWidths"] as? Bool ?? false
        sharedOutletAllowed=profile=="output" && raw["sharedOutletAllowed"] as? Bool==true
        if let edges=raw["fixedInletCollar"] as? [Double], edges.count==2,
           edges[0].isFinite, edges[1].isFinite, edges[1]>edges[0] {
            fixedInletCollar=CGFloat(edges[0])...CGFloat(edges[1])
        } else {fixedInletCollar=nil}
    }

    init?(node raw: [String: Any]) {
        guard let key=raw["key"] as? String,
              let b=raw["box"] as? [Double], b.count==4,
              b.allSatisfy({$0.isFinite}), b[2]>0, b[3]>0 else { return nil }
        id="node/"+key
        frame=CGRect(x:b[0],y:b[1],width:b[2],height:b[3])
        start=CGPoint(x:b[0],y:b[1]+b[3]*0.5)
        end=CGPoint(x:b[0]+b[2],y:b[1]+b[3]*0.5)
        thickness=b[3]
        label="";showLabel=false;dotted=false
        tintValues=SIMD3(0.57,0.62,0.71)
        labelY=0;legacyLabelPlacement=false;formingOptional=false
        profile=raw["profile"] as? String ?? "center"
        interactive=raw["interactive"] as? Bool ?? false
        isBand=false
        pulseRoute = .none; pulseSourceIdentity=nil; pulseSink=nil
        pulseNodeID=PulseSourceNode(rawValue:raw["pulseNodeID"] as? String ?? "")
        fixedInletCollar=nil;exactForkWidth=false;sharedOutletAllowed=false
    }

    // A just-confirmed route can grow out of the real seam between the two
    // surviving paths, with zero initial width/height and no active pulse.
    init(collapsing n:GlassItem,sourceY:CGFloat,terminalY:CGFloat,edge:CGFloat?=nil) {
        id=n.id;start=CGPoint(x:edge ?? n.start.x,y:sourceY);end=CGPoint(x:edge ?? n.end.x,y:terminalY)
        let y=min(sourceY,terminalY)
        frame=CGRect(x:edge ?? n.frame.minX,y:y,width:edge==nil ? n.frame.width:0,height:abs(sourceY-terminalY))
        thickness=0;labelY=n.labelY;legacyLabelPlacement=n.legacyLabelPlacement;formingOptional=true
        label=n.label;showLabel=false;dotted=false;tintValues=n.tintValues
        profile=n.profile;interactive=false;isBand=n.isBand;pulseRoute = .none
        pulseSourceIdentity=nil;pulseSink=n.pulseSink;pulseNodeID=n.pulseNodeID
        fixedInletCollar=nil;exactForkWidth=n.exactForkWidth;sharedOutletAllowed=n.sharedOutletAllowed
    }

    init(toward n:GlassItem,from o:GlassItem,t:CGFloat,forming:Bool=false) {
        func blend(_ a:CGFloat,_ b:CGFloat)->CGFloat{a+(b-a)*t}
        func point(_ a:CGPoint,_ b:CGPoint)->CGPoint{CGPoint(x:blend(a.x,b.x),y:blend(a.y,b.y))}
        id=n.id
        frame=CGRect(x:blend(o.frame.minX,n.frame.minX),y:blend(o.frame.minY,n.frame.minY),
                     width:blend(o.frame.width,n.frame.width),height:blend(o.frame.height,n.frame.height))
        start=point(o.start,n.start);end=point(o.end,n.end)
        thickness=blend(o.thickness,n.thickness);labelY=blend(o.labelY,n.labelY)
        legacyLabelPlacement=n.legacyLabelPlacement;formingOptional=forming
        label=n.label;showLabel=n.showLabel && !forming;dotted=n.dotted;tintValues=n.tintValues
        profile=n.profile;interactive=n.interactive && !forming;isBand=n.isBand
        pulseRoute=forming ? .none:n.pulseRoute
        pulseSourceIdentity=n.pulseSourceIdentity;pulseSink=n.pulseSink;pulseNodeID=n.pulseNodeID;exactForkWidth=n.exactForkWidth
        sharedOutletAllowed=n.sharedOutletAllowed
        if let a=o.fixedInletCollar, let b=n.fixedInletCollar {
            fixedInletCollar=blend(a.lowerBound,b.lowerBound)...blend(a.upperBound,b.upperBound)
        } else {fixedInletCollar=n.fixedInletCollar}
    }

    var tint: Color { Color(red:tintValues.x,green:tintValues.y,blue:tintValues.z) }
    var tintOpacity: Double { isBand && profile=="input" ? 0.12 : 0.075 }
    var silhouette: GlassSilhouette {
        GlassSilhouette(start: start.y-frame.minY,end:end.y-frame.minY,thickness:thickness,
                        profile:Contour.Profile(rawValue:profile) ?? .center,isBand:isBand)
    }
}

// Flat tangent into and out of each cap, whether the body is a rectangle, a
// slanted ribbon or a 1-pt hairline. Only this path shapes the native material.
private struct GlassSilhouette: Shape {
    let start: CGFloat, end: CGFloat, thickness: CGFloat
    let profile: Contour.Profile
    let isBand: Bool

    func path(in rect: CGRect) -> Path {
        let (l,r)=Contour.radii(profile,width:rect.width,height:thickness,band:isBand)
        let half=thickness*0.5
        let x=rect.minX, b=rect.maxX
        let y=rect.minY+start, z=rect.minY+end
        let aTop=y-half, aBottom=y+half, bTop=z-half,bBottom=z+half
        let bend=rect.width*0.56
        // Standard cubic approximation of each quarter-circle.
        let k:CGFloat=0.55228475, j=1-k
        var p=Path()
        p.move(to:CGPoint(x:x+l,y:aTop))
        p.addCurve(to:CGPoint(x:b-r,y:bTop),
                   control1:CGPoint(x:x+bend,y:aTop),control2:CGPoint(x:b-bend,y:bTop))
        p.addCurve(to:CGPoint(x:b,y:bTop+r),
                   control1:CGPoint(x:b-r*j,y:bTop),control2:CGPoint(x:b,y:bTop+r*j))
        p.addLine(to:CGPoint(x:b,y:bBottom-r))
        p.addCurve(to:CGPoint(x:b-r,y:bBottom),
                   control1:CGPoint(x:b,y:bBottom-r*j),control2:CGPoint(x:b-r*j,y:bBottom))
        p.addCurve(to:CGPoint(x:x+l,y:aBottom),
                   control1:CGPoint(x:b-bend,y:bBottom),control2:CGPoint(x:x+bend,y:aBottom))
        p.addCurve(to:CGPoint(x:x,y:aBottom-l),
                   control1:CGPoint(x:x+l*j,y:aBottom),control2:CGPoint(x:x,y:aBottom-l*j))
        p.addLine(to:CGPoint(x:x,y:aTop+l))
        p.addCurve(to:CGPoint(x:x+l,y:aTop),
                   control1:CGPoint(x:x,y:aTop+l*j),control2:CGPoint(x:x+l*j,y:aTop))
        p.closeSubpath()
        return p
    }
}

// At a split AlDente shows one connected silhouette at the shared node.
// Build it as one closed path, not as independently rounded rectangles
// touching at the seam (which produces double corners).
private struct ForkPart: Sendable {
    let sharedY: CGFloat, terminalY: CGFloat, width: CGFloat
}
private struct RibbonFork: Identifiable, Sendable {
    let id: String
    let frame: CGRect
    let parts: [ForkPart]
    let sharedOnLeft: Bool
    let entry: Bool
    let itemIDs: [String]
    let collar:ClosedRange<CGFloat>?
    let uniformEdges:ClosedRange<CGFloat>?
    let sharedOutlet:Bool

    init?(_ items: [GlassItem], sharedOnLeft: Bool, entry: Bool) {
        let sharedOutlet = !entry && items.allSatisfy(\.sharedOutletAllowed)
        guard let first=items.first else{return nil}
        let sharedCollar=sharedOnLeft && entry ? first.fixedInletCollar : nil
        let fixed=sharedCollar.flatMap{ shell in items.allSatisfy{$0.fixedInletCollar==shell} ? shell : nil}
        guard items.count>=2 || fixed != nil else{return nil}
        let a=first.start.x,b=first.end.x
        guard items.allSatisfy({abs($0.start.x-a)<0.5 && abs($0.end.x-b)<0.5}) else {return nil}
        func shared(_ item: GlassItem)->CGFloat {sharedOnLeft ? item.start.y:item.end.y}
        func remote(_ item: GlassItem)->CGFloat {sharedOnLeft ? item.end.y:item.start.y}
        let order=items.sorted {shared($0)<shared($1)}
        for i in order.indices.dropFirst() {
            let front=order[i-1], back=order[i]
            let sharedGap=(shared(back)-back.thickness/2)-(shared(front)+front.thickness/2)
            let remoteOverlap=remote(front)+front.thickness*0.5-(remote(back)-back.thickness*0.5)
            // C unites only truly adjoining measured edges without painting
            // an unmeasured gap or covering a remote ribbon intersection.
            if abs(sharedGap)>(sharedOutlet ? 1e-6:1.6)
                || remoteOverlap>(sharedOutlet ? 1e-6:0.7) {return nil}
        }
        let measuredTop=order.map { min(shared($0),remote($0))-$0.thickness*0.5 }.min()!
        let measuredBottom=order.map { max(shared($0),remote($0))+$0.thickness*0.5 }.max()!
        var ordinary:ClosedRange<CGFloat>?=nil
        if fixed==nil,let first=order.first,let last=order.last,
           (sharedOutlet || order.allSatisfy(\.exactForkWidth)) {
            let total=order.reduce(0){$0+$1.thickness}
            let c=(shared(first)-first.thickness*0.5+shared(last)+last.thickness*0.5)*0.5
            ordinary=(c-total*0.5)...(c+total*0.5)
        }
        let edges=fixed ?? ordinary
        let top=min(measuredTop,edges?.lowerBound ?? measuredTop)
        let bottom=max(measuredBottom,edges?.upperBound ?? measuredBottom)
        self.collar=fixed.map{ ($0.lowerBound-top)...($0.upperBound-top) }
        self.uniformEdges=ordinary.map{ ($0.lowerBound-top)...($0.upperBound-top) }
        self.frame=CGRect(x:a,y:top,width:b-a,height:bottom-top)
        self.parts=order.map {ForkPart(sharedY:shared($0)-top,terminalY:remote($0)-top,width:$0.thickness)}
        self.sharedOnLeft=sharedOnLeft;self.entry=entry;self.sharedOutlet=sharedOutlet
        self.itemIDs=order.map(\.id)
        self.id="fork/"+itemIDs.joined(separator:"/")
    }
    static func groups(_ items:[GlassItem])->[RibbonFork] {
        let bands=items.filter { $0.isBand && !$0.dotted }
        let left=bands.filter { $0.profile=="input" }, right=bands.filter { $0.profile=="output" }
        let charges=left.contains { $0.id=="band/适配器→电池" }
        return [RibbonFork(left,sharedOnLeft:charges,entry:true),
                RibbonFork(right,sharedOnLeft:true,entry:false)].compactMap { $0 }
    }
    private func legacyLabelCenter(for item:GlassItem,at x:CGFloat)->CGFloat? {
        guard let edges=collar ?? uniformEdges,let k=itemIDs.firstIndex(of:item.id) else{return nil}
        let stem=sharedOutlet ? SharedOutletFan.stem(frame.width):ForkSilhouette.collarStem(frame.width)
        let settle=sharedOutlet ? SharedOutletFan.landing(frame.width):ForkSilhouette.measuredCrossSection(frame.width)
        let local=sharedOnLeft ? x-frame.minX : frame.maxX-x
        let t=sharedOutlet ? SharedOutletFan.amount((local-stem)/(settle-stem)):ForkSilhouette.splitAdvance((local-stem)/(settle-stem))
        let tot=parts.reduce(0){$0+$1.width}
        guard tot>0 else{return nil}
        func centre(_ i:Int)->CGFloat {
            let weight=(parts.prefix(i).reduce(0){$0+$1.width}+parts[i].width*0.5)/tot
            let near=edges.lowerBound+(edges.upperBound-edges.lowerBound)*weight
            return frame.minY+near+(parts[i].terminalY-near)*t
        }
        if collar != nil{return centre(k)}
        // Preserve precise centres when they fit. Multiple distinct ultra-thin
        // labelled rails need a readable legend offset rather than overprinting.
        let natural=parts.indices.map(centre)
        var separated=natural
        for i in separated.indices.dropFirst(){separated[i]=max(separated[i],separated[i-1]+12)}
        let recenter=(natural.reduce(0,+)-separated.reduce(0,+))/CGFloat(separated.count)
        return separated[k]+recenter
    }
    static func legacyLabelPoint(for item:GlassItem,in forks:[RibbonFork])->CGPoint {
        let x=(item.start.x+item.end.x)*0.5
        let y=forks.lazy.compactMap{$0.legacyLabelCenter(for:item,at:x)}.first ?? item.labelY
        return CGPoint(x:x,y:y)
    }
    func labelAxis(for item:GlassItem)->RibbonLabelAxis? {
        guard let i=itemIDs.firstIndex(of:item.id) else{return nil}
        let n=parts[i], width=frame.width
        let localX:(CGFloat)->CGFloat = { x in sharedOnLeft ? x-frame.minX : frame.maxX-x }
        if let edges=collar ?? uniformEdges {
            let total=parts.reduce(0){$0+$1.width}
            guard total>0 else{return nil}
            let share=(parts.prefix(i).reduce(0){$0+$1.width}+n.width*0.5)/total
            let near=edges.lowerBound+(edges.upperBound-edges.lowerBound)*share
            let lead=sharedOutlet ? SharedOutletFan.stem(width):ForkSilhouette.collarStem(width)
            let settle=sharedOutlet ? SharedOutletFan.landing(width):ForkSilhouette.measuredCrossSection(width)
            return RibbonLabelAxis(item,sharedY:frame.minY+near,terminalY:frame.minY+n.terminalY){ x in
                let phase=(localX(x)-lead)/max(0.001,settle-lead)
                let g=sharedOutlet ? SharedOutletFan.amount(phase):ForkSilhouette.splitAdvance(phase)
                return frame.minY+near+(n.terminalY-near)*g
            }
        }
        // The old joined outline has two distinct edge cubics and a shared
        // glass neck. Measure the centre between those same edges, not an
        // independent S-curve drawn in the middle of the group.
        let lead=min(23,width*0.23)
        let cap=min(4,(parts.last!.sharedY+parts.last!.width*0.5-parts[0].sharedY+parts[0].width*0.5)*0.19)
        let r=Contour.radii(.output,width:width,height:n.width,band:true).right
        func boundary(top:Bool)->RibbonLabelCubic {
            let near=n.sharedY+(top ? -1:1)*n.width*0.5
            let far=n.terminalY+(top ? -1:1)*n.width*0.5
            let adjacent=i+(top ? -1:1)
            if !parts.indices.contains(adjacent) {
                return RibbonLabelCubic(x0:cap,x1:width*0.55,x2:width*0.50,x3:width-r,
                                       y0:near,y1:near,y2:far,y3:far)
            }
            let other=parts[adjacent]
            let seam=(near+other.sharedY+(top ? 1:-1)*other.width*0.5)*0.5
            return RibbonLabelCubic(x0:lead,x1:width*0.48,x2:width*0.57,x3:width-r,
                                   y0:seam,y1:seam,y2:far,y3:far)
        }
        let top=boundary(top:true), bottom=boundary(top:false)
        return RibbonLabelAxis(item,sharedY:frame.minY+n.sharedY,terminalY:frame.minY+n.terminalY){ x in
            let v=localX(x)
            if v<lead {
                let last=(top.y(at:lead)+bottom.y(at:lead))*0.5
                return frame.minY+n.sharedY+(last-n.sharedY)*max(0,v)/max(0.001,lead)
            }
            return frame.minY+(top.y(at:v)+bottom.y(at:v))*0.5
        }
    }
    var silhouette:ForkSilhouette {
        ForkSilhouette(parts:parts,sharedOnLeft:sharedOnLeft,collar:collar ?? uniformEdges,sharedOutlet:sharedOutlet)
    }
}
private struct ForkSilhouette: Shape {
    let parts: [ForkPart]
    let sharedOnLeft: Bool
    let collar:ClosedRange<CGFloat>?
    let sharedOutlet:Bool
    static func collarStem(_ w:CGFloat)->CGFloat {min(8,w*0.105)}
    // Every edge uses the same C² piecewise cubic advance. The values
    // and slopes are exact at the quarter marks, including zero slope
    // and curvature where the full-height stem meets the split and the
    // split settles into the metered tail.
    static let splitValues:[CGFloat]=[0,1.0/12.0,0.5,11.0/12.0,1]
    static let splitSlopes:[CGFloat]=[0,1,2,1,0]
    static func measuredCrossSection(_ w:CGFloat)->CGFloat {w*0.74}
    static func splitAdvance(_ x:CGFloat)->CGFloat {
        let u=min(1,max(0,x))*4
        let i=min(3,Int(u))
        let t=u-CGFloat(i),r=1-t
        let a=splitValues[i],d=splitValues[i+1]
        let b=a+splitSlopes[i]/12,c=d-splitSlopes[i+1]/12
        return r*r*r*a+3*r*r*t*b+3*r*t*t*c+t*t*t*d
    }
    private func transitionEdge(_ path:inout Path,x0:CGFloat,x1:CGFloat,source:CGFloat,terminal:CGFloat,forward:Bool) {
        if sharedOutlet {
            SharedOutletFan.fanEdge(&path,x0:x0,x1:x1,from:source,to:terminal,forward:forward)
            return
        }
        let steps=forward ? [0,1,2,3,4]:[4,3,2,1,0]
        let dy=terminal-source
        for (a,b) in zip(steps,steps.dropFirst()){
            let du=CGFloat(b-a)/4
            let xA=x0+(x1-x0)*CGFloat(a)/4, xB=x0+(x1-x0)*CGFloat(b)/4
            let yA=source+dy*Self.splitValues[a],yB=source+dy*Self.splitValues[b]
            let dx=xB-xA
            path.addCurve(to:.init(x:xB,y:yB),control1:.init(x:xA+dx/3,y:yA+dy*Self.splitSlopes[a]*du/3),
                          control2:.init(x:xB-dx/3,y:yB-dy*Self.splitSlopes[b]*du/3))
        }
    }
    private func collarPath(in rect:CGRect,edges:ClosedRange<CGFloat>)->Path {
        guard !parts.isEmpty else{return Path()}
        let w=rect.width
        let stem=sharedOutlet ? SharedOutletFan.stem(w):Self.collarStem(w)
        let settle=sharedOutlet ? SharedOutletFan.landing(w):Self.measuredCrossSection(w)
        let total=parts.reduce(0){$0+$1.width}
        guard total>0 else{return Path()}
        let shellH=edges.upperBound-edges.lowerBound
        // A very low but independently measured Mac load can leave a
        // sub-point stem. Keep its outer corners from meeting/reversing.
        let cap:CGFloat=min(4,stem,sharedOutlet ? shellH*0.19:shellH)
        let j:CGFloat=0.44771525
        var p=Path()
        p.move(to:.init(x:cap,y:edges.lowerBound))
        p.addLine(to:.init(x:stem,y:edges.lowerBound))
        var used:CGFloat=0
        for (i,part) in parts.enumerated() {
            // Partition the *same* unnumbered stem according to the actual
            // watt ratio. All widths then scale together while the gaps open.
            let topNear=edges.lowerBound+shellH*(used/total)
            used+=part.width
            let bottomNear=i==parts.count-1 ? edges.upperBound:edges.lowerBound+shellH*(used/total)
            let topFar=part.terminalY-part.width*0.5,bottomFar=part.terminalY+part.width*0.5
            let rr=Contour.radii(.output,width:w,height:part.width,band:true).right
            transitionEdge(&p,x0:stem,x1:settle,source:topNear,terminal:topFar,forward:true)
            p.addLine(to:.init(x:w-rr,y:topFar))
            p.addCurve(to:.init(x:w,y:topFar+rr),control1:.init(x:w-rr*j,y:topFar),control2:.init(x:w,y:topFar+rr*j))
            p.addLine(to:.init(x:w,y:bottomFar-rr))
            p.addCurve(to:.init(x:w-rr,y:bottomFar),control1:.init(x:w,y:bottomFar-rr*j),control2:.init(x:w-rr*j,y:bottomFar))
            p.addLine(to:.init(x:settle,y:bottomFar))
            transitionEdge(&p,x0:stem,x1:settle,source:bottomNear,terminal:bottomFar,forward:false)
        }
        p.addLine(to:.init(x:cap,y:edges.upperBound))
        p.addQuadCurve(to:.init(x:0,y:edges.upperBound-cap),control:.init(x:0,y:edges.upperBound))
        p.addLine(to:.init(x:0,y:edges.lowerBound+cap))
        p.addQuadCurve(to:.init(x:cap,y:edges.lowerBound),control:.init(x:0,y:edges.lowerBound))
        p.closeSubpath()
        return p.applying(CGAffineTransform(a:sharedOnLeft ? 1:-1,b:0,c:0,d:1,
                                           tx:rect.minX+(sharedOnLeft ? 0:w),ty:rect.minY))
    }
    func path(in rect: CGRect) -> Path {
        if let collar {return collarPath(in:rect,edges:collar)}
        guard let first=parts.first, let last=parts.last else {return Path()}
        let w=rect.width, fork=min(23,w*0.23)
        let cap:CGFloat=min(4,(last.sharedY+last.width*0.5-first.sharedY+first.width*0.5)*0.19)
        let a=first.sharedY-first.width*0.5, z=last.sharedY+last.width*0.5
        var p=Path()
        p.move(to:.init(x:cap,y:a))
        for (i,s) in parts.enumerated() {
            let t=s.terminalY-s.width*0.5, b=s.terminalY+s.width*0.5
            let rr=Contour.radii(.output,width:w,height:s.width,band:true).right
            if i==0 {
                p.addCurve(to:.init(x:w-rr,y:t),control1:.init(x:w*0.55,y:a),control2:.init(x:w*0.50,y:t))
            } else {
                let prev=parts[i-1]
                let seam=(prev.sharedY+prev.width*0.5+s.sharedY-s.width*0.5)*0.5
                p.addCurve(to:.init(x:w-rr,y:t),control1:.init(x:w*0.48,y:seam),control2:.init(x:w*0.57,y:t))
            }
            let j:CGFloat=0.44771525
            p.addCurve(to:.init(x:w,y:t+rr),control1:.init(x:w-rr*j,y:t),control2:.init(x:w,y:t+rr*j))
            p.addLine(to:.init(x:w,y:b-rr))
            p.addCurve(to:.init(x:w-rr,y:b),control1:.init(x:w,y:b-rr*j),control2:.init(x:w-rr*j,y:b))
            if i+1<parts.count {
                let next=parts[i+1]
                let seam=(s.sharedY+s.width*0.5+next.sharedY-next.width*0.5)*0.5
                p.addCurve(to:.init(x:fork,y:seam),control1:.init(x:w*0.57,y:b),control2:.init(x:w*0.48,y:seam))
            }
        }
        p.addCurve(to:.init(x:cap,y:z),control1:.init(x:w*0.50,y:last.terminalY+last.width*0.5),control2:.init(x:w*0.55,y:z))
        p.addQuadCurve(to:.init(x:0,y:z-cap),control:.init(x:0,y:z))
        p.addLine(to:.init(x:0,y:a+cap))
        p.addQuadCurve(to:.init(x:cap,y:a),control:.init(x:0,y:a))
        p.closeSubpath()
        return p.applying(CGAffineTransform(a:sharedOnLeft ? 1:-1,b:0,c:0,d:1,tx:rect.minX+(sharedOnLeft ? 0:w),ty:rect.minY))
    }
}

private struct RibbonLabelCubic {
    let x0:CGFloat,x1:CGFloat,x2:CGFloat,x3:CGFloat,y0:CGFloat,y1:CGFloat,y2:CGFloat,y3:CGFloat
    func y(at x:CGFloat)->CGFloat {
        func blend(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat,_ t:CGFloat)->CGFloat {
            let u=1-t
            return u*u*u*a+3*u*u*t*b+3*u*t*t*c+t*t*t*d
        }
        if x<=x0{return y0}
        if x>=x3{return y3}
        var lo:CGFloat=0,hi:CGFloat=1
        for _ in 0..<20 {
            let t=(lo+hi)*0.5
            if blend(x0,x1,x2,x3,t)<x {lo=t}else{hi=t}
        }
        return blend(y0,y1,y2,y3,(lo+hi)*0.5)
    }
}

private struct RibbonLabelAxis {
    let span:ClosedRange<CGFloat>
    let midpointY:CGFloat
    let nearlyHorizontal:Bool
    let y:(CGFloat)->CGFloat
    init(_ item:GlassItem,sharedY:CGFloat,terminalY:CGFloat,y:@escaping (CGFloat)->CGFloat) {
        span=item.start.x...item.end.x
        midpointY=(sharedY+terminalY)*0.5
        nearlyHorizontal=abs(sharedY-terminalY)<0.8
        self.y=y
    }
    static func independent(_ item:GlassItem)->Self {
        let a=item.start,b=item.end,w=b.x-a.x
        let (l,r)=item.dotted ? (0.0,0.0):Contour.radii(Contour.Profile(rawValue:item.profile) ?? .center,
                                                       width:w,height:item.thickness,band:true)
        let bend=w*(item.dotted ? 0.54:0.56)
        let c=RibbonLabelCubic(x0:a.x+l,x1:a.x+bend,x2:b.x-bend,x3:b.x-r,
                               y0:a.y,y1:a.y,y2:b.y,y3:b.y)
        return Self(item,sharedY:a.y,terminalY:b.y,y:c.y(at:))
    }
    func center() -> CGPoint {
        let w=span.upperBound-span.lowerBound
        let middle=(span.lowerBound+span.upperBound)*0.5
        if nearlyHorizontal {return CGPoint(x:middle,y:y(middle))}
        // Exclude both glass caps, the branches' shared seam, and the slots.
        // The width floor is constant so a digit-width change can't shift x.
        let margin=min(w*0.45,max(22,w*0.28))
        let lo=span.lowerBound+margin,hi=span.upperBound-margin
        let step=(hi-lo)/16
        var best=CGPoint(x:middle,y:y(middle))
        func admit(_ x:CGFloat) {
            let next=y(x), oldError=abs(best.y-midpointY), error=abs(next-midpointY)
            if error<oldError-0.0005 || (abs(error-oldError)<0.0005 && abs(x-middle)<abs(best.x-middle)) {
                best=CGPoint(x:x,y:next)
            }
        }
        // Legacy double cubic joins can have a small locally flat or
        // non-monotone centre. Bracket each crossing and choose the one
        // closest to the useful centre of the horizontal span.
        admit(lo)
        var a=lo,ra=y(lo)-midpointY
        for i in 1...16 {
            let b=lo+CGFloat(i)*step,rb=y(b)-midpointY
            admit(b)
            if (ra<0 && rb>0)||(ra>0 && rb<0) {
                var l=a,r=b
                for _ in 0..<15 {
                    let q=(l+r)*0.5
                    if (y(q)-midpointY<0)==(ra<0){l=q}else{r=q}
                }
                admit((l+r)*0.5)
            }
            a=b;ra=rb
        }
        return best
    }
}

private enum RibbonLabelPlacement {
    struct Mark {
        let id:String
        let point:CGPoint
        let weight:CGFloat
    }
    struct Pool {
        var first:Int,last:Int,total:CGFloat,weight:CGFloat
        var average:CGFloat {total/weight}
    }
    // Text.position uses its typographic line box, not the ink's centre.
    // Use stable cap-height samples, never glyph widths from changing digits.
    private static func rise(_ size:CGFloat,sample:String)->CGFloat {
        let font=NSFont.systemFont(ofSize:size,weight:.semibold)
        let run=NSAttributedString(string:sample,attributes:[.font:font])
        let ink=CTLineGetImageBounds(CTLineCreateWithAttributedString(run),nil)
        guard !ink.isNull,ink.midY.isFinite else{return 0}
        return max(-1.2,min(1.2,ink.midY-(font.ascender+font.descender)*0.5))
    }
    static let solidRise=rise(10.6,sample:"0 W"),dottedRise=rise(10,sample:"0 W")
    static func textPosition(_ opt:CGPoint,item:GlassItem)->CGPoint {
        guard !item.legacyLabelPlacement else{return opt}
        return CGPoint(x:opt.x,y:opt.y+(item.dotted ? dottedRise:solidRise))
    }
    static func axis(_ item:GlassItem,forks:[RibbonFork])->RibbonLabelAxis {
        forks.lazy.compactMap{$0.labelAxis(for:item)}.first ?? RibbonLabelAxis.independent(item)
    }
    static func plan(_ items:[GlassItem],height:CGFloat)->[String:CGPoint] {
        let bands=items.filter(\.showLabel)
        let forks=RibbonFork.groups(items)
        var result:[String:CGPoint]=[:]
        let legacy=bands.filter(\.legacyLabelPlacement)
        for item in legacy{result[item.id]=RibbonFork.legacyLabelPoint(for:item,in:forks)}
        for side in ["input","output"] {
            let visual=bands.filter{!$0.legacyLabelPlacement && $0.profile==side}.map{
                (item:$0, center:axis($0,forks:forks).center())
            }.sorted { lhs,rhs in
                if lhs.center.y != rhs.center.y {return lhs.center.y<rhs.center.y}
                return lhs.item.id<rhs.item.id
            }
            let marks=visual.enumerated().map { i,entry in
                let item=entry.item,p=entry.center
                // A true hairline can't sit behind the glyphs without
                // strikethrough. Place its caption in nearby free space.
                let above=i>0 ? p.y-visual[i-1].center.y:CGFloat.infinity
                let below=i+1<visual.count ? visual[i+1].center.y-p.y:CGFloat.infinity
                let margin=max(0,min(1,(min(above,below)-9.5)/12))
                let distance = !item.dotted ? min(4.4,max(0,3.4-item.thickness)*1.65)*(0.22+0.78*margin):0
                let away:CGFloat=CGFloat(i)+0.5 < CGFloat(visual.count)*0.5 ? -1:1
                return Mark(id:item.id,point:CGPoint(x:p.x,y:p.y+away*distance),
                            weight:min(16,max(1,item.thickness/3)))
            }
            guard !marks.isEmpty else {continue}
            // Weighted projection onto ordered rows: no change to any
            // already-fitting caption, least necessary displacement only.
            let bottom=max(8,height-8)
            let minLegible:CGFloat=marks.count>=4 ? 10.5:11.25
            let gap=min(minLegible,(bottom-8)/CGFloat(max(1,marks.count-1)))
            var pools:[Pool]=[]
            for (i,m) in marks.enumerated() {
                pools.append(Pool(first:i,last:i,total:(m.point.y-CGFloat(i)*gap)*m.weight,weight:m.weight))
                while pools.count>1,let right=pools.last,pools[pools.count-2].average>right.average {
                    pools.removeLast()
                    let left=pools.removeLast()
                    pools.append(Pool(first:left.first,last:right.last,
                                      total:left.total+right.total,weight:left.weight+right.weight))
                }
            }
            let lastIndex=CGFloat(marks.count-1)
            for pool in pools {
                let base=max(8,min(bottom-lastIndex*gap,pool.average))
                for i in pool.first...pool.last {
                    result[marks[i].id]=CGPoint(x:marks[i].point.x,y:base+CGFloat(i)*gap)
                }
            }
        }
        return result
    }
}

private struct WattText: View {
    let target:String
    let enabled:Bool
    let rollDuration:TimeInterval
    let format:PowerWattFormat
    @State private var current:String
    @State private var glyphEpoch=0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ target:String,enabled:Bool=true,rollDuration:TimeInterval=BalanceReadoutState.wheelDuration,format:PowerWattFormat = .init()){
        self.target=target;self.enabled=enabled;self.rollDuration=rollDuration;self.format=format
        _current=State(initialValue:target)
    }

    var body:some View {
        Group {
            if let token=PowerNumberToken(current,separator:format.separator) {
                HStack(spacing:0) {
                    if !token.head.isEmpty {Text(verbatim:token.head)}
                    if #available(macOS 14.0, *) {
                        // A stable Text identity is required. Only semantic
                        // replacements invalidate it, never a changed digit.
                        Text(verbatim:token.amount)
                            .contentTransition(.numericText(value:token.value))
                    } else {Text(verbatim:token.amount)}
                    if !token.tail.isEmpty {Text(verbatim:token.tail)}
                }
            } else {Text(verbatim:current)}
        }
        .id(glyphEpoch).transition(.identity)
        .lineLimit(1)
        .onChange(of:target) { next in
            guard next != current else{return}
            guard #available(macOS 14.0, *),enabled,!reduceMotion,
                  !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  PowerNumberToken.roll(from:current,to:next,separator:format.separator) == .native
            else {replace(next);return}
            // AppKit and the 60 Hz chart geometry publish without animation.
            // Start the animation on the persistent SwiftUI Text's state only.
            withAnimation(.easeInOut(duration:rollDuration)){current=next}
        }
        .onChange(of:enabled){value in if !value {replace(target)}}
        .onChange(of:reduceMotion){value in if value {replace(target)}}
    }

    private func replace(_ text:String){
        var tx=Transaction(animation:nil);tx.disablesAnimations=true
        withTransaction(tx){current=text;glyphEpoch+=1}
    }
}
private struct RollOnGPU:ViewModifier {
    let active:Bool
    func body(content:Content)->some View {
        if active {content.drawingGroup()} else {content}
    }
}
// AppKit uses this for its measured-watts readouts, not state or placeholder labels.
@MainActor @objc(PFNumberView) public final class PFNumberView:NSView {
    @MainActor private final class Reading:ObservableObject{
        @Published var target="—"
        @Published var allowRolling=true
        @Published var numberContext=0
        @Published var size:CGFloat=11
        @Published var dim=false
        @Published var alignment=0
        @Published var detailFont=false
        @Published var balance:BalanceReadoutState?
        @Published var presentation=PowerWattFormat()
    }
    private struct Surface: View {
        @ObservedObject var data:Reading
        var body:some View {
            Group {
                if let balance=data.balance {
                    WattText(balance.text,enabled:data.allowRolling,rollDuration:BalanceReadoutState.wheelDuration,format:data.presentation)
                        .id(balance.epoch).transition(.identity)
                } else {WattText(data.target,enabled:data.allowRolling,format:data.presentation)}
            }.id([data.presentation.revision,data.numberContext]).transition(.identity).font(data.detailFont ? .system(size:data.size,weight:data.alignment == 2 ? .semibold:.medium).monospacedDigit():.system(size:data.size,weight:.semibold))
                .foregroundStyle(Color.primary.opacity(data.dim ? 0.77:1))
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:data.alignment == 1 ? .trailing:data.alignment == 2 ? .leading:.center)
                .clipped().modifier(RollOnGPU(active:data.allowRolling)).accessibilityHidden(true)
        }
    }
    private let data=Reading()
    public override init(frame:NSRect){super.init(frame:frame);install()}
    public required init?(coder:NSCoder){super.init(coder:coder);install()}
    private func install(){
        let child=NSHostingView(rootView:Surface(data:data));child.frame=bounds;child.autoresizingMask=[.width,.height]
        if #available(macOS 13.0, *){child.sizingOptions=[]}
        addSubview(child)
    }
    public override func hitTest(_ point:NSPoint)->NSView?{nil}
    @objc(setNumberContextRevision:) public func setNumberContextRevision(_ value:Int){
        if data.numberContext != value {data.numberContext=value}
    }
    @objc(setRollingAllowed:) public func setRollingAllowed(_ value:Bool){
        if data.allowRolling != value {data.allowRolling=value}
    }
    @objc(setWatts:size:dim:trailing:) public func setWatts(_ s:String,size:CGFloat,dim:Bool,trailing:Bool){
        if data.target != s {data.target=s}
        if data.size != size {data.size=size}
        if data.dim != dim {data.dim=dim}
        let alignment=trailing ? 1:0
        if data.alignment != alignment {data.alignment=alignment}
    }
    @objc(setNumberText:size:alignment:detailFont:) public func setNumberText(_ s:String,size:CGFloat,alignment:Int,detailFont:Bool){
        if data.target != s {data.target=s}
        if data.size != size {data.size=size}
        if data.alignment != alignment {data.alignment=alignment}
        if data.detailFont != detailFont {data.detailFont=detailFont}
    }
    @objc(canDisplayNumber:decimalSeparator:) public static func canDisplayNumber(_ s:String,decimalSeparator:String)->Bool{
        PowerNumberToken(s,separator:decimalSeparator) != nil
    }
    @objc(setDecimalSeparator:presentationRevision:) public func setDecimalSeparator(_ decimal:String,presentationRevision revision:Int) {
        let next=PowerWattFormat(separator:decimal,revision:revision)
        if next != data.presentation {data.presentation=next}
    }
    @objc(setBalanceWatts:routeRevision:animated:) public func setBalanceWatts(_ s:String,routeRevision:Int,animated:Bool) {
        let before=data.balance
        var balance=before ?? BalanceReadoutState()
        balance.update(s,routeRevision:routeRevision,allowsRolling:animated,separator:data.presentation.separator)
        if before?.text != balance.text || before?.epoch != balance.epoch {data.balance=balance}
    }
    @objc public func balanceProbe()->[String:Any] {
        guard let balance=data.balance else{return [:]}
        return ["label":balance.text,"replacementEpoch":balance.epoch]
    }
}

private func glassPath(_ item:GlassItem)->Path {
    let r=item.frame
    return item.silhouette.path(in:CGRect(origin:.zero,size:r.size)).offsetBy(dx:r.minX,dy:r.minY)
}

private struct FlowGraphPlan {
    let bands:[GlassItem]
    let transit:FlowTransitGeometry
    let nodes:[GlassResponseCue]
    let hubMask:GlassItem?
    let hubShift:CGFloat
    let outletShift:CGFloat
    static func proposedTransit(_ items:[GlassItem])->FlowTransitGeometry? {
        let bands=items.filter(\.pulseEligible)
        guard let first=bands.first(where:{$0.pulseRoute == .source}) else{return nil}
        let mac=items.first{$0.id=="node/Mac"}
        let leading=first.start.x
        let hub=mac?.frame.midX ?? first.end.x
        let trailing=max(mac?.frame.maxX ?? first.end.x,bands.map{ $0.end.x }.max() ?? first.end.x)
        let width=max(46,min(113,(first.end.x-leading)*1.13))
        return FlowTransitGeometry(leading:leading,hub:hub,trailing:trailing,width:width)
    }
    init?(_ items:[GlassItem],packet:EmittedFlowPacket?){
        guard let transit=packet?.transit ?? Self.proposedTransit(items) else{return nil}
        let all=items.filter(\.pulseEligible)
        let bands=all.filter{packet?.routes.contains($0.id)==true}
        let sources=(packet==nil ? all:bands).filter{$0.pulseRoute == .source}
        let nodeMap=Dictionary(uniqueKeysWithValues:items.filter{!$0.isBand}.map{(String($0.id.dropFirst(5)),$0)})
        self.transit=transit
        self.hubShift=packet?.hubShift ?? 0
        self.outletShift=packet?.outletShift ?? 0
        self.bands=bands
        self.hubMask=bands.contains{$0.pulseRoute == .source} ? nodeMap["Mac"]:nil
        var map:[String:GlassResponseCue]=[:]
        func register(_ key:String,_ role:GlassResponseCue.Role,_ when:Double,seamX:CGFloat,handoff:Double?=nil) {
            guard let item=nodeMap[key],map[key].map({$0.beginsAt>when}) ?? true else{return}
            map[key]=GlassResponseCue(id:key,role:role,beginsAt:when,handsOffAt:handoff,seamX:seamX,frame:item.frame,mask:glassPath(item),visibility:item.pulseVisibility)
        }
        for source in sources{
            guard let key=source.pulseNodeID,let node=items.first(where:{!$0.isBand && $0.pulseNodeID == key}) else{continue}
            let handoff=transit.handoff(at:source.start.x)
            register(String(node.id.dropFirst(5)),.input,
                     handoff-FlowGlassEnvelope.build-FlowGlassEnvelope.settle,seamX:source.start.x,handoff:handoff)
        }
        for band in bands {
            guard let sink=band.pulseSink,nodeMap[sink] != nil,
                  let arrival=packet?.arrivals[band.id] else{continue}
            let seam=band.end.x
            switch band.pulseRoute {
            case .load: register(sink,.consumer,arrival,seamX:seam)
            case .charge: register(sink,.chargingBattery,arrival,seamX:seam)
            // An actual difference in the live ledger, never a named device.
            case .balance: register(sink,.unallocated,arrival,seamX:seam)
            case .source, .none: break
            }
        }
        self.nodes=map.values.sorted{$0.id<$1.id}
    }
}

// Optical transport: one vertical profile swept across both ribbon masks and
// the Mac window. Only terminal blocks are owned by GlassNodeResponseLayer.
private struct TransmissionSweepPainter {
    let plan:FlowGraphPlan
    let forks:[RibbonFork]
    let elapsed:Double
    let appearance:ColorScheme

    private let champagne = SIMD3<Double>(0.91,0.87,0.80)
    private let silver = SIMD3<Double>(0.81,0.87,0.95)
    private let steel = SIMD3<Double>(0.72,0.82,0.94)
    private let mist = SIMD3<Double>(0.78,0.88,0.91)
    private let leaf = SIMD3<Double>(0.74,0.87,0.81)


    private func light(_ item:GlassItem,x:CGFloat)->(SIMD3<Double>,Double) {
        let flow=plan.transit
        let incoming=FlowStageTiming.smooth((x-flow.leading)/max(1,flow.hub-flow.leading))
        let outgoing=FlowStageTiming.smooth((x-flow.hub)/max(1,flow.trailing-flow.hub))
        switch item.pulseRoute {
        case .source:
            let warm=item.pulseNodeID == .battery ? SIMD3<Double>(0.90,0.84,0.77):champagne
            return (warm+(steel-warm)*incoming,1)
        case .charge: return (silver+(leaf-silver)*incoming,0.86)
        case .load: return (steel+(mist-steel)*outgoing,0.97)
        case .balance: return (steel+(mist-steel)*outgoing,0.86)
        case .none: return (silver,0)
        }
    }
    private func fillSweep(in path:Path,bounds:CGRect,x:CGFloat,color:SIMD3<Double>,weight:Double,
                           band:GlassItem?=nil,context:CGContext) {
        // The outlet shares the moving Mac's departure edge. Compress the
        // travelling profile with that span while preserving its arrival.
        var x=x+plan.hubShift, width=plan.transit.width
        if let output=band, output.profile=="output", plan.hubShift>0 {
            let span=output.end.x-output.start.x
            let scale=span/(span+plan.hubShift-plan.outletShift)
            x=output.start.x+(x-output.start.x)*scale
            width*=scale
        }
        guard x>=bounds.minX-width*0.5,x<=bounds.maxX+width*0.5 else{return}
        // The first transmitted band uses the public v1.0.1 optical
        // amplitude. Preserve the current sweep across Mac and its outputs.
        let nativeAlpha=(appearance == .dark ? 0.39:0.32)*weight*(band?.profile=="input" ? 1:1.18)*(band?.pulseVisibility ?? 1)
        let stops:[(CGFloat,Double)]=[(0,0),(0.17,0.15),(0.34,0.57),(FlowStageTiming.crestStop,1),(0.67,0.59),(0.84,0.16),(1,0)]
        // Vertical brightness ridge; only translate along x, never tilt.
        let y=bounds.midY,half=width*0.5
        drawOpticalGradient(context,path:path,from:CGPoint(x:x-half,y:y),to:CGPoint(x:x+half,y:y),
                            rgb:color,stops:stops.map{($0.0,$0.1*nativeAlpha)})
    }
    private func drawGrouped(_ fork:RibbonFork,admitted:[GlassItem],x:CGFloat,context:CGContext) {
        guard !admitted.isEmpty else{return}
        let r=fork.frame
        let mask=fork.silhouette.path(in:CGRect(origin:.zero,size:r.size)).offsetBy(dx:r.minX,dy:r.minY)
        // One full-silhouette paint on a fully admitted fork. The center of the neck
        // is not in any old individually rounded ribbon, so separate intersections miss it.
        if admitted.count==fork.itemIDs.count {
            let total=admitted.reduce(0.0){$0+Double($1.thickness)}
            let color=admitted.reduce(SIMD3<Double>.zero){$0+light($1,x:x).0*(Double($1.thickness)/total)}
            let weight=admitted.reduce(0.0){$0+light($1,x:x).1*(Double($1.thickness)/total)}
            fillSweep(in:mask,bounds:r,x:x,color:color,weight:weight,band:admitted[0],context:context)
            return
        }
        // Mid-round output insertion is deliberately dark until the next emission.
        // Use a union of the admitted slices inside the fork, with only one blend.
        context.saveGState()
        defer {context.restoreGState()}
        context.addPath(mask.cgPath);context.clip()
        func admittedSlice(_ band:GlassItem)->Path{
            guard fork.sharedOutlet else{return glassPath(band)}
            let frame=band.frame
            return SharedOutletFan.opticalSlice(CGRect(origin:.zero,size:frame.size),
                start:band.start.y-frame.minY,end:band.end.y-frame.minY,thickness:band.thickness)
                .offsetBy(dx:frame.minX,dy:frame.minY)
        }
        if #available(macOS 14.0, *) {
            var admittedMask=admittedSlice(admitted[0])
            for band in admitted.dropFirst() {admittedMask=admittedMask.union(admittedSlice(band))}
            let (color,weight)=light(admitted[0],x:x)
            fillSweep(in:admittedMask,bounds:r,x:x,color:color,weight:weight,band:admitted[0],context:context)
        } else {
            for band in admitted {
                let (color,weight)=light(band,x:x)
                fillSweep(in:admittedSlice(band),bounds:band.frame,x:x,color:color,weight:weight,band:band,context:context)
            }
        }
    }
    func draw(in context:CGContext) {
        guard let x=plan.transit.wave(at:elapsed) else{return}
        let bandByID=Dictionary(uniqueKeysWithValues:plan.bands.map{($0.id,$0)})
        let grouped=Set(forks.flatMap(\.itemIDs))
        for fork in forks {
            drawGrouped(fork,admitted:fork.itemIDs.compactMap{bandByID[$0]},x:x,context:context)
        }
        for band in plan.bands where !grouped.contains(band.id) {
            let (color,weight)=light(band,x:x)
            fillSweep(in:glassPath(band),bounds:band.frame,x:x,color:color,weight:weight,band:band,context:context)
        }
        if let hub=plan.hubMask {
            fillSweep(in:glassPath(hub),bounds:hub.frame,x:x,color:steel,weight:0.65,context:context)
        }
    }
}

// One emitted round, resolved once. Only the elapsed time changes per frame.
private struct FlowLightingRound {
    let start:Double
    let plan:FlowGraphPlan
    let forks:[RibbonFork]
    let plotSize:CGSize
    let appearance:ColorScheme

    func image(at elapsed:Double)->CGImage? {
        let w=Int((plotSize.width*2).rounded(.up)),h=Int((plotSize.height*2).rounded(.up))
        guard w>0,h>0, w<=4096, h<=4096,
              let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                space:PowerOpticalSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else{return nil}
        ctx.translateBy(x:0,y:CGFloat(h))
        ctx.scaleBy(x:2,y:-2)
        TransmissionSweepPainter(plan:plan,forks:forks,elapsed:elapsed,appearance:appearance).draw(in:ctx)
        GlassNodeResponsePainter(cues:plan.nodes,elapsed:elapsed,appearance:appearance).draw(in:ctx)
        return ctx.makeImage()
    }
}

// The light owns its layer and frame clock. A SwiftUI TimelineView here made
// every frame re-evaluate the Liquid Glass graph that shares its hosting view,
// which cost most of a CPU core and inflated the very watts being displayed.
@MainActor private final class FlowLightingView:NSView {
    private static let framesPerSecond=60.0
    private var round:FlowLightingRound?
    private var frameLink:AnyObject?
    private var frameTimer:Timer?

    override init(frame:NSRect) {
        super.init(frame:frame)
        let light=CALayer()
        light.contentsGravity = .resize
        light.magnificationFilter = .nearest
        layer=light
        wantsLayer=true
    }
    required init?(coder:NSCoder) {nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func isAccessibilityElement()->Bool {false}
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }
    func show(_ next:FlowLightingRound?) {
        round=next
        refresh()
    }
    private func refresh() {
        guard round != nil,window != nil else{stop();present(nil);return}
        startClock()
        drawFrame()
    }
    private func startClock() {
        guard frameLink==nil,frameTimer==nil else{return}
        if #available(macOS 14.0, *) {
            let link=displayLink(target:self,selector:#selector(drawFrame))
            let rate=Float(Self.framesPerSecond)
            link.preferredFrameRateRange=CAFrameRateRange(minimum:rate*0.5,maximum:rate,preferred:rate)
            link.add(to:.main,forMode:.common)
            frameLink=link
        } else {
            let t=Timer(timeInterval:1/Self.framesPerSecond,target:self,selector:#selector(drawFrame),userInfo:nil,repeats:true)
            RunLoop.main.add(t,forMode:.common)
            frameTimer=t
        }
    }
    // Both clocks retain their target, so leaving the window must end them.
    private func stop() {
        if #available(macOS 14.0, *) {(frameLink as? CADisplayLink)?.invalidate()}
        frameLink=nil
        frameTimer?.invalidate();frameTimer=nil
    }
    @objc private func drawFrame() {
        guard let round else{return}
        present(round.image(at:CACurrentMediaTime()-round.start))
    }
    private func present(_ image:CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents=image
        CATransaction.commit()
    }
}

private struct FlowLightingSurface:NSViewRepresentable {
    let round:FlowLightingRound?
    func makeNSView(context:Context)->FlowLightingView {FlowLightingView(frame:.zero)}
    func updateNSView(_ view:FlowLightingView,context:Context) {view.show(round)}
    static func dismantleNSView(_ view:FlowLightingView,coordinator:()) {view.show(nil)}
}

private struct GraphLightingEffects: View {
    @ObservedObject var clock:FlowStageClock
    let items:[GlassItem]
    let forks:[RibbonFork]
    let plotSize:CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var appearance
    private var round:FlowLightingRound? {
        guard let start=clock.start,!reduceMotion,
              let plan=FlowGraphPlan(items,packet:clock.packet) else{return nil}
        return FlowLightingRound(start:start,plan:plan,forks:forks,plotSize:plotSize,appearance:appearance)
    }
    var body:some View {
        FlowLightingSurface(round:round)
            .frame(width:plotSize.width,height:plotSize.height,alignment:.topLeading)
            .clipped()
            .allowsHitTesting(false)
    }
}

@MainActor private final class ChartGlass: ObservableObject {
    @Published var items: [GlassItem] = []
    var labelPoints:[String:CGPoint]=[:]
    var outputOpacity:CGFloat=1
    @Published var rollEnabled=false
    @Published var numberContext=0
    var balance=BalanceReadoutState()
    var presentation=PowerWattFormat()
}

private struct StreamChart: View {
    @ObservedObject var glass:ChartGlass
    let pulse: FlowStageClock
    @Namespace private var liquid
    @Environment(\.colorScheme) private var appearance

    private func dashed(_ item:GlassItem)->some View {
        Path { p in
            let bend=(item.end.x-item.start.x)*0.54
            p.move(to:item.start)
            p.addCurve(to:item.end,control1:.init(x:item.start.x+bend,y:item.start.y),
                       control2:.init(x:item.end.x-bend,y:item.end.y))
        }.stroke(item.tint.opacity(0.62),style:StrokeStyle(lineWidth:1.2,lineCap:.round,dash:[2,3]))
    }

    @ViewBuilder private func surface(_ item:GlassItem)->some View {
        let shape=item.silhouette
        if #available(macOS 26.0, *) {
            let finish: Glass = item.interactive ? .regular.tint(item.tint.opacity(item.tintOpacity)).interactive() :
                .regular.tint(item.tint.opacity(item.tintOpacity))
            Color.clear
                .frame(width:item.frame.width,height:item.frame.height)
                .glassEffect(finish,in:shape)
                .glassEffectID(item.id,in:liquid)
                .overlay { shape.stroke(Color.white.opacity(appearance == .dark ? 0.20:0.30),lineWidth:0.65).clipShape(shape) }
                .position(x:item.frame.midX,y:item.frame.midY)
        } else {
            // Older systems do not have Liquid Glass. Fill and thin fallback
            // border share the same exact path; no independent rounded rect.
            shape.fill(LinearGradient(colors:[item.tint.opacity(0.18),item.tint.opacity(0.34)],
                                      startPoint:.leading,endPoint:.trailing))
                .overlay(shape.stroke(item.tint.opacity(appearance == .dark ? 0.36 : 0.55),lineWidth:0.6))
                .frame(width:item.frame.width,height:item.frame.height)
                .position(x:item.frame.midX,y:item.frame.midY)
        }
    }
    private var forks: [RibbonFork] { RibbonFork.groups(glass.items) }

    @ViewBuilder private func forkSurface(_ fork:RibbonFork)->some View {
        let shape=fork.silhouette
        if #available(macOS 26.0,*) {
            Color.clear.frame(width:fork.frame.width,height:fork.frame.height)
                .glassEffect(.regular.tint(Color.gray.opacity(fork.entry ? 0.13:0.10)),in:shape)
                .glassEffectID(fork.id,in:liquid)
                .overlay { shape.stroke(Color.white.opacity(appearance == .dark ? 0.20:0.30),lineWidth:0.65).clipShape(shape) }
                .position(x:fork.frame.midX,y:fork.frame.midY)
        } else {
            shape.fill(Color.gray.opacity(0.28)).overlay(shape.stroke(Color.gray.opacity(0.55),lineWidth:0.6))
                .frame(width:fork.frame.width,height:fork.frame.height)
                .position(x:fork.frame.midX,y:fork.frame.midY)
        }
    }

    private var solid:some View {
        let forks=forks, grouped=Set(forks.flatMap(\.itemIDs))
        return ZStack(alignment:.topLeading) {
            ForEach(forks) { fork in forkSurface(fork) }
            ForEach(glass.items.filter { !$0.dotted && !grouped.contains($0.id) }) { item in surface(item) }
        }
    }
    var body:some View {
        GeometryReader { view in
            ZStack(alignment:.topLeading) {
                if #available(macOS 26.0, *) {
                    GlassEffectContainer(spacing:0) { solid }
                } else { solid }
                GraphLightingEffects(clock:pulse,items:glass.items,forks:forks,plotSize:view.size)
                    .position(x:view.size.width/2,y:view.size.height/2)
                ForEach(glass.items.filter(\.dotted)) { item in dashed(item) }
                // Rolling digits are blurred each frame. Left to the CPU that kept a core busy
                // for most of every second; the same system transition is cheap on the GPU.
                ZStack(alignment:.topLeading) {
                ForEach(glass.items.filter(\.showLabel)) { item in
                    Group {
                        if item.id==GlassItem.balanceID {
                            WattText(item.label,enabled:glass.rollEnabled && !item.dotted,rollDuration:BalanceReadoutState.wheelDuration,format:glass.presentation)
                                .id(glass.balance.epoch).transition(.identity)
                        } else {WattText(item.label,enabled:glass.rollEnabled && !item.dotted,format:glass.presentation)}
                    }
                        .id([glass.presentation.revision,glass.numberContext]).transition(.identity)
                        .opacity(item.profile=="output" ? Double(glass.outputOpacity):1)
                        .font(.system(size:item.dotted ? 10:10.6,weight:.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                        .shadow(color:appearance == .dark ? .black.opacity(0.45):.white.opacity(0.60),radius:1.1)
                        .fixedSize()
                        .position(RibbonLabelPlacement.textPosition(glass.labelPoints[item.id] ??
                            RibbonFork.legacyLabelPoint(for:item,in:forks),item:item))
                }
                }
                .frame(width:view.size.width,height:view.size.height,alignment:.topLeading)
                .drawingGroup()
            }
            .frame(width:view.size.width,height:view.size.height,alignment:.topLeading)
        }
        .accessibilityHidden(true) // AppKit exposes the semantic nodes and buttons.
        .allowsHitTesting(false)
    }
}

@MainActor @objc(PFLiquidBandView)
public final class PFLiquidBandView:NSView {
    private let glass=ChartGlass()
    private let sourcePulse=FlowStageClock()
    private var pulseEnabled=false
    private var numericRollingAllowed=true
    @objc(setNumericRollingAllowed:) public func setNumericRollingAllowed(_ allowed:Bool){
        numericRollingAllowed=allowed
        if !allowed && glass.rollEnabled {glass.rollEnabled=false}
    }
    private var eligibleCount=0
    private var sourceCount=0
    private var sourceSignature:String?
    private var pulsePaths=FlowPulsePaths()
    private var foldedLoads=Set<String>()
    private var proposedTransit:FlowTransitGeometry?
    private var pulseAccessibilityObserver:NSObjectProtocol?
    private var pulseWindowObservers:[NSObjectProtocol]=[]
    private var start:[GlassItem]=[], end:[GlassItem]=[]
    private var optionalReflow=false
    private var waitingOutputs=Set<String>()
    private var oldLabelPoints:[String:CGPoint]=[:],newLabelPoints:[String:CGPoint]=[:]
    private var began:Double=0
    private var timer:Timer?
    private let duration=0.64
    private var progress=1.0
    private var transitions=0
    private var retargets=0
    @objc public var didMoveNodes: (([String:[NSNumber]])->Void)?

    public override init(frame frameRect:NSRect) {super.init(frame:frameRect);install()}
    public required init?(coder:NSCoder) {super.init(coder:coder);install()}
    private func install() {
        let h=NSHostingView(rootView:StreamChart(glass:glass,pulse:sourcePulse));h.frame=bounds
        pulseAccessibilityObserver=NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil,queue:.main
        ){ [weak self] _ in MainActor.assumeIsolated { self?.updatePulse() } }
        h.autoresizingMask=[.width,.height]
        if #available(macOS 13.0, *) {h.sizingOptions=[]}
        addSubview(h)
    }
    public override func hitTest(_ point:NSPoint)->NSView? {nil}
    public override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        if window==nil {timer?.invalidate();timer=nil;progress=1;optionalReflow=false;waitingOutputs=[];publish(end,positions:newLabelPoints)}
        let center=NotificationCenter.default
        pulseWindowObservers.forEach(center.removeObserver)
        pulseWindowObservers.removeAll()
        if let w=window {
            for name in [NSWindow.didChangeOcclusionStateNotification,NSWindow.willCloseNotification] {
                pulseWindowObservers.append(center.addObserver(forName:name,object:w,queue:.main) { [weak self] note in
                    MainActor.assumeIsolated {
                        if note.name==NSWindow.willCloseNotification {self?.sourcePulse.update(source:nil)}
                        else {self?.updatePulse()}
                    }
                })
            }
        }
        updatePulse()
    }
    deinit {
        if let token=pulseAccessibilityObserver {NSWorkspace.shared.notificationCenter.removeObserver(token)}
        pulseWindowObservers.forEach(NotificationCenter.default.removeObserver)
    }
    private func updatePulse() {
        let allowed=pulseEnabled && sourceCount>0 && !reduceMotion &&
            window?.isVisible==true && window?.occlusionState.contains(.visible)==true
        sourcePulse.update(source:allowed ? sourceSignature:nil,paths:pulsePaths,transit:proposedTransit)
    }
    @objc(setPulseEnabled:) public func setPulseEnabled(_ enabled:Bool) {
        pulseEnabled=enabled;updatePulse()
    }
    @objc public func pulseProbe()->[String:Any] {
        let elapsed=sourcePulse.start.map { min(FlowStageTiming.active,max(0,CACurrentMediaTime()-$0)) }
        let plan=FlowGraphPlan(glass.items,packet:sourcePulse.packet)
        let cues=plan?.nodes ?? []
        var result:[String:Any]=[
            "enabled":pulseEnabled,"active":elapsed != nil,"phase":elapsed.map{$0 / FlowStageTiming.active} ?? -1,
            "elapsed":elapsed ?? -1,"eligibleCount":eligibleCount,"sourceCount":sourceCount,"reduced":reduceMotion,"cycles":sourcePulse.cycles,
            "admittedRoutes":plan?.bands.map{String($0.id.dropFirst(5))}.sorted() ?? [],
            "measuredRoutes":pulsePaths.routes.sorted().map{String($0.dropFirst(5))},
            "packetEmitted":sourcePulse.packet != nil,
            "hubMask":plan?.hubMask.map{[$0.frame.minX,$0.frame.maxX]} ?? [],
            "sweepWidth":plan?.transit.width ?? 0,
            "nodeCues":cues.map{["id":$0.id,"role":$0.role.rawValue,"arrivesAt":$0.beginsAt,"handsOffAt":$0.handsOffAt ?? -1,
                                   "peakAt":$0.peakAt,"endsAt":$0.endsAt,"seamX":$0.seamX]}
        ]
        if let elapsed, let plan {
            result["waveX"]=sourcePulse.packet==nil ? -1:(plan.transit.wave(at:elapsed).map{Double($0)} ?? -1)
            result["nodes"]=Dictionary(uniqueKeysWithValues:cues.map{($0.id,$0.amount(at:elapsed))})
            result["nodeFocus"]=Dictionary(uniqueKeysWithValues:cues.map{($0.id,0.0)})
        } else { result["waveX"] = -1; result["nodes"] = [String:Double]() }
        return result
    }
    private var reduceMotion:Bool {NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
    private func publish(_ items:[GlassItem],positions:[String:CGPoint]) {
        glass.labelPoints=positions
        glass.items=items
        var paths=FlowPulsePaths()
        for item in items where item.pulseEligible {
            paths.routes.insert(item.id)
            if item.pulseRoute == .source {paths.inlet=item.end.x}
            if item.pulseRoute == .charge {paths.chargingPath=item.id}
            if item.pulseSink != nil {paths.receiverEdges[item.id]=item.end.x}
        }
        eligibleCount=paths.routes.count
        paths.routes.formUnion(disclosure?.loads ?? foldedLoads)
        pulsePaths=paths
        let inputs=items.compactMap(\.pulseSourceIdentity).sorted()
        sourceCount=inputs.count
        sourceSignature=inputs.isEmpty ? nil:inputs.joined(separator:"|")
        proposedTransit=FlowGraphPlan.proposedTransit(items)
        updatePulse()
        var rects=Dictionary(uniqueKeysWithValues:items.filter { !$0.isBand && !$0.formingOptional }.map{ i in
            (String(i.id.dropFirst(5)),[i.frame.origin.x,i.frame.origin.y,i.frame.width,i.frame.height].map { NSNumber(value:Double($0)) })
        })
        // The text is easier to hit than a thin branch. Keep each target on
        // its own side of the midpoint between adjacent visible readings.
        let labels=items.filter { $0.showLabel && !$0.label.isEmpty && positions[$0.id] != nil &&
            ($0.profile != "output" || glass.outputOpacity >= 0.8) }
        for item in labels {
            guard let point=positions[item.id] else {continue}
            let center=RibbonLabelPlacement.textPosition(point,item:item)
            var halfHeight:CGFloat=11
            for other in labels where other.profile==item.profile && other.id != item.id {
                guard let p=positions[other.id] else {continue}
                let y=RibbonLabelPlacement.textPosition(p,item:other).y
                halfHeight=min(halfHeight,abs(y-center.y)/2)
            }
            let halfWidth=min(35,center.x-item.start.x,item.end.x-center.x)
            if halfWidth>0 && halfHeight>0 {
                rects[item.id]=[center.x-halfWidth,center.y-halfHeight,2*halfWidth,2*halfHeight].map{NSNumber(value:Double($0))}
            }
        }
        didMoveNodes?(rects)
    }
    // Freeze the two actual layouts for one disclosure. In particular, charging
    // and dual-source machines do not share a fixed centre or inlet thickness.
    private struct Disclosure {
        let compact: [String:GlassItem]
        let expanded: [GlassItem]
        let loads: Set<String>
        let smallLabels, fullLabels: [String:CGPoint]
        let outlet: CGPoint
    }
    private var disclosure: Disclosure?

    @objc(prepareCompact:nodes:height:expanded:nodes:height:opening:)
    public func prepareDisclosure(_ small:[[String:Any]], smallNodes:[[String:Any]], smallHeight:CGFloat,
                                  full:[[String:Any]], fullNodes:[[String:Any]], fullHeight:CGFloat, opening:Bool) {
        var a=small.compactMap(GlassItem.init(band:))+smallNodes.compactMap(GlassItem.init(node:))
        var b=full.compactMap(GlassItem.init(band:))+fullNodes.compactMap(GlassItem.init(node:))
        var smallLabels=RibbonLabelPlacement.plan(a,height:smallHeight)
        var fullLabels=RibbonLabelPlacement.plan(b,height:fullHeight)
        // If a sensor-driven reflow is still running, depart from its visible
        // frame. Never let the sampling timer and the disclosure race.
        if timer != nil {
            let current=opening ? a:b
            if current.map(\.id)==glass.items.map(\.id) && !glass.items.contains(where: \.formingOptional) {
                if opening {a=glass.items;smallLabels=glass.labelPoints}
                else {b=glass.items;fullLabels=glass.labelPoints}
            }
        }
        timer?.invalidate();timer=nil;progress=1;optionalReflow=false;waitingOutputs=[]
        guard let mac=a.first(where:{$0.id=="node/Mac"}) else {return}
        disclosure=Disclosure(compact:Dictionary(uniqueKeysWithValues:a.map{($0.id,$0)}),
                              expanded:b,loads:Set(b.filter{$0.pulseEligible && $0.profile=="output"}.map(\.id)),
                              smallLabels:smallLabels,fullLabels:fullLabels,
                              outlet:CGPoint(x:mac.frame.maxX,y:mac.frame.midY))
        glass.rollEnabled=false
        glass.balance.update(b.first{$0.id==GlassItem.balanceID}?.label ?? "—",
                             routeRevision:balanceRouteRevision,allowsRolling:false,separator:glass.presentation.separator)
    }
    @objc(showDisclosure:)
    public func showDisclosure(_ amount:CGFloat) {
        guard let plan=disclosure else {return}
        var positions:[String:CGPoint]=[:]
        // All new branches share a seam on the right edge of the compact Mac.
        // Endpoint interpolation keeps the original forks joined throughout.
        let firstContour:CGFloat=0.035
        let visibility=FlowStageTiming.smooth((amount-firstContour)/(0.70-firstContour))
        let moved=plan.expanded.compactMap { target -> GlassItem? in
            let existing=plan.compact[target.id]
            if existing==nil && amount<firstContour {return nil}
            let old=existing ?? GlassItem(collapsing:target,sourceY:plan.outlet.y,
                                         terminalY:plan.outlet.y,edge:plan.outlet.x)
            if let b=plan.fullLabels[target.id] {
                let a=plan.smallLabels[target.id] ?? plan.outlet
                positions[target.id]=CGPoint(x:a.x+(b.x-a.x)*amount,y:a.y+(b.y-a.y)*amount)
            }
            var item=GlassItem(toward:target,from:old,t:amount)
            // Only folding outlets fade, from their first visible contour
            // until the corresponding glyph reaches full opacity.
            if existing==nil {item.pulseVisibility=visibility}
            return item
        }
        // Do not squeeze labels into the narrow gap as the Mac moves.
        glass.outputOpacity=Self.easedGeometry(Double((amount-0.52)/0.38))
        publish(moved,positions:positions)
    }
    @objc public func endDisclosure() {
        disclosure=nil
        glass.outputOpacity=1
    }
    @objc(disclosureAmount:opening:)
    public static func disclosureAmount(_ phase:Double,opening:Bool)->CGFloat {
        // Closing counts phase down. Mirror both time and distance to keep the same ease-out.
        let distance = FlowStageTiming.revealDestinations(opening ? phase : 1 - phase)
        return CGFloat(opening ? distance : 1 - distance)
    }

    // Only needed on a reversal. Both curves are monotonic from compact to
    // expanded, but the same position occurs at different times on each.
    @objc(disclosurePhaseForAmount:opening:)
    public static func disclosurePhase(for amount:CGFloat,opening:Bool)->Double {
        if amount<=0 || amount>=1 {return Double(amount)}
        var lo=0.0,hi=1.0
        for _ in 0..<20 {
            let mid=(lo+hi)/2
            if disclosureAmount(mid,opening:opening)<amount {lo=mid} else {hi=mid}
        }
        return (lo+hi)/2
    }
    @objc(easedGeometry:)
    public static func easedGeometry(_ x:Double)->CGFloat {
        let f=max(0,min(1,x))
        // Quintic ease-in-out is flat in both velocity and acceleration at rest.
        return CGFloat(f*f*f*(10+f*(-15+6*f)))
    }
    private static let optionalIDs:Set<String>=[
        "band/Mac→USB","band/Mac→Wi-Fi","node/USB 外供","node/Wi-Fi"
    ]
    private func publishReflow(_ phase:Double){
        let smooth=Self.easedGeometry(phase)
        // A newcomer starts at zero width; show its real developing
        // contour while the neighboring cards make room, but wait until
        // nearly settled to display its label, icon, and hit target.
        let pairs=zip(end,start).filter{smooth>0.0008 || !waitingOutputs.contains($0.0.id)}
        // Keep both ends of every retained path on the same phase as its
        // node. Do not re-pack the old start edges in the first/entry frame.
        var positions:[String:CGPoint]=[:]
        let moved=pairs.map{target,old in
            if let b=newLabelPoints[target.id] {
                let a=oldLabelPoints[target.id] ?? b
                positions[target.id]=CGPoint(x:a.x+(b.x-a.x)*smooth,y:a.y+(b.y-a.y)*smooth)
            }
            let forming=waitingOutputs.contains(target.id) && phase<0.94
            return GlassItem(toward:target,from:old,t:smooth,forming:forming)
        }
        publish(moved,positions:positions)
    }
    private func collapsedOptional(_ n:GlassItem,among target:[GlassItem],
                                   previous:[String:GlassItem])->GlassItem {
        let bandOrder=target.filter{$0.isBand&&$0.profile=="output"}.sorted{$0.start.y<$1.start.y}
        let nodeOrder=target.filter{!$0.isBand&&$0.profile=="output"}.sorted{$0.frame.midY<$1.frame.midY}
        func seam(id:String,in order:[GlassItem],edge:(GlassItem)->ClosedRange<CGFloat>,
                  fallback:CGFloat)->CGFloat {
            guard let i=order.firstIndex(where:{$0.id==id}) else{return fallback}
            let above=order[..<i].reversed().compactMap{previous[$0.id]}.first.map{edge($0).upperBound}
            let below=order[(i+1)...].compactMap{previous[$0.id]}.first.map{edge($0).lowerBound}
            if let above, let below {return (above+below)*0.5}
            return above ?? below ?? fallback
        }
        let nodeID=n.isBand ? n.pulseSink.map{"node/"+$0} : n.id
        let terminal=nodeID.map{ id in
            seam(id:id,in:nodeOrder,edge:{$0.frame.minY...$0.frame.maxY},fallback:n.end.y)
        } ?? n.end.y
        let source=n.isBand ? seam(id:n.id,in:bandOrder,edge:{
            ($0.start.y-$0.thickness*0.5)...($0.start.y+$0.thickness*0.5)
        },fallback:n.start.y) : terminal
        return GlassItem(collapsing:n,sourceY:source,terminalY:terminal)
    }
    @objc private func tick(_ t:Timer){
        if reduceMotion || window?.isVisible != true {
            t.invalidate();timer=nil;progress=1;optionalReflow=false;waitingOutputs=[];publish(end,positions:newLabelPoints);return
        }
        let f=max(0,min(1,(CACurrentMediaTime()-began)/duration))
        progress=f
        if f>=1{t.invalidate();timer=nil;optionalReflow=false;waitingOutputs=[];publish(end,positions:newLabelPoints)}
        else {publishReflow(f)}
    }
    @objc(setNumberContextRevision:) public func setNumberContextRevision(_ value:Int){
        if glass.numberContext != value {glass.numberContext=value}
    }
    @objc(setDecimalSeparator:presentationRevision:) public func setDecimalSeparator(_ decimal:String,presentationRevision revision:Int) {
        glass.presentation=PowerWattFormat(separator:decimal,revision:revision)
    }
    @objc public private(set) var balanceRouteRevision=0
    @objc(setStreams:nodes:foldedLoads:animated:)
    public func setStreams(_ payload:[[String:Any]],nodes:[[String:Any]],foldedLoads:[String],animated:Bool) {
        self.foldedLoads=Set(foldedLoads.map{"band/"+$0})
        let next=payload.compactMap(GlassItem.init(band:))+nodes.compactMap(GlassItem.init(node:))
        let visible=glass.items
        func signature(_ item:GlassItem)->String {item.id+(item.dotted ? "/unknown":"/known")}
        let targetTopology=timer==nil ? visible:end
        let topology=next.map(signature)==visible.map(signature)
        let sameTarget=next.map(signature)==targetTopology.map(signature)
        let sameSupply=targetTopology.compactMap(\.pulseSourceIdentity)==next.compactMap(\.pulseSourceIdentity)
        let sameConfirmedSupply=sameSupply && !next.compactMap(\.pulseSourceIdentity).isEmpty
        let stableKeys=next.filter{!Self.optionalIDs.contains($0.id)}.map(signature)
        let onlyOptional=stableKeys == targetTopology.filter{!Self.optionalIDs.contains($0.id)}.map(signature)
        // Unknown/dotted transitions still take the conservative immediate
        // path; only a verified USB/Wi-Fi presence change uses the reflow.
        let optionalChange = !sameTarget && sameConfirmedSupply && onlyOptional &&
            next.filter{Self.optionalIDs.contains($0.id)}.allSatisfy{!$0.dotted} &&
            targetTopology.filter{Self.optionalIDs.contains($0.id)}.allSatisfy{!$0.dotted}
        // Keep the graph and footer on the target topology epoch. An
        // intentionally deferred view must not reset this on each redraw.
        if !sameTarget || !sameSupply {balanceRouteRevision += 1}
        let balanceText=next.first{$0.id==GlassItem.balanceID}?.label ?? "—"
        // Numeric animation is independent of the chart's geometry/size
        // transition. Keep retained measured labels alive in a USB/Wi-Fi
        // reflow; a new route mounts without inheriting another route's text.
        let roll = numericRollingAllowed && !reduceMotion && sameSupply && onlyOptional
        if glass.rollEnabled != roll {glass.rollEnabled=roll}
        glass.balance.update(balanceText,routeRevision:balanceRouteRevision,allowsRolling:roll && sameTarget,separator:glass.presentation.separator)
        func hasGeometryChange(_ a:GlassItem,_ b:GlassItem)->Bool {
            a.id != b.id || a.frame != b.frame || a.start != b.start || a.end != b.end || a.thickness != b.thickness || a.fixedInletCollar != b.fixedInletCollar || a.showLabel != b.showLabel || a.legacyLabelPlacement != b.legacyLabelPlacement
        }
        if timer != nil && animated && sameTarget && sameSupply && !reduceMotion &&
           end.count==next.count && !zip(next,end).contains(where:{hasGeometryChange($0.0,$0.1)}) {
            end=next
            publishReflow(progress)
            return
        }
        let optionalMotion=optionalChange || (sameTarget && optionalReflow && sameConfirmedSupply)
        // Each moving frame recomposes the glass. Imperceptible shifts settle at once
        // and ordinary watt drift moves at 30 Hz; route changes keep the full rate.
        func shift(_ a:GlassItem,_ b:GlassItem)->CGFloat {
            [a.frame.minX-b.frame.minX,a.frame.minY-b.frame.minY,a.frame.maxX-b.frame.maxX,a.frame.maxY-b.frame.maxY,
             a.start.y-b.start.y,a.end.y-b.end.y,a.thickness-b.thickness].map(abs).max() ?? 0
        }
        let largestShift=visible.count==next.count ? zip(next,visible).map{shift($0.0,$0.1)}.max() ?? 0:.infinity
        let moving=visible.count != next.count || largestShift>0.4 ||
            zip(next,visible).contains{$0.0.id != $0.1.id || $0.0.showLabel != $0.1.showLabel}
        let frameInterval=optionalMotion || largestShift>12 ? 1.0/60:1.0/30
        if animated && !reduceMotion && ((topology && sameSupply) || optionalMotion) && moving && window?.isVisible == true {
            if timer != nil {retargets+=1}
            let previous=Dictionary(uniqueKeysWithValues:visible.map{($0.id,$0)})
            optionalReflow=optionalMotion
            waitingOutputs=optionalMotion ? Set(next.filter{previous[$0.id]==nil||previous[$0.id]?.formingOptional==true}.map(\.id)):[]
            start=next.map{item in
                if let old=previous[item.id]{return old}
                return waitingOutputs.contains(item.id) ? collapsedOptional(item,among:next,previous:previous) : item
            }
            oldLabelPoints=glass.labelPoints
            newLabelPoints=RibbonLabelPlacement.plan(next,height:bounds.height)
            end=next;began=CACurrentMediaTime();progress=0;transitions+=1
            // Keep current *on-screen* geometry when a new sample arrives mid-motion.
            // Start and end form one packet and every path/endpoint/box uses the same easing phase.
            publishReflow(0)
            if timer?.timeInterval != frameInterval {
                timer?.invalidate()
                let t=Timer(timeInterval:frameInterval,target:self,selector:#selector(tick(_:)),userInfo:nil,repeats:true)
                t.tolerance=0.003
                timer=t;RunLoop.main.add(t,forMode:.common)
            }
        } else {
            timer?.invalidate();timer=nil;start=next;end=next;progress=1;optionalReflow=false;waitingOutputs=[]
            oldLabelPoints=[:];newLabelPoints=RibbonLabelPlacement.plan(next,height:bounds.height)
            publish(next,positions:newLabelPoints)
        }
    }
    @objc public func animationProbe()->[String:Any]{
        let forks=RibbonFork.groups(glass.items)
        let rows:[String:[String:Any]]=Dictionary(uniqueKeysWithValues:glass.items.map {
            let at=glass.labelPoints[$0.id] ?? RibbonFork.legacyLabelPoint(for:$0,in:forks)
            var row:[String:Any]=["box":[$0.frame.minX,$0.frame.minY,$0.frame.width,$0.frame.height],
                     "start":[$0.start.x,$0.start.y],"end":[$0.end.x,$0.end.y],
                     "thickness":$0.thickness,"label":$0.label,"renderedLabelPoint":[at.x,at.y]]
            if $0.showLabel {
                row["labelVisible"]=true
                row["labelLegacy"]=$0.legacyLabelPlacement
                let p=RibbonLabelPlacement.textPosition(at,item:$0)
                row["labelTextBoxCenter"]=[p.x,p.y]
                if progress>=1 && !$0.legacyLabelPlacement {
                    let model=RibbonLabelPlacement.axis($0,forks:forks), target=model.center()
                    row["labelAxisCenter"]=[target.x,target.y]
                    row["labelTrueMidY"]=model.midpointY
                }
            }
            return ($0.id,row)
        })
        let balance=glass.items.first{$0.id==GlassItem.balanceID}
        return ["disclosing":disclosure != nil,"outputOpacity":glass.outputOpacity,"phase":progress,"items":rows,"transitions":transitions,"retargets":retargets,"reduceMotion":reduceMotion,
                "balanceReadout":["label":glass.balance.text,"replacementEpoch":glass.balance.epoch,"routeRevision":balanceRouteRevision],
                "balanceBandCenter":balance.map{[($0.start.x+$0.end.x)*0.5,$0.labelY]} ?? []]
    }
    @objc(cornersForProfile:width:height:band:)
    public static func cornersForProfile(_ profile:String,width:CGFloat,height:CGFloat,band:Bool)->[NSNumber] {
        let pair=Contour.radii(Contour.Profile(rawValue:profile) ?? .center,width:width,height:height,band:band)
        return [NSNumber(value:Double(pair.left)),NSNumber(value:Double(pair.right))]
    }
}
