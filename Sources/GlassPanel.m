#import "Localization.h"
#import "GlassPanel.h"
#include <math.h>
#import <CoreText/CoreText.h>

const CGFloat PFPanelWidth = 340;
const CGFloat PFPanelHeight = 276;
const CGFloat PFPanelCompactHeight = 218;
static const CGFloat ChartH = 168;
static const CGFloat ChartCompactH = 67;
static const CGFloat ContentInset = 9;
static const CGFloat ChartEdgeInset=1.2;
static const CGFloat GraphY = 47;

@interface PFPlane : NSView
@end
@implementation PFPlane
- (BOOL)isFlipped { return YES; }
@end

@interface PFPassThroughPlane : PFPlane
@end
@implementation PFPassThroughPlane
- (NSView *)hitTest:(NSPoint)p {
    NSView *child=[super hitTest:p];
    return child==self?nil:child;
}
@end

static NSTextField *field(NSView *p, NSRect r, CGFloat size, NSFontWeight weight, NSColor *c, NSTextAlignment align, BOOL digits) {
    NSTextField *label=[NSTextField labelWithString:@""];
    label.frame=r;
    label.alignment=align;
    label.font=digits ? [NSFont monospacedDigitSystemFontOfSize:size weight:weight] : [NSFont systemFontOfSize:size weight:weight];
    label.textColor=c;
    label.lineBreakMode=NSLineBreakByTruncatingTail;
    label.maximumNumberOfLines=1;
    [p addSubview:label];
    return label;
}
// These symbols decorate separately labelled real controls. Override both
// AppKit AX paths: NSImageView otherwise forwards an SF Symbol's generated
// accessibility name through its legacy cell even if the view was marked NO.
@interface PFDecorativeGlyph : NSImageView
@end
@implementation PFDecorativeGlyph
- (BOOL)isAccessibilityElement {return NO;}
- (BOOL)accessibilityIsIgnored {return YES;}
- (NSArray *)accessibilityChildren {return @[];}
@end

static NSImageView *sym(NSView *v, NSRect r, NSString *name, NSString *description, CGFloat size, NSColor *color) {
    NSImageView *iv=[[PFDecorativeGlyph alloc] initWithFrame:r];
    NSImage *image=[NSImage imageWithSystemSymbolName:name accessibilityDescription:description];
    iv.image=[image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium]];
    iv.contentTintColor=color;
    iv.imageScaling=NSImageScaleProportionallyDown;
    [v addSubview:iv];
    return iv;
}
static NSImage *verticalPlug(BOOL solid, CGFloat point) {
    NSImage *base=[[NSImage imageWithSystemSymbolName:solid?@"powerplug.fill":@"powerplug" accessibilityDescription:PFL(@"适配器")]
      imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:point weight:NSFontWeightMedium]];
    if(!base)return nil;
    NSSize sz=base.size;
    NSImage *out=[NSImage imageWithSize:NSMakeSize(sz.height,sz.width) flipped:NO drawingHandler:^BOOL(NSRect frame) {
        NSAffineTransform *t=[NSAffineTransform transform];
        [t translateXBy:frame.size.width*.5 yBy:frame.size.height*.5]; [t rotateByDegrees:90]; [t concat];
        [base drawInRect:NSMakeRect(-sz.width*.5,-sz.height*.5,sz.width,sz.height)];
        return YES;
    }];
    out.template=YES;
    return out;
}
static NSColor *rgb(CGFloat r,CGFloat g,CGFloat b) {
    return [NSColor colorWithSRGBRed:r/255 green:g/255 blue:b/255 alpha:1];
}
// Graph symbols are the stable foreground, not vibrant glass content. Draw
// a flat template tint once for each symbol/appearance; no sweep or node layer
// can change its color, and the glass behind it is never darkened to fake this.
@interface PFGraphGlyph : PFDecorativeGlyph
@end
@implementation PFGraphGlyph {
    NSImage *_ink,*_inkSource;
    NSAppearanceName _inkAppearance;
}
- (BOOL)allowsVibrancy {return NO;}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    _ink=nil;self.needsDisplay=YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSImage *source=self.image;
    if(!source||NSWidth(self.bounds)<=0||NSHeight(self.bounds)<=0)return;
    NSAppearanceName scheme=[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAccessibilityHighContrastDarkAqua,NSAppearanceNameDarkAqua,
        NSAppearanceNameAccessibilityHighContrastAqua,NSAppearanceNameAqua]];
    if(!_ink||_inkSource!=source||![_inkAppearance isEqual:scheme]){
        BOOL dark=[scheme isEqual:NSAppearanceNameDarkAqua]||[scheme isEqual:NSAppearanceNameAccessibilityHighContrastDarkAqua];
        BOOL high=[scheme isEqual:NSAppearanceNameAccessibilityHighContrastDarkAqua]||[scheme isEqual:NSAppearanceNameAccessibilityHighContrastAqua];
        NSColor *solid=high?(dark?NSColor.whiteColor:NSColor.blackColor):(dark?rgb(230,229,228):rgb(61,62,65));
        NSImage *asset=[source copy];asset.template=NO;
        _ink=[NSImage imageWithSize:source.size flipped:NO drawingHandler:^BOOL(NSRect r){
            [asset drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
            [solid setFill];NSRectFillUsingOperation(r,NSCompositingOperationSourceAtop);
            return YES;
        }];
        _ink.template=NO;
        _inkSource=source;_inkAppearance=scheme;
    }
    NSSize native=_ink.size;
    if(native.width<=0||native.height<=0)return;
    CGFloat k=MIN(1,MIN(NSWidth(self.bounds)/native.width,NSHeight(self.bounds)/native.height));
    NSRect frame=NSMakeRect(NSMidX(self.bounds)-native.width*k*.5,NSMidY(self.bounds)-native.height*k*.5,native.width*k,native.height*k);
    [_ink drawInRect:frame fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}
@end

// Header controls, the specifications card, and the footer each have one
// symmetric system glass outline. Diagram contours live only in LiquidBands.
static const CGFloat PFSpecRadius=17;
static NSColor *railColor(PFRail rail) {
    switch(rail) {
        case PFRailBattery:return NSColor.systemMintColor;
        case PFRailAdapter:return NSColor.systemBlueColor;
        case PFRailMac:return NSColor.controlAccentColor;
        case PFRailChip:return NSColor.systemPurpleColor;
        case PFRailDisplay:return NSColor.systemOrangeColor;
        case PFRailOther:return NSColor.systemGrayColor;
        case PFRailCharge:return NSColor.systemGreenColor;
        case PFRailUSB:return NSColor.systemIndigoColor;
        case PFRailWiFi:return NSColor.systemTealColor;
    }
    return NSColor.controlAccentColor;
}
static NSString *railName(PFRail rail, BOOL portable) {
    switch(rail) {
        case PFRailBattery:return @"电池";
        case PFRailAdapter:return portable?@"适配器":@"交流电源";
        case PFRailMac:return @"Mac";
        case PFRailChip:return @"芯片";
        case PFRailDisplay:return @"内屏";
        case PFRailOther:return @"剩余未计量";
        case PFRailCharge:return @"充电";
        case PFRailUSB:return @"USB 外供";
        case PFRailWiFi:return @"Wi-Fi";
    }
    return @"—";
}
// Independent of both display text and a port's externally reported name.
static NSString *pulseNodeID(PFRail rail) {
    if(rail==PFRailAdapter)return @"adapter";
    if(rail==PFRailBattery)return @"battery";
    return nil;
}
// Rail keys are historical graph/diagnostic identifiers, not display copy.
static NSString *railTitle(PFRail rail,BOOL portable) {return PFL(railName(rail,portable));}
static NSString *slotText(NSDictionary *row) {return PFDecimal([row[@"slot"] doubleValue],0);}
static NSString *portTitle(NSDictionary *row) {
    NSString *label=row[@"name"];
    NSString *synthetic=[NSString stringWithFormat:@"外接电源 %lu",(unsigned long)[row[@"slot"] unsignedIntegerValue]];
    return !label.length||[label isEqual:synthetic]?PFLFormat(@"外接电源 %@",slotText(row)):label;
}
static NSString *capacityText(NSDictionary *d) {
    double cap=PFValue(d,@"cap"); return isfinite(cap)?[PFDecimal(cap,0) stringByAppendingString:@" W"]:@"—";
}
static NSString *adapterState(NSDictionary *d,double watts) {
    if([d[@"state"] isEqual:@"standby"]) return PFL(@"已接入，未供电");
    if(![d[@"state"] isEqual:@"active"]) return PFL(@"已接入，未确认是否选用");
    if(!isfinite(watts)) return PFL(@"系统选用 · 功率未读取");
    return watts>.009?PFLFormat(@"当前供电 %@",PFWatts(watts)):PFLFormat(@"系统选用 · %@（无可见功率）",PFCenterWatts(0));
}
// A physically connected source independently reporting zero does not share
// the active battery's watt budget. Keep an elected/unnamed port accessible
// in its own non-supplying row; a multi-port unresolved list already has rows.
static BOOL PFZeroAdapterOnBattery(PFFlow f){
    return !f.screenshotReplay&&f.showsAdapter&&f.showsBattery&&f.discharge>.009
        &&isfinite(f.adapter)&&f.adapter==0&&!f.sourceTransition;
}
static BOOL PFDedicatedZeroPort(PFFlow f,NSArray<NSDictionary *> *ports){
    if(!PFZeroAdapterOnBattery(f))return NO;
    if(ports.count==0)return YES;
    for(NSDictionary *p in ports)if([p[@"state"] isEqual:@"active"])return YES;
    return NO;
}
static NSString *railIcon(PFRail rail) {
    switch(rail) {
        case PFRailBattery:return @"battery.75"; // pre-macOS 14 name; newer systems alias it
        case PFRailAdapter:return @"powerplug.fill";
        case PFRailMac:return @"laptopcomputer";
        case PFRailChip:return @"cpu";
        case PFRailDisplay:return @"display";
        case PFRailOther:return @"ellipsis";
        case PFRailCharge:return @"battery.100.bolt";
        case PFRailUSB:return @"cable.connector";
        case PFRailWiFi:return @"wifi";
    }
    return @"bolt";
}
static NSView *glass(NSRect r, NSView *content, CGFloat radius, NSColor *color, BOOL interact, BOOL clear) {
    if (@available(macOS 26.0,*)) {
        NSGlassEffectView *g=[[NSGlassEffectView alloc] initWithFrame:r];
        g.cornerRadius=radius;
        g.style=clear?NSGlassEffectViewStyleClear:NSGlassEffectViewStyleRegular;
        if(color) g.tintColor=[color colorWithAlphaComponent:.26];
        if (@available(macOS 27.0,*)) g.effectIsInteractive=interact;
        content.translatesAutoresizingMaskIntoConstraints=YES;
        content.frame=g.bounds;
        content.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        g.contentView=content;
        return g;
    }
    NSVisualEffectView *fallback=[[NSVisualEffectView alloc] initWithFrame:r];
    fallback.material=NSVisualEffectMaterialPopover;
    fallback.state=NSVisualEffectStateActive;
    fallback.blendingMode=NSVisualEffectBlendingModeWithinWindow;
    fallback.wantsLayer=YES;
    fallback.layer.cornerRadius=radius;
    fallback.layer.masksToBounds=YES;
    content.frame=fallback.bounds;
    content.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [fallback addSubview:content];
    return fallback;
}

// Draw from the actual glyph bounds and a shared text baseline, not a control frame.
static CGRect PFInk(CTLineRef line, CGFloat x, CGFloat baseline, CGContextRef ctx) {
    CGRect ink=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds);
    if(ctx){
        CGContextSaveGState(ctx);CGContextSetTextMatrix(ctx,CGAffineTransformMakeScale(1,-1));
        CGContextSetTextPosition(ctx,x,baseline);CTLineDraw(line,ctx);CGContextRestoreGState(ctx);
    }
    return CGRectMake(x+CGRectGetMinX(ink),baseline-CGRectGetMaxY(ink),CGRectGetWidth(ink),CGRectGetHeight(ink));
}
static NSArray *PFTextLines(NSString *text,NSFont *font,NSColor *color,CGFloat width) {
    if(!text.length)return @[];
    for(NSArray *pair in @[@[@" W",@" W"],@[@" °C",@" °C"],@[@"≥ ",@"≥ "],@[@"≈ ",@"≈ "]])
        text=[text stringByReplacingOccurrencesOfString:pair[0] withString:pair[1]];
    NSAttributedString *a=[[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color}];
    CTTypesetterRef types=CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)a);
    NSMutableArray *lines=[NSMutableArray new];
    for(CFIndex pos=0,n=text.length;pos<n;){
        CFIndex len=CTTypesetterSuggestLineBreak(types,pos,MAX(2,width-1));
        if(len<=0)len=(CFIndex)[text rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)pos].length;
        [lines addObject:CFBridgingRelease(CTTypesetterCreateLine(types,CFRangeMake(pos,len)))];
        pos+=len;
    }
    CFRelease(types);return lines;
}
static NSArray *PFBox(NSRect f){return @[@(NSMinX(f)),@(NSMinY(f)),@(NSWidth(f)),@(NSHeight(f))];}
static const CGFloat PFDetailLeading=16, PFDetailBaseline=12, PFDetailPad=13, PFDetailGap=10;
static const CGFloat PFDetailHeader=32, PFDetailTail=11, PFDetailMinViewport=36;

@interface PFNumberView : NSView
- (void)setWatts:(NSString *)text size:(CGFloat)size dim:(BOOL)dim trailing:(BOOL)trailing;
- (void)setDecimalSeparator:(NSString *)decimal presentationRevision:(NSInteger)revision;
- (void)setBalanceWatts:(NSString *)text routeRevision:(NSInteger)routeRevision animated:(BOOL)animated;
- (void)setRollingAllowed:(BOOL)allowed;
- (void)setNumberContextRevision:(NSInteger)revision;
- (NSDictionary *)balanceProbe;
- (void)setNumberText:(NSString *)value size:(CGFloat)size alignment:(NSInteger)alignment detailFont:(BOOL)detailFont;
+ (BOOL)canDisplayNumber:(NSString *)value decimalSeparator:(NSString *)separator;
@end

@interface PFDetailDocument : PFPlane
@property (copy) NSArray<NSNumber *> *dividers;
@property CGFloat trailingInset;
@end
@implementation PFDetailDocument
- (void)drawRect:(NSRect)dirty {
    CGFloat w=NSWidth(self.bounds),pad=PFDetailPad;
    if(w<=pad+self.trailingInset)return;
    [NSColor.separatorColor setFill];
    for(NSNumber *n in self.dividers){
        CGFloat y=n.doubleValue;
        if(y>=NSMinY(dirty)&&y<NSMaxY(dirty))NSRectFill(NSMakeRect(pad,y,w-pad-self.trailingInset,.5));
    }
}
@end

@interface PFDetailCell : PFPlane
@property (copy) NSString *text;
@property NSFont *font;
@property NSColor *color;
@property NSTextAlignment alignment;
@property NSArray *lines;
@property CGFloat lineWidth;
@property BOOL semanticHeading, decorative;
- (CGFloat)prepare:(NSString *)text font:(NSFont *)font color:(NSColor *)color width:(CGFloat)width align:(NSTextAlignment)align;
- (NSDictionary *)inkStats;
- (void)showNumber:(NSString *)value separator:(NSString *)separator presentation:(NSInteger)presentation
          identity:(NSString *)identity rolling:(BOOL)rolling;
@end
@implementation PFDetailCell {
    PFNumberView *_numeric;
    NSString *_numericIdentity;
    NSInteger _numericEpoch;
}
- (void)showNumber:(NSString *)value separator:(NSString *)separator presentation:(NSInteger)presentation
          identity:(NSString *)identity rolling:(BOOL)rolling {
    BOOL use=value.length&&_lines.count==1&&[PFNumberView canDisplayNumber:value decimalSeparator:separator];
    if(!use){
        if(_numeric&&!_numeric.hidden){
            _numeric.hidden=YES;[_numeric setRollingAllowed:NO];self.needsDisplay=YES;
        }
        _numericIdentity=nil;return;
    }
    if(!_numeric){_numeric=[PFNumberView new];_numeric.hidden=YES;[self addSubview:_numeric];}
    if(![_numericIdentity isEqual:identity]){
        _numericIdentity=[identity copy];_numericEpoch++;
        [_numeric setNumberContextRevision:_numericEpoch];
    }
    _numeric.frame=NSMakeRect(0,0,NSWidth(self.bounds),MIN(PFDetailLeading,NSHeight(self.bounds)));
    [_numeric setDecimalSeparator:separator presentationRevision:presentation];
    [_numeric setRollingAllowed:rolling];
    [_numeric setNumberText:value size:11 alignment:1 detailFont:YES];
    if(_numeric.hidden){_numeric.hidden=NO;self.needsDisplay=YES;}
}
- (CGFloat)prepare:(NSString *)text font:(NSFont *)font color:(NSColor *)color width:(CGFloat)width align:(NSTextAlignment)align {
    if(![_text isEqual:text]||![_font isEqual:font]||![_color isEqual:color]||fabs(_lineWidth-width)>.01||_alignment!=align){
        _text=[text copy];_font=font;_color=color;_alignment=align;_lineWidth=width;
        _lines=PFTextLines(text,font,color,width);self.needsDisplay=YES;
    }
    return _lines.count*PFDetailLeading;
}
- (NSDictionary *)paint:(CGContextRef)ctx {
    NSRect ink=NSZeroRect;CGFloat baseline=PFDetailBaseline,available=NSWidth(self.bounds);
    for(id item in _lines){
        CTLineRef line=(__bridge CTLineRef)item;CGFloat w=CTLineGetTypographicBounds(line,NULL,NULL,NULL);
        CGFloat x=_alignment==NSTextAlignmentRight?available-w:_alignment==NSTextAlignmentCenter?(available-w)*.5:0;
        NSRect r=PFInk(line,MAX(0,x),baseline,_numeric&&!_numeric.hidden?NULL:ctx);
        if(!NSIsEmptyRect(r))ink=NSIsEmptyRect(ink)?r:NSUnionRect(ink,r);
        baseline+=PFDetailLeading;
    }
    NSRect b=self.frame;ink=NSOffsetRect(ink,NSMinX(b),NSMinY(b));
    return @{@"frame":PFBox(b),@"ink":PFBox(ink),@"baseline":@(NSMinY(b)+PFDetailBaseline),@"lines":@(_lines.count),@"text":_text?:@""};
}
- (void)drawRect:(NSRect)dirty {(void)dirty;[self paint:NSGraphicsContext.currentContext.CGContext];}
- (NSDictionary *)inkStats {return [self paint:NULL];}
- (BOOL)isAccessibilityElement {return !self.decorative && !self.hidden && self.text.length>0;}
- (NSString *)accessibilityRole {
    if(@available(macOS 26.0,*))if(self.semanticHeading)return NSAccessibilityHeadingRole;
    return NSAccessibilityStaticTextRole;
}
- (id)accessibilityValue {return self.text;}
@end

@interface PFMeter : PFPlane
@property double percent;
@property NSColor *color;
@property double limit;
@property BOOL marker;
@property (copy) NSString *readout;
@property (copy) NSString *iconState;
@property NSImage *statusImage;
- (NSDictionary *)alignmentMetrics;
- (void)applyNumberFormat:(NSString *)decimal presentation:(NSInteger)presentation context:(NSInteger)context rolling:(BOOL)rolling;
@end
@implementation PFMeter {
    PFNumberView *_number;
}
- (void)applyNumberFormat:(NSString *)decimal presentation:(NSInteger)presentation context:(NSInteger)context rolling:(BOOL)rolling {
    BOOL use=[PFNumberView canDisplayNumber:_readout decimalSeparator:decimal];
    if(!use){_number.hidden=YES;[_number setRollingAllowed:NO];self.needsDisplay=YES;return;}
    if(!_number){_number=[PFNumberView new];[self addSubview:_number];}
    _number.frame=NSMakeRect(9,NSMidY(self.bounds)-8,44,16);
    [_number setDecimalSeparator:decimal presentationRevision:presentation];
    [_number setNumberContextRevision:context];
    [_number setRollingAllowed:rolling];
    [_number setNumberText:_readout size:11.1 alignment:2 detailFont:YES];
    _number.hidden=NO;self.needsDisplay=YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    NSRect r=self.bounds;
    NSRect border=NSInsetRect(r,.5,.5);
    CGFloat radius=NSHeight(border)*.5;
    NSBezierPath *track=[NSBezierPath bezierPathWithRoundedRect:border xRadius:radius yRadius:radius];
    [[NSColor.labelColor colorWithAlphaComponent:.105] setFill]; [track fill];
    if(isfinite(_percent)&&_percent>0) {
        NSRect fill=border;
        fill.size.width=MIN(NSWidth(fill),MAX(8,MIN(100,_percent)*NSWidth(fill)/100));
        CGFloat inset=MIN(NSWidth(fill)*.5,radius);
        [NSGraphicsContext saveGraphicsState];[track addClip];
        [[(_color?:NSColor.systemGreenColor) colorWithAlphaComponent:.52] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:fill xRadius:inset yRadius:inset] fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    [[NSColor.labelColor colorWithAlphaComponent:.20] setStroke]; track.lineWidth=.65; [track stroke];
    if(_marker&&isfinite(_limit)&&_limit>0&&_limit<100) {
        CGFloat x=r.size.width*_limit/100; CGFloat dotted=x-r.size.width*.05;
        NSBezierPath *dash=[NSBezierPath bezierPath];
        CGFloat d[]={1,5}; [dash setLineDash:d count:2 phase:0]; dash.lineCapStyle=NSLineCapStyleRound; dash.lineWidth=1.3;
        [dash moveToPoint:NSMakePoint(dotted,1)]; [dash lineToPoint:NSMakePoint(dotted,r.size.height-1)];
        [[NSColor.labelColor colorWithAlphaComponent:.55] setStroke]; [dash stroke];
    
    }
    [self traceReadout:NSGraphicsContext.currentContext.CGContext];
}
- (NSDictionary *)traceReadout:(CGContextRef)ctx {
    NSRect b=self.bounds;
    NSFont *font=[NSFont monospacedDigitSystemFontOfSize:11.1 weight:NSFontWeightSemibold];
    NSAttributedString *a=[[NSAttributedString alloc] initWithString:_readout?:@"—" attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:NSColor.labelColor}];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)a);
    CGRect raw=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds);
    CGFloat center=NSMidY(b), baseline=center+CGRectGetMidY(raw);
    NSRect glyph=PFInk(line,9-NSMinX(raw),baseline,_number&&!_number.hidden?NULL:ctx);CFRelease(line);
    CGFloat cx=MIN(NSMaxX(b)-13,MAX(MAX(54,NSMaxX(glyph)+16),isfinite(_percent)?NSWidth(b)*_percent/200:54));
    NSRect icon=NSMakeRect(cx-7.5,center-7.5,15,15);
    if(ctx&&_statusImage){
        NSSize n=_statusImage.size;
        CGFloat k=15/MAX(1,MAX(n.width,n.height));
        NSRect draw=NSMakeRect(cx-n.width*k*.5,center-n.height*k*.5,n.width*k,n.height*k);
        [_statusImage drawInRect:draw fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    }
    return @{@"track":PFBox(self.frame),@"ink":PFBox(NSOffsetRect(glyph,NSMinX(self.frame),NSMinY(self.frame))),
       @"icon":PFBox(NSOffsetRect(icon,NSMinX(self.frame),NSMinY(self.frame))),@"inkDy":@(NSMidY(glyph)-center),
       @"symbolDy":@(NSMidY(icon)-center),@"baseline":@(NSMinY(self.frame)+baseline),@"text":_readout?:@"—",@"symbol":_iconState?:@""};
}
- (NSDictionary *)alignmentMetrics{return [self traceReadout:NULL];}
- (BOOL)isAccessibilityElement {return YES;}
- (NSString *)accessibilityRole {return NSAccessibilityProgressIndicatorRole;}
- (id)accessibilityValue {
    return [_readout isEqualToString:@"—"]?PFL(@"电量未读取"):_readout?:PFL(@"电量未读取");
}
@end

// Implemented in our SwiftUI module. Each path itself is the glass shape.
@interface PFLiquidBandView : NSView
- (void)setStreams:(NSArray<NSDictionary *> *)payload nodes:(NSArray<NSDictionary *> *)nodes animated:(BOOL)animated;
- (void)setDecimalSeparator:(NSString *)decimal presentationRevision:(NSInteger)revision;
@property (copy) void (^didMoveNodes)(NSDictionary<NSString *,NSArray<NSNumber *> *> *);
- (NSDictionary *)animationProbe;
+ (NSArray<NSNumber *> *)cornersForProfile:(NSString *)profile width:(CGFloat)width height:(CGFloat)height band:(BOOL)band;
- (void)setPulseEnabled:(BOOL)enabled;
- (void)setNumericRollingAllowed:(BOOL)enabled;
- (NSInteger)balanceRouteRevision;
- (void)setNumberContextRevision:(NSInteger)revision;
- (NSDictionary *)pulseProbe;
@end



// An AppKit text field would ellipsize if the field is shorter than its
// native cell padding. Here the only values are a short zero and an em dash;
// draw measured ink centered in the small glass slot without cell padding.
@interface PFStatusReadout : PFPlane
@property (nonatomic,copy) NSString *text;
@end
@implementation PFStatusReadout
- (void)setText:(NSString *)text {
    if(![_text isEqual:text]){_text=[text copy];self.needsDisplay=YES;}
}
- (void)setFrameSize:(NSSize)size { [super setFrameSize:size];self.needsDisplay=YES; }
- (BOOL)isAccessibilityElement {return NO;}
- (BOOL)accessibilityIsIgnored {return YES;}
- (NSArray *)accessibilityChildren {return @[];}
- (void)viewDidChangeEffectiveAppearance {[super viewDidChangeEffectiveAppearance];self.needsDisplay=YES;}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    if(!_text.length)return;
    CGFloat w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    CGFloat point=fmin(8.6,h*.78);
    NSDictionary *attr;
    NSSize ink;
    do{
        attr=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:point weight:NSFontWeightSemibold],
               NSForegroundColorAttributeName:NSColor.labelColor};
        ink=[_text sizeWithAttributes:attr];
        if(ink.width<=w-2&&ink.height<=h+.25)break;
        point-=.35;
    }while(point>=4);
    [_text drawAtPoint:NSMakePoint(fmax(0,(w-ink.width)*.5),fmax(0,(h-ink.height)*.5)) withAttributes:attr];
}
@end

@interface PFPort : NSObject
@property NSView *wrapper;
@property PFPlane *body;
@property NSTextField *name;
@property NSTextField *watts;
@property NSImageView *icon;
@property NSButton *button;
@property NSTextField *tag;
@property (weak) NSView *parent;
@property (copy) NSString *profile;
@property PFRail rail;
@property NSRect layoutFrame;
@property NSRect onScreenContour;
@property PFNumberView *ticker;
@property BOOL readoutVisible;
@property BOOL proportional;
@property BOOL compactProportional;
@property (copy,nullable) NSString *staticStatus;
@property PFStatusReadout *statusReadout;
- (void)applyFrame:(NSRect)frame;
- (NSDictionary *)glassDescriptor:(NSString *)key;
- (NSDictionary *)visibleParts;
- (void)hide;
- (instancetype)initWithRail:(PFRail)rail parent:(NSView *)parent target:(nullable id)target action:(nullable SEL)action;
- (void)frame:(NSRect)frame name:(NSString *)name watts:(NSString *)watts tooltip:(NSString *)hint central:(BOOL)central iconOnly:(BOOL)ic badge:(NSString *)badge;
@end

@implementation PFPort
- (instancetype)initWithRail:(PFRail)rail parent:(NSView *)parent target:(id)target action:(SEL)action {
    if (!(self=[super init])) return nil;
    _body=[[PFPlane alloc] initWithFrame:NSMakeRect(0,0,64,44)];
    _wrapper=_body;
    _rail=rail;
    _profile=rail==PFRailMac?@"center":
        (rail==PFRailBattery||rail==PFRailAdapter?@"input":@"output");
    _parent=parent;
    _icon=[[PFGraphGlyph alloc] initWithFrame:NSZeroRect];
    _icon.image=[[NSImage imageWithSystemSymbolName:railIcon(rail) accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:rail==PFRailMac?19:14 weight:NSFontWeightMedium]];
    [_body addSubview:_icon];
    if(rail==PFRailAdapter)_icon.image=verticalPlug(YES,15);
    _name=field(_body,NSZeroRect,rail==PFRailMac?12:10,NSFontWeightMedium,NSColor.secondaryLabelColor,rail==PFRailMac?NSTextAlignmentCenter:NSTextAlignmentLeft,NO);
    _watts=field(_body,NSZeroRect,rail==PFRailMac?12.8:10.2,NSFontWeightSemibold,NSColor.labelColor,NSTextAlignmentCenter,YES);
    if(rail==PFRailDisplay){
        _statusReadout=[PFStatusReadout new];_statusReadout.hidden=YES;[_body addSubview:_statusReadout];
    }
    if(rail==PFRailMac) { _ticker=[PFNumberView new];[_body addSubview:_ticker]; }
    if(rail==PFRailMac) _tag=field(_body,NSZeroRect,10,NSFontWeightSemibold,NSColor.controlAccentColor,NSTextAlignmentCenter,NO);
    if(target) {
        _button=[NSButton buttonWithTitle:@"" target:target action:action];
        _button.bordered=NO; _button.tag=rail;

    }
    return self;
}
- (void)hide {
    [_wrapper removeFromSuperview];
    [_button removeFromSuperview];
    _wrapper.hidden=YES;
    _body.hidden=YES;
    _button.hidden=YES;
}
- (void)frame:(NSRect)frame name:(NSString *)name watts:(NSString *)watts tooltip:(NSString *)hint central:(BOOL)central iconOnly:(BOOL)ic badge:(NSString *)badge {
    BOOL holdingPresentation=_proportional&&_wrapper.superview&&NSHeight(_onScreenContour)>0;
    if (!_wrapper.superview) [_parent addSubview:_wrapper];
    if (_button && !_button.superview) [_parent addSubview:_button];
    _wrapper.hidden=NO;
    _body.hidden=NO;
    _layoutFrame=frame;
    _name.hidden=YES;
    _readoutVisible=!ic;
    _watts.hidden=YES;
    _watts.stringValue=watts;
    _statusReadout.text=_staticStatus;
    _statusReadout.hidden=!_staticStatus;
    CGFloat w=frame.size.width;
    CGFloat sizeForText=central?10.1:9;
    NSFont *readout=[NSFont systemFontOfSize:sizeForText weight:NSFontWeightMedium];
    CGFloat measured=[watts sizeWithAttributes:@{NSFontAttributeName:readout}].width;
    if(measured>w-4&&measured>0)sizeForText=MAX(7.5,sizeForText*(w-4)/measured);
    [_ticker setWatts:watts size:sizeForText dim:YES trailing:NO];
    _ticker.hidden=ic;
    _tag.hidden=badge.length==0;
    // The Swift renderer publishes the visible frame at the same geometry
    // phase as the glass. Avoid even a transient jump to the target position.
    [self applyFrame:holdingPresentation?_onScreenContour:frame];
    _tag.stringValue=badge;
    _wrapper.toolTip=hint; _button.toolTip=hint;
    _button.hidden=NO;
    [_button setAccessibilityLabel:hint];
}
- (void)applyFrame:(NSRect)frame {
    _onScreenContour=frame;
    CGFloat w=frame.size.width,h=frame.size.height;
    if(_staticStatus){
        // The two short statuses are shown *in the card*; no path, fake
        // fractional width or animated output node is needed to display them.
        CGFloat glyph=fmax(1,fmin(9,h-2));
        _wrapper.frame=frame;
        _icon.frame=NSMakeRect(4,(h-glyph)*.5,glyph,glyph);
        _statusReadout.frame=NSMakeRect(14,0,w-16,h);
        _tag.frame=NSZeroRect;
        _button.frame=frame;
        return;
    }
    if(_proportional){
        // The decorative minimum lives in the card, not in the watt-width.
        // All glyphs and the Mac readout remain in the exact clipped bounds.
        _wrapper.frame=frame;
        if(_rail==PFRailMac){
            const CGFloat textH=15,space=1;
            CGFloat size=MIN(_compactProportional?17:19,h-textH-space-2);
            CGFloat y=(h-size-textH-space)*.5;
            _icon.frame=NSMakeRect((w-size)*.5,y,size,size);
            _watts.frame=NSMakeRect(2,y+size+space,w-4,textH);
            _ticker.frame=_watts.frame;
        }else{
            CGFloat size=fmin(fmax(1,h-2),_compactProportional?17:21);
            _icon.frame=NSMakeRect((w-size)*.5,(h-size)*.5,size,size);
            _watts.frame=NSZeroRect;
        }
        _tag.frame=NSMakeRect(w-15,1,14,13);
        _button.frame=frame;
        return;
    }
    _wrapper.frame=frame;
    CGFloat size=_rail==PFRailMac?24:MAX(16,MIN(23,h));
    _icon.frame=NSMakeRect((w-size)*.5,(h-size)*.5-(_readoutVisible?7:0),size,size);
    _watts.frame=NSMakeRect(-2,h*.5+1,w+4,17);
    _ticker.frame=_watts.frame;
    _tag.frame=NSMakeRect(w-15,1,14,13);
    _button.frame=frame;
}
- (NSDictionary *)visibleParts {
    NSRect icon=[_parent convertRect:_icon.bounds fromView:_icon];
    NSRect label=_ticker&&!_ticker.hidden?[_parent convertRect:_ticker.bounds fromView:_ticker]:
        _staticStatus?[_parent convertRect:_statusReadout.bounds fromView:_statusReadout]:NSZeroRect;
    return @{@"body":PFBox(_onScreenContour),@"icon":PFBox(icon),@"readout":PFBox(label)};
}
- (NSDictionary *)glassDescriptor:(NSString *)key {
    NSRect box=_layoutFrame;
    return @{@"key":key,@"box":@[@(NSMinX(box)),@(NSMinY(box)),@(NSWidth(box)),@(NSHeight(box))],
        @"profile":_profile,@"interactive":@(_button!=nil),
        @"corners":[PFLiquidBandView cornersForProfile:_profile width:NSWidth(box) height:NSHeight(box) band:NO]};
}
@end

@interface PFChart : PFPlane
@property (nullable,copy) void (^selectedRail)(PFRail rail);
@property (copy) NSArray<NSDictionary *> *sourceAdapters;
- (void)updateOptionalRails:(NSDictionary *)reading flow:(PFFlow)f demo:(nullable NSString *)key fresh:(BOOL)fresh;
- (void)update:(PFFlow)f expanded:(BOOL)expanded liveGeometry:(BOOL)liveGeometry fresh:(BOOL)fresh pulse:(BOOL)pulse;
- (void)setDecimalSeparator:(NSString *)decimal presentationRevision:(NSInteger)revision;
- (NSInteger)balanceRouteRevision;
- (void)setNumberContextRevision:(NSInteger)revision;
- (void)setNumericRollingAllowed:(BOOL)enabled;
- (NSDictionary *)animationProbe;
- (NSArray<NSString *> *)routes;
- (NSArray<NSNumber *> *)bandWidths;
- (NSUInteger)nativeGlassCount;
- (NSUInteger)interactiveGlassCount;
- (NSUInteger)glassBandCount;
- (NSDictionary *)geometry;
- (void)performRailPress:(PFRail)rail;
- (void)setPulseDisplayed:(BOOL)displayed;
- (NSDictionary *)pulseProbe;
@end
@implementation PFChart {
    PFLiquidBandView *_ribbons;
    PFPlane *_ports;
    NSMutableDictionary<NSNumber *,PFPort *> *_facets;
    PFPlane *_standby;
    NSMutableArray<PFPort *> *_standbyPorts;
    NSMutableArray<NSTextField *> *_standbyLabels;
    NSArray<NSDictionary *> *_bands,*_glassNodes;
    NSDictionary<NSString *,PFPort *> *_livePorts;
    NSImage *_adapterPlug,*_adapterSummary;
    NSUInteger _adapterGlyphChanges;
    NSSize _lastChartSize;
    double _tierBelowSince;
    double _liveReference;
    PFFlow _lastFlow;
    BOOL _usbShown,_wifiShown,_settledOptionalSource;
    NSArray *_optionalSource;
    NSString *_optionalDemo;
    NSDictionary *_optionalLastReading;
}
- (instancetype)initWithFrame:(NSRect)r {
    if (!(self=[super initWithFrame:r])) return nil;
    _ribbons=[[PFLiquidBandView alloc] initWithFrame:self.bounds];
    _ribbons.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [self addSubview:_ribbons];
    _ports=[[PFPlane alloc] initWithFrame:self.bounds];
    _ports.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [self addSubview:_ports];
    _facets=[NSMutableDictionary new];
    _adapterPlug=verticalPlug(YES,18);
    _adapterSummary=[NSImage imageWithSystemSymbolName:@"sum" accessibilityDescription:PFL(@"总输入（端口未确认）")];
    _standby=[[PFPassThroughPlane alloc] initWithFrame:self.bounds];
    _standby.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [self addSubview:_standby];
    _standbyPorts=[NSMutableArray new]; _standbyLabels=[NSMutableArray new];
    for(NSUInteger i=0;i<8;i++) {
        PFPort *node=[[PFPort alloc] initWithRail:PFRailAdapter parent:_standby target:self action:@selector(pickRail:)];
        [_standbyPorts addObject:node];
        NSTextField *label=field(_standby,NSZeroRect,10,NSFontWeightMedium,NSColor.labelColor,NSTextAlignmentLeft,NO);
        [_standbyLabels addObject:label];
    }
    for(NSUInteger i=PFRailBattery;i<=PFRailWiFi;i++) {
        id target=(i==PFRailMac||i==PFRailOther||i==PFRailChip||i==PFRailAdapter||i==PFRailBattery||i==PFRailCharge||i==PFRailDisplay||i==PFRailUSB||i==PFRailWiFi)?self:nil;
        _facets[@(i)]=[[PFPort alloc] initWithRail:i parent:_ports target:target action:(target?@selector(pickRail:):NULL)];
    }
    __weak typeof(self) weakSelf=self;
    _ribbons.didMoveNodes=^(NSDictionary<NSString *,NSArray<NSNumber *> *> *boxes){
        PFChart *chart=weakSelf;if(!chart)return;
        for(NSString *key in chart->_livePorts){
            NSArray<NSNumber *> *b=boxes[key];
            PFPort *port=chart->_livePorts[key];
            // During a same-supply expansion, render/enable the optional
            // icon at the exact frame it joins the Swift glass and ribbon.
            BOOL shown=b.count==4;
            port.wrapper.hidden=!shown;port.button.hidden=!shown;
            if(shown)[port applyFrame:NSMakeRect(b[0].doubleValue,b[1].doubleValue,b[2].doubleValue,b[3].doubleValue)];
        }
    };
    return self;
}
- (void)performRailPress:(PFRail)rail { [_facets[@(rail)].button performClick:nil]; }
- (void)pickRail:(NSButton *)sender { if(_selectedRail) _selectedRail((PFRail)sender.tag); }
- (NSArray<NSString *> *)routes { return [_bands valueForKey:@"key"] ?: @[]; }
- (NSArray<NSNumber *> *)bandWidths { return [_bands valueForKey:@"width"] ?: @[]; }
- (NSUInteger)nativeGlassCount {
    if (@available(macOS 26.0,*)) return _glassNodes.count;
    return 0;
}
- (NSUInteger)interactiveGlassCount {
    if (@available(macOS 26.0,*)) {
        NSUInteger count=0;
        for(NSDictionary *node in _glassNodes) if([node[@"interactive"] boolValue])count++;
        return count;
    }
    return 0;
}
- (NSUInteger)glassBandCount {
    if (@available(macOS 26.0,*)) {
        return [_bands filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *b, NSDictionary *bindings) {
            (void)bindings; return ![b[@"dotted"] boolValue];
        }]].count;
    }
    return 0;
}
- (void)band:(NSMutableArray *)array key:(NSString *)key start:(CGPoint)a end:(CGPoint)b
        watts:(double)watts scale:(double)scale color:(NSColor *)color dotted:(BOOL)dotted stack:(CGFloat)stack {
    if (!isfinite(watts) && !dotted) return;
    NSColor *c=[color colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: NSColor.systemGrayColor;
    double r=c.redComponent,g=c.greenComponent,z=c.blueComponent;
    NSString *profile=[key hasPrefix:@"Mac→"]?@"output":@"input";
    double width=dotted?0:MAX(1,watts*scale);
    [array addObject:[@{
        @"profile":profile,@"corners":[PFLiquidBandView cornersForProfile:profile width:MAX(0,b.x-a.x) height:width band:YES],
        @"key":key, @"x1":@(a.x),@"y1":@(a.y),@"x2":@(b.x),@"y2":@(b.y),
        @"width":@(width),@"label":dotted?
          ([key isEqualToString:@"Mac→芯片"]?PFL(@"未读取"):([key isEqualToString:@"Mac→剩余未计量"]?@"—":@"")):PFRibbonWatts(watts),
        @"dotted":@(dotted),@"showLabel":@(!dotted||stack==1),@"labelY":@((a.y+b.y)*.5),@"stack":@(stack),
        @"color":@[@(r),@(g),@(z)]} mutableCopy]];
}
- (void)port:(PFRail)r frame:(NSRect)frame value:(double)value f:(PFFlow)f iconOnly:(BOOL)ic badge:(NSString *)badge expanded:(BOOL)expanded {
    NSString *name=railTitle(r,f.hasBattery), *w=r==PFRailMac?PFCenterWatts(value):PFWatts(value);
    if(r==PFRailChip) w=PFChipWatts(f);
    NSString *hint=PFLFormat(@"%@：%@",name,w);
    if(r==PFRailMac)hint=[hint stringByAppendingString:expanded?PFL(@"；点按收起功率去向"):PFL(@"；点按展开功率去向")];
    if(r==PFRailChip||r==PFRailOther||r==PFRailAdapter||r==PFRailBattery||r==PFRailCharge||r==PFRailDisplay||r==PFRailUSB||r==PFRailWiFi)hint=[hint stringByAppendingString:PFL(@"；点按在图下展开明细")];
    PFPort *card=_facets[@(r)];
    [card frame:frame name:name watts:w tooltip:hint central:r==PFRailMac iconOnly:ic badge:badge?:@"" ];


}
- (NSDictionary *)geometry {
    NSMutableDictionary *nodes=[NSMutableDictionary new];
    for(NSNumber *k in _facets) {
        PFPort *port=_facets[k];
        if(!port.wrapper.superview)continue;
        NSRect r=port.layoutFrame;
        nodes[railName(k.unsignedIntegerValue,_lastFlow.hasBattery)]=@{
          @"box":@[@(r.origin.x),@(r.origin.y),@(r.size.width),@(r.size.height)],
          @"readout":port.staticStatus?:(port.readoutVisible?port.watts.stringValue:@""),
          @"readoutBelowIcon":@(port.readoutVisible),@"badge":port.tag.hidden?@"":port.tag.stringValue?:@""};
    }
    return @{@"nodes":nodes,@"ribbons":_bands?:@[],@"glassNodes":_glassNodes?:@[]};
}
- (NSDictionary *)animationProbe {
    NSMutableDictionary *report=[[_ribbons animationProbe] mutableCopy];
    NSMutableDictionary *children=[NSMutableDictionary new];
    for(NSString *key in _livePorts)children[key]=[_livePorts[key] visibleParts];
    report[@"visibleParts"]=children;
    return report;
}
- (NSInteger)balanceRouteRevision {return _ribbons.balanceRouteRevision;}
- (void)setNumericRollingAllowed:(BOOL)enabled {
    [_ribbons setNumericRollingAllowed:enabled];
    [_facets[@(PFRailMac)].ticker setRollingAllowed:enabled];
}
- (void)setNumberContextRevision:(NSInteger)revision {
    [_ribbons setNumberContextRevision:revision];
    [_facets[@(PFRailMac)].ticker setNumberContextRevision:revision];
}

- (void)setDecimalSeparator:(NSString *)decimal presentationRevision:(NSInteger)revision {
    [_ribbons setDecimalSeparator:decimal presentationRevision:revision];
    [_facets[@(PFRailMac)].ticker setDecimalSeparator:decimal presentationRevision:revision];
}
- (void)setPulseDisplayed:(BOOL)displayed {[_ribbons setPulseEnabled:displayed];}
- (NSDictionary *)pulseProbe {
    NSMutableDictionary *state=[[_ribbons pulseProbe] mutableCopy];
    NSMutableArray *rails=[NSMutableArray new],*inputs=[NSMutableArray new],*loads=[NSMutableArray new],*charge=[NSMutableArray new];
    for(NSDictionary *b in _bands)if([b[@"pulseEligible"] boolValue]){
        NSString *route=b[@"pulseRoute"];
        [rails addObject:b[@"key"]];
        if([route isEqual:@"source"])[inputs addObject:b[@"key"]];
        if([route isEqual:@"load"]||[route isEqual:@"balance"])[loads addObject:b[@"key"]];
        if([route isEqual:@"charge"])[charge addObject:b[@"key"]];
    }
    state[@"eligibleRails"]=rails;state[@"eligibleInputs"]=inputs;
    state[@"eligibleOutputs"]=loads;state[@"eligibleCharge"]=charge;
    state[@"adapterGlyphChanges"]=@(_adapterGlyphChanges);return state;
}
static BOOL PFOptionalShare(BOOL wasVisible,double watts,double total){
    if(!isfinite(watts)||watts<=0)return NO;
    // Compare power without division; a scale-relative rounding allowance
    // makes a mathematically exact 3% boundary count as the hold zone.
    double boundary=total*(wasVisible?.03:.05);
    return watts+boundary*1e-12>=boundary;
}
- (void)updateOptionalRails:(NSDictionary *)reading flow:(PFFlow)f demo:(NSString *)key fresh:(BOOL)fresh {
    // Isolate distinct demos and the live stream. Entering/leaving a screenshot
    // must not seed or copy a latch into real measurements.
    NSString *context=f.screenshotReplay?(key?:[NSString stringWithFormat:@"reference%lu",(unsigned long)f.screenshot]):key;
    if(!(_optionalDemo==context||[_optionalDemo isEqual:context])){
        _optionalDemo=[context copy];_optionalSource=nil;_optionalLastReading=nil;
        _usbShown=_wifiShown=NO;_settledOptionalSource=NO;
    }
    if(f.screenshotReplay||!fresh||!reading.count)return;
    double stamp=PFValue(reading,@"stamp"),previous=PFValue(_optionalLastReading,@"stamp");
    BOOL duplicate=_optionalLastReading&&((isfinite(stamp)&&isfinite(previous))?
            stamp==previous:[_optionalLastReading isEqual:reading]);
    if(duplicate)return;
    _optionalLastReading=[reading copy];
    if(f.sourceTransition){
        // A transient is not allowed to seed the next settled supply.
        _usbShown=_wifiShown=NO;_optionalSource=nil;_settledOptionalSource=NO;
        return;
    }
    double directAC=PFValue(reading,@"plugged"),present=PFValue(reading,@"present");
    if(isfinite(directAC)||f.showsBattery||f.showsAdapter){
        NSMutableArray *active=[NSMutableArray new];
        for(NSDictionary *p in self.sourceAdapters)
            if([p[@"state"] isEqual:@"active"])[active addObject:@[p[@"slot"]?:NSNull.null,p[@"name"]?:@""]];
        // Standby connector edits and charging direction by themselves do not
        // change the source supplying the Mac.
        NSArray *context=@[@(f.showsAdapter),@(f.showsBattery),
            isfinite(present)?@(present):NSNull.null,active];
        if(!_settledOptionalSource||![_optionalSource isEqual:context]){
            _usbShown=_wifiShown=NO;_optionalSource=[context copy];_settledOptionalSource=YES;
        }
    }
    // No total is needed to tell that a route has no positive reading.
    // A later 2.5% reading must not revive a route that just disappeared.
    // The *other*, still independently positive route retains its latch.
    if(!isfinite(f.usb)||f.usb<=0)_usbShown=NO;
    if(!isfinite(f.wifi)||f.wifi<=0)_wifiShown=NO;
    if(!isfinite(f.system)||f.system<=0)return;
    _usbShown=PFOptionalShare(_usbShown,f.usb,f.system);
    _wifiShown=PFOptionalShare(_wifiShown,f.wifi,f.system);
}
- (void)update:(PFFlow)f expanded:(BOOL)expanded liveGeometry:(BOOL)liveGeometry fresh:(BOOL)fresh pulse:(BOOL)pulse {
    CGFloat height=NSHeight(self.bounds), width=NSWidth(self.bounds);
    if (height<1||width<220)return;
    _lastFlow=f;
    for(NSUInteger i=0;i<_standbyPorts.count;i++){[_standbyPorts[i] hide]; _standbyLabels[i].hidden=YES;}
    NSMutableArray *spares=[NSMutableArray new];
    NSDictionary *elected=nil;
    for(NSDictionary *d in self.sourceAdapters) {
        if([d[@"state"] isEqual:@"active"])elected=d;
        else [spares addObject:d];
    }
    NSUInteger spareCount=MIN(spares.count,_standbyPorts.count);
    BOOL zeroPort=PFDedicatedZeroPort(f,self.sourceAdapters);
    CGFloat leftReserve=(spareCount+(zeroPort?1:0))*20;
    for(NSUInteger i=0;i<spareCount;i++) {
        NSDictionary *row=spares[i];
        BOOL standby=[row[@"state"] isEqual:@"standby"];
        NSString *state=standby?PFL(@"未供电"):PFL(@"未确认");
        double cap=PFValue(row,@"cap");
        NSString *name=PFLFormat(@"电源 %@",slotText(row));
        NSString *title=[NSString stringWithFormat:@"%@ · %@ %@",name,isfinite(cap)?[PFDecimal(cap,0) stringByAppendingString:@" W"]:@"—",state];
        NSString *hint=[NSString stringWithFormat:PFL(@"%@：%@；%@；上限不是实际瓦数。"),name,portTitle(row),state];
        [_standbyPorts[i] frame:NSMakeRect(ChartEdgeInset,2+i*20,38,15) name:name watts:@"" tooltip:hint central:NO iconOnly:YES badge:@""];
        NSTextField *label=_standbyLabels[i];
        label.frame=NSMakeRect(43,2+i*20,MIN(181,width-46),15); label.hidden=NO; label.stringValue=title; label.toolTip=hint;
    }
    CGFloat leftW=38, centerW=38, rightW=38;
    CGFloat centerX=expanded ? (width-centerW)*.5 : width-centerW;
    CGFloat rightX=width-rightW-ChartEdgeInset, source=ChartEdgeInset+leftW+5, sink=centerX-5, macOut=centerX+centerW+5, destination=rightX-5;
    BOOL aggregate=self.sourceAdapters.count&&!elected;
    double draw=f.discharge,charge=f.charge;
    BOOL unreconciledInput=!f.screenshotReplay&&f.showsAdapter&&isfinite(f.inputDifference)&&!f.inputBalanced;
    // Measured charge is not sufficient evidence for an adapter→Mac
    // allocation. In particular, do not invent system watts by subtraction
    // if the independent system meter is absent. A measured 0 W is distinct.
    BOOL chargeOnly=f.showsCharge&&!f.screenshotReplay&&!f.sourceTransition&&f.inputBalanced
        &&isfinite(f.system)&&f.system==0&&charge>.009&&isfinite(f.adapter)&&f.adapter>=charge;
    BOOL unknownSplit=(f.showsCharge&&(charge==0||!isfinite(f.system)||(f.system<=.009&&!chargeOnly)))
        ||f.sourceTransition||unreconciledInput
        || (f.hasBattery&&!isfinite(f.battery)&&!f.showsCharge)
        || (f.battery>=.12&&charge==0);
    double adapterSystem=chargeOnly?0:(isfinite(f.adapter)&&!unknownSplit && f.adapter>=charge ? f.adapter-charge : NAN);
    double system=isfinite(f.system)?f.system:0;
    double sum=isfinite(adapterSystem)?adapterSystem+draw:draw;
    NSMutableArray<NSDictionary *> *outputs=[NSMutableArray new];
    // Missing total does not erase independent readings. Without a denominator,
    // those routes use dashed unscaled markers and keep the measured watt labels.
    [outputs addObject:@{@"rail":@(PFRailChip),@"key":@"Mac→芯片",@"watts":isfinite(f.chip)?@(f.chip):NSNull.null}];
    BOOL unknownTotal=!isfinite(f.system)||f.system<=0;
    BOOL staticScreen=!f.screenshotReplay&&(!isfinite(f.display)||f.display==0);
    BOOL screenCount=f.screenshotReplay?(f.display>=1||(!isfinite(f.system)&&isfinite(f.display))):YES;
    BOOL usbCount=f.screenshotReplay?(f.usb>=1||(!isfinite(f.system)&&isfinite(f.usb))):
        isfinite(f.usb)&&f.usb>0&&(unknownTotal||_usbShown);
    BOOL wifiCount=f.screenshotReplay?(f.wifi>=1||(!isfinite(f.system)&&isfinite(f.wifi))):
        isfinite(f.wifi)&&f.wifi>0&&(unknownTotal||_wifiShown);
    if(screenCount) [outputs addObject:@{@"rail":@(PFRailDisplay),@"key":@"Mac→内屏",@"watts":@(f.display)}];
    if(usbCount) [outputs addObject:@{@"rail":@(PFRailUSB),@"key":@"Mac→USB",@"watts":@(f.usb)}];
    if(wifiCount) [outputs addObject:@{@"rail":@(PFRailWiFi),@"key":@"Mac→Wi-Fi",@"watts":@(f.wifi)}];
    [outputs addObject:@{@"rail":@(PFRailOther),@"key":@"Mac→剩余未计量",@"watts":isfinite(f.other)?@(f.other):NSNull.null}];
    // Percentage geometry applies only when both real charging uses are
    // known and their independent input ledger reconciles. W labels stay real.
    BOOL fixedChargingShell=f.showsCharge&&!f.screenshotReplay&&!unknownSplit&&!f.showsBattery
        && f.inputBalanced
        && isfinite(f.system)&&system>.009&&charge>.009&&isfinite(adapterSystem)&&adapterSystem>.009;
    // Outside a reference screenshot, a glass card is a stable port envelope,
    // not an absolute watt meter. Noncharging routes use ONE relative scale for
    // both sides, while the numbers still show independent physical watts.
    BOOL fixedPorts=!f.screenshotReplay&&!fixedChargingShell;
    // The approved split and independently measured charge-only are the
    // only graphical allocation cases while charging. A small tolerance in
    // the ledger must never turn near-zero adapter→Mac into a giant charge line.
    if(fixedPorts&&f.showsCharge&&!chargeOnly){
        unknownSplit=YES;adapterSystem=NAN;sum=draw;
    }
    CGFloat fixedAdapterH=expanded?90:54;
    CGFloat ordinarySourceMin=expanded?16:14;
    BOOL mixedPorts=f.showsBattery&&f.showsAdapter&&!PFZeroAdapterOnBattery(f);
    BOOL knownMix=mixedPorts&&!unknownSplit&&f.inputBalanced&&isfinite(adapterSystem)&&draw>0&&adapterSystem>0;
    CGFloat minMacH=expanded?36:34,minChargeH=expanded?16:14;
    for(PFPort *port in _facets.allValues) {
        port.proportional=fixedChargingShell||fixedPorts;port.compactProportional=!expanded;
    }
    // Include real sub-watt rails even when they are not drawn at this zoom.
    BOOL outputsConflicted=isfinite(f.system)&&f.measuredTotal>system+.01;
    // Each part is still a real reading when their sum overshoots a total that was sampled
    // differently. Keep the branches, share the Mac's height by those readings, and leave
    // only the remainder unknown. Labels always show the measured watts.
    double outputFit=outputsConflicted?system/f.measuredTotal:1;
    CGFloat gap=expanded?7:5;
    CGFloat slotMinimum=fixedChargingShell?11:13;
    CGFloat outputGap=!expanded?gap:fixedChargingShell?(outputs.count>3?6:9):f.showsCharge?9:outputs.count<=3?18:outputs.count==4?10:7;
    double batteryShare=fmin(1,draw/fmax(1,sum*.33));
    CGFloat inputGap=expanded&&f.showsBattery&&f.showsAdapter?18.6+6.4*batteryShare:gap;
    if(fixedPorts){
        inputGap=gap;
        outputGap=outputs.count>=4?5:9;
        slotMinimum=11;
    }
    CGFloat room=height-4;
    // A common W-to-width scale. Keep the selected tier until actual space
    // is exhausted; only go down after a sustained stretch of low draw.
    double peak=fmax(1,fmax(system,fmax(f.adapter,sum)));
    double graphUnits=expanded?108:49;
    CGFloat macAnchor=floor(height*(expanded?.43:.40));
    double (^fits)(double) = ^double(double candidate) {
        double right=outputGap*(outputs.count>0?outputs.count-1:0);
        for(NSDictionary *o in outputs) {
            double v=PFValue(o,@"watts");
            right+=fmax(13,isfinite(v)&&isfinite(f.system)?v*candidate:0);
        }
        double left=f.showsBattery&&f.showsAdapter?
            fmax(13,draw*candidate)+fmax(18,(isfinite(f.adapter)?f.adapter:0)*candidate)+inputGap:
            fmax(21,(isfinite(f.adapter)&&f.showsAdapter?f.adapter:draw)*candidate);
        double halfMac=fmax(34,system*candidate)*.5;
        double under=f.showsCharge?fmax(13,charge*candidate)+gap:0;
        BOOL verticalFit=liveGeometry?(macAnchor-halfMac>=2&&macAnchor+halfMac+under<=height-2)
                                     :(2*halfMac+under<=room);
        return (!expanded||right<=room)&&left<=room-leftReserve&&verticalFit;
    };
    double scale=graphUnits/peak;
    // The electrically selected adapters form one source unless the system
    // reports disjoint per-port powers. Standby devices never consume this
    // active-port budget. An unresolved pair gets equal *slots*, not guessed W.
    CGFloat normalBatt=0,normalAdapter=0;
    CGFloat pendingCell=expanded?16:14;
    CGFloat normalCell=chargeOnly?fixedAdapterH-minMacH:pendingCell;
    CGFloat normalMac=fixedAdapterH-(f.showsCharge?normalCell:0);
    if(fixedPorts){
        if(mixedPorts){
            normalBatt=knownMix?fmin(fixedAdapterH-ordinarySourceMin,
                fmax(ordinarySourceMin,fixedAdapterH*draw/(adapterSystem+draw))):fixedAdapterH*.5;
            normalAdapter=fixedAdapterH-normalBatt;
        }else{
            normalBatt=f.showsBattery?fixedAdapterH:0;
            normalAdapter=PFZeroAdapterOnBattery(f)?(zeroPort?15:0):(f.showsAdapter?fixedAdapterH:0);
        }
        // Use the largest independently known denominator to keep an observed
        // disagreement visible. No absent measurement is estimated here.
        double denominator=fmax(system,sum);
        scale=chargeOnly?normalCell/charge:(denominator>0?normalMac/denominator:0);
        if(f.showsBattery&&draw>0)scale=fmin(scale,normalBatt/draw);
        if(isfinite(adapterSystem)&&adapterSystem>0)scale=fmin(scale,normalAdapter/adapterSystem);
        // A sub-point confirmed route has a one-point visibility floor. When
        // that floor would overflow the port/drawing area, reduce the common
        // scale for every measured route, never renormalize each side alone.
        double lo=0,hi=scale;
        for(NSUInteger pass=0;pass<=32;pass++){
            double k=pass?(lo+hi)*.5:hi;
            double incoming=(draw>.009?fmax(1,draw*k):0)
                  +(isfinite(adapterSystem)&&adapterSystem>.009?fmax(1,adapterSystem*k):0);
            double outgoing=0,rows=outputGap*(outputs.count?outputs.count-1:0);
            for(NSDictionary *o in outputs){
                double v=PFValue(o,@"watts");
                double bar=isfinite(v)&&v>0&&isfinite(f.system)&&system>0?fmax(1,v*outputFit*k):0;
                outgoing+=bar;rows+=fmax(slotMinimum,bar);
            }
            BOOL ok=incoming<=normalMac+1e-8&&(!expanded||(outgoing<=normalMac+1e-8&&rows<=room+1e-8));
            if(ok){lo=k;if(!pass)break;}else hi=k;
        }
        scale=lo;
    }else if(fixedChargingShell) {
        scale=fixedAdapterH/(system+charge);
    }else if(liveGeometry){
        const double tiers[]={18,30,45,65,90,120,155,200,275,380,520,720,1000,1400};
        double target=tiers[sizeof(tiers)/sizeof(tiers[0])-1];
        for(NSUInteger i=0;i<sizeof(tiers)/sizeof(tiers[0]);i++){
            if(peak<=tiers[i] && fits(graphUnits/tiers[i])){target=tiers[i];break;}
        }
        double now=NSProcessInfo.processInfo.systemUptime;
        if(_liveReference<=0||(fresh&&target>_liveReference)){
            _liveReference=target;_tierBelowSince=0;
        }else if(fresh&&target<_liveReference && peak<=_liveReference*.66){
            if(_tierBelowSince<=0)_tierBelowSince=now;
            else if(now-_tierBelowSince>=6.0){_liveReference=target;_tierBelowSince=0;}
        }else if(fresh) _tierBelowSince=0;
        scale=graphUnits/_liveReference;
        // Rare dense/compact unsupported layouts: fit without guessing a missing reading.
        if(!fits(scale))for(NSUInteger i=0;i<32&&!fits(scale);i++)scale*=.9;
    }else{
        _liveReference=0;_tierBelowSince=0;
        for(NSUInteger i=0;i<32&&!fits(scale);i++)scale*=.9;
    }
    CGFloat macH=fixedPorts?normalMac:fixedChargingShell?fmin(fixedAdapterH-minChargeH,fmax(minMacH,system*scale)):fmax(34,system*scale);
    CGFloat chargeH=fixedPorts?normalCell:fixedChargingShell?fixedAdapterH-macH:fmax(13,charge*scale);
    // The full-height inlet is just the docking silhouette. Preserve the
    // real W ratio and the *same* rail scale by fitting both measured widths
    // uniformly if a minimum-size card steals some display height.
    double railScale=fixedChargingShell?fmin(scale,fmin(macH/system,chargeH/charge)):scale;
    double needs=outputGap*(outputs.count>0?outputs.count-1:0);
    for(NSDictionary *o in outputs){
        double v=PFValue(o,@"watts");
        needs+=fmax(slotMinimum,isfinite(v)&&isfinite(f.system)?v*outputFit*railScale:0);
    }
    // Spend only existing vertical slack on the expanded device column. The
    // baseline gap above still participates in fitting the watt scale; giving
    // the spare area to gaps here cannot change watt widths or the source dock.
    // Original screenshots and compact keep their geometry. Five real
    // device slots already spread the chart: use a subtler 4% there rather
    // than reserving a tall column of air between tightly packed rails.
    if(expanded&&!f.screenshotReplay&&outputs.count>1){
        CGFloat extra=fmin(needs*(outputs.count>=5?.04:.10),fmax(0,room-needs));
        outputGap+=extra/(outputs.count-1);
        needs+=extra;
    }
    // Keep the exact center/Mac/charging anchors that define the approved
    // silhouettes. Any column alignment below is decoration, never a new
    // watt scale or a reason to move the charging inlet.
    CGFloat group=macH+(f.showsCharge?gap+chargeH:0);
    CGFloat macY=liveGeometry?macAnchor:(height-group)*.5+macH*.5;
    CGFloat jointCenter=height*.5;
    if(fixedChargingShell){
        // A shared centerline, not two independent anchors. When secondary
        // plugs reserve rows on the left, move the entire charging group
        // together so the two known branches never both lean up/down.
        CGFloat lowest=MAX(2+group*.5,leftReserve+2+fixedAdapterH*.5);
        CGFloat highest=height-2-group*.5;
        jointCenter=MIN(highest,MAX(lowest,jointCenter));
        macY=jointCenter-group*.5+macH*.5;
    }
    CGFloat chargeY=macY+macH*.5+gap+chargeH*.5;
    CGFloat battH=fixedPorts?normalBatt:fmax(13,draw*scale);
    CGFloat adapterH=fixedPorts?normalAdapter:fixedChargingShell?fixedAdapterH:fmax(18,(isfinite(f.adapter)?f.adapter:0)*scale);
    CGFloat battY=macY, adapterY=macY;
    if(fixedPorts){
        CGFloat sourceGroup=mixedPorts?fixedAdapterH+inputGap:fixedAdapterH;
        // Reserve standby rows first. On the same topology this axis cannot
        // move when watts or the count of visible *outputs* change.
        CGFloat upper=fmax(leftReserve+2+sourceGroup*.5,2+group*.5);
        CGFloat lower=height-2-fmax(sourceGroup,group)*.5;
        CGFloat axis=fmin(lower,fmax(upper,height*.5));
        macY=axis-group*.5+macH*.5;
        chargeY=macY+macH*.5+gap+chargeH*.5;
        if(mixedPorts){
            CGFloat leftAxis=axis, leftSpan=sourceGroup;
            if(expanded && knownMix && f.mode==PFHybrid && draw>.009 && adapterSystem>.009
               && !aggregate && !outputsConflicted){
                // Match the visual bounds, not the sum of sensor watts. The
                // 90 pt budget of the two real input cards never changes.
                // Preserve their 7 pt minimum gap and cap decorative air at
                // 26 pt. Keep standby rows out of the source group's height.
                CGFloat rightTop=fmax(2,fmin(height-needs-2,macY-needs*.5));
                CGFloat rightAxis=rightTop+needs*.5;
                CGFloat ceiling=leftReserve+2,floor=height-2;
                CGFloat withSameCenter=2*fmin(rightAxis-ceiling,floor-rightAxis)-fixedAdapterH;
                CGFloat targetGap=fmin(26,needs-fixedAdapterH);
                inputGap=fmax(gap,fmin(targetGap,withSameCenter));
                leftSpan=fixedAdapterH+inputGap;
                // When standby rows or the chart edge prevent an exact
                // match, choose the nearest legal center, not false height.
                leftAxis=fmin(floor-leftSpan*.5,fmax(ceiling+leftSpan*.5,rightAxis));
            }
            CGFloat top=leftAxis-leftSpan*.5;
            battY=top+battH*.5;adapterY=top+battH+inputGap+adapterH*.5;
        }else{battY=axis;adapterY=zeroPort?2+spareCount*20+adapterH*.5:axis;}
    }else if(f.showsBattery&&f.showsAdapter) {
        CGFloat shift=expanded?5.1+14.3*(1-batteryShare):0;
        CGFloat start=fmax(leftReserve+2,leftReserve+(height-leftReserve-battH-adapterH-inputGap)*.5-shift);
        battY=start+battH*.5; adapterY=start+battH+inputGap+adapterH*.5;
    } else if(f.showsCharge) {
        if(fixedChargingShell) adapterY=jointCenter;
        else adapterY=fmax(leftReserve+adapterH*.5+2,fmin(height-adapterH*.5-2,(chargeY+macY)*.5));
    } else {
        adapterY=MIN(height-adapterH*.5-2,fmax(leftReserve+adapterH*.5+2,adapterY));
        battY=MIN(height-battH*.5-2,fmax(leftReserve+battH*.5+2,battY));
    }
    NSMutableSet *visible=[NSMutableSet setWithObject:@(PFRailMac)];
    NSMutableArray *routes=[NSMutableArray new];
    if(f.showsBattery) {
        [visible addObject:@(PFRailBattery)];
        [self port:PFRailBattery frame:NSMakeRect(ChartEdgeInset,battY-battH*.5,leftW,battH)
         value:isfinite(f.battery)?draw:NAN f:f iconOnly:YES badge:nil expanded:expanded];
    }
    if(f.showsAdapter&&(!aggregate||f.adapter>.009||!isfinite(f.adapter))) {
        [visible addObject:@(PFRailAdapter)];
        [self port:PFRailAdapter frame:NSMakeRect(ChartEdgeInset,adapterY-adapterH*.5,leftW,adapterH)
         value:f.adapter f:f iconOnly:YES badge:nil expanded:expanded];
        PFPort *tot=_facets[@(PFRailAdapter)];
        NSImage *symbol=aggregate?_adapterSummary:_adapterPlug;
        if(tot.icon.image!=symbol){tot.icon.image=symbol;_adapterGlyphChanges++;}
        if(aggregate) {
            NSString *hint=[NSString stringWithFormat:PFL(@"总输入 %@；端口未确认，不是第三个电源。"),PFWatts(f.adapter)];
            tot.wrapper.toolTip=hint; tot.button.toolTip=hint; [tot.button setAccessibilityLabel:hint];
        }
        if(elected) {
            PFPort *active=_facets[@(PFRailAdapter)];
            NSString *hint=[NSString stringWithFormat:PFL(@"电源 %@：%@；%@；协商上限 %@"),slotText(elected),portTitle(elected),adapterState(elected,f.adapter),capacityText(elected)];
            active.wrapper.toolTip=hint; active.button.toolTip=hint; [active.button setAccessibilityLabel:hint];
        }
    }
    if(f.showsCharge) {
        [visible addObject:@(PFRailCharge)];
        [self port:PFRailCharge frame:NSMakeRect(centerX,chargeY-chargeH*.5,centerW,chargeH)
         value:charge>0?charge:NAN f:f iconOnly:YES badge:nil expanded:expanded];
    }
    NSString *badge=!expanded&&outputs.count&&!fixedChargingShell?PFDecimal(outputs.count,0):nil;
    [self port:PFRailMac frame:NSMakeRect(centerX,macY-macH*.5,centerW,macH)
          value:f.system f:f iconOnly:NO badge:badge expanded:expanded];
    NSColor *neutral=NSColor.grayColor;
    // One mismatched budget never erases otherwise valid inputs. Show a separate
    // ledger discrepancy rather than a fictitious source, and dash unverified paths.
    CGFloat inputScale=(fixedChargingShell||fixedPorts)?railScale:(sum*scale>macH?macH/sum:scale);
    CGFloat batteryWidth=draw>.009?fmax(1,draw*inputScale):0;
    CGFloat macInputWidth=fixedChargingShell?system*railScale:(isfinite(adapterSystem)&&adapterSystem>.009?fmax(1,adapterSystem*inputScale):0);
    CGFloat chargeWidth=fixedChargingShell?charge*railScale:(fixedPorts?(chargeOnly?normalCell:0):(charge>.009?fmax(1,charge*scale):0));
    CGFloat topIn=macY-(macInputWidth+batteryWidth)*.5;
    BOOL confirmedSource=NO;
    if(f.showsBattery&&draw>.009) {
        [self band:routes key:@"电池→Mac" start:CGPointMake(source,battY) end:CGPointMake(sink,topIn+batteryWidth*.5)
            watts:draw scale:inputScale color:neutral dotted:f.sourceTransition stack:0];
        BOOL routeOK=pulse&&!f.sourceTransition&&isfinite(f.battery)&&f.battery<-.009&&
            (f.mode==PFDischarging||f.mode==PFHybrid||f.mode==PFBatteryExternalUnknown);
        routes.lastObject[@"pulseEligible"]=@(routeOK);
        routes.lastObject[@"pulseRoute"]=@"source";
        routes.lastObject[@"pulseSourceIdentity"]=@"battery";
        routes.lastObject[@"pulseNodeID"]=pulseNodeID(PFRailBattery);
        confirmedSource|=routeOK;
    }
    if(f.showsAdapter&&adapterSystem>.009) {
        [self band:routes key:@"适配器→Mac" start:CGPointMake(source,adapterY-chargeWidth*.5) end:CGPointMake(sink,topIn+batteryWidth+macInputWidth*.5)
            watts:fixedChargingShell?system:adapterSystem scale:inputScale color:neutral dotted:NO stack:0];
        if(aggregate)routes.lastObject[@"label"]=PFLFormat(@"合计 %@",PFRibbonWatts(fixedChargingShell?system:adapterSystem));
        // No animated attribution on a multi-port aggregate whose active input is unconfirmed.
        BOOL routeOK=pulse&&!aggregate&&!f.sourceTransition&&isfinite(f.adapter)&&adapterSystem>.009;
        routes.lastObject[@"pulseEligible"]=@(routeOK);
        routes.lastObject[@"pulseRoute"]=@"source";
        routes.lastObject[@"pulseSourceIdentity"]=elected?[NSString stringWithFormat:@"adapter:%@",elected[@"slot"]]:@"adapter:confirmed-unlisted";
        routes.lastObject[@"pulseNodeID"]=pulseNodeID(PFRailAdapter);
        confirmedSource|=routeOK;
    } else if(f.showsAdapter&&(!isfinite(f.adapter)||(f.adapter>.009&&(!isfinite(adapterSystem)||f.sourceTransition)))) {
        [self band:routes key:@"输入待确认" start:CGPointMake(source,adapterY) end:CGPointMake(sink,macY)
            watts:0 scale:scale color:neutral dotted:YES stack:0];
        routes.lastObject[@"showLabel"]=@YES;
        routes.lastObject[@"label"]=f.sourceTransition?PFL(@"输入待确认"):!isfinite(f.adapter)?PFL(@"外接输入未读取"):PFL(@"分流待确认");
    }
    if(f.showsCharge){
        BOOL measured=charge>.009;
        BOOL known=measured&&!unknownSplit&&isfinite(f.adapter)&&f.adapter>=charge&&!f.sourceTransition&&!unreconciledInput;
        double branchOffset=isfinite(adapterSystem)?macInputWidth*.5:4;
        [self band:routes key:known?@"适配器→电池":@"适配器→电池（功率待定）" start:CGPointMake(source,adapterY+branchOffset)
            end:CGPointMake(sink,chargeY) watts:known?charge:NAN scale:scale color:NSColor.systemGreenColor dotted:!known stack:0];
        if(!known&&measured){
            routes.lastObject[@"showLabel"]=@YES;
            routes.lastObject[@"label"]=PFRibbonWatts(charge);
        }else if(!known&&!isfinite(f.adapter))routes.lastObject[@"showLabel"]=@NO;
        routes.lastObject[@"pulseRoute"]=@"charge";
        routes.lastObject[@"pulseSink"]=railName(PFRailCharge,f.hasBattery);
        routes.lastObject[@"pulseEligible"]=@(pulse&&confirmedSource&&!aggregate&&known);
    }
    if(fixedChargingShell && !unknownSplit && charge>.009 && isfinite(f.adapter)
       && f.adapter>=charge && !f.sourceTransition){
        // The fixed collar is an unnumbered port silhouette, not a new
        // measured ribbon. The ordinary route widths are never overwritten.
        NSArray *mouth=@[@(adapterY-adapterH*.5),@(adapterY+adapterH*.5)];
        for(NSMutableDictionary *route in routes){
            NSString *key=route[@"key"];
            if(![route[@"dotted"] boolValue] && ([key isEqual:@"适配器→Mac"]||[key isEqual:@"适配器→电池"])){
                route[@"fixedInletCollar"]=mouth;
                route[@"width"]=@([key isEqual:@"适配器→Mac"]?macInputWidth:chargeWidth);
                route[@"unclampedWidth"]=@YES;
            }
        }
    }
    if(expanded&&outputs.count) {
        double sumDrawn=0;
        for(NSDictionary *o in outputs){
            double v=PFValue(o,@"watts"); if(isfinite(v)) sumDrawn+=v;
        }
        // In a nonclosing sample place measured bands inside the node without rescaling the rails elsewhere.
        double outgoingScale=(!isfinite(f.system)?0:(fixedChargingShell||fixedPorts)?railScale*outputFit:(sumDrawn>system&&sumDrawn>0?MIN(scale,macH/sumDrawn):scale));
        double visualTotal=0;
        for(NSDictionary *o in outputs){
            double v=PFValue(o,@"watts");
            if(isfinite(v)&&v>0&&outgoingScale>0)visualTotal+=fixedChargingShell?v*outgoingScale:fmax(1,v*outgoingScale);
        }
        double top=macY-visualTotal*.5;
        CGFloat row=MAX(2,MIN(height-needs-2,macY-needs*.5));
        if(fixedChargingShell){
            // Charging makes the Mac sit above the charging battery. Only
            // nudge an over-high *device column* toward the chart center.
            // The upper device starts at least 3 pt above the Mac when
            // there's room; never push down past an already closer top.
            CGFloat upwardBias=fmax(0,height*.5-(row+needs*.5));
            CGFloat relativeTop=fmax(0,macY-macH*.5-3-row);
            CGFloat bottomRoom=fmax(0,height-2-row-needs);
            row+=fmin(fmin(16,upwardBias*.60),fmin(relativeTop,bottomRoom));
        }
        for(NSDictionary *o in outputs) {
            PFRail r=(PFRail)[o[@"rail"] unsignedIntegerValue];
            double v=PFValue(o,@"watts");
            BOOL strictOutput=fixedChargingShell&&isfinite(v)&&v>0&&isfinite(f.system);
            CGFloat bar=fmax(slotMinimum,isfinite(v)&&isfinite(f.system)?v*outputFit*railScale:0);
            CGFloat thickness=isfinite(v)&&v>0&&outgoingScale>0?(strictOutput?v*outgoingScale:fmax(1,v*outgoingScale)):0;
            CGFloat contourH=strictOutput?fmax(11,thickness):bar;
            double y=row+bar*.5;
            [visible addObject:@(r)];
            BOOL staticCard=r==PFRailDisplay&&staticScreen;
            _facets[@(r)].staticStatus=staticCard?(isfinite(v)?PFCenterWatts(0):@"—"):nil;
            [self port:r frame:NSMakeRect(rightX,y-contourH*.5,rightW,contourH)
              value:v f:f iconOnly:YES badge:nil expanded:YES];
            if(staticCard){row+=bar+outputGap;continue;}
            [self band:routes key:o[@"key"] start:CGPointMake(macOut,top+thickness*.5)
             end:CGPointMake(destination,y) watts:v scale:outgoingScale color:r==PFRailChip?neutral:railColor(r)
             dotted:!isfinite(v)||!isfinite(f.system)||(!f.screenshotReplay&&f.system<=0)||v==0||(r==PFRailChip&&!f.chipComplete) stack:1];
            if(!f.screenshotReplay && ![routes.lastObject[@"dotted"] boolValue]){
                routes.lastObject[@"sharedOutletAllowed"]=@YES;
            }
            if(strictOutput&&![routes.lastObject[@"dotted"] boolValue]){
                routes.lastObject[@"width"]=@(thickness);
                routes.lastObject[@"unclampedWidth"]=@YES;
            }
            if (isfinite(v)) routes.lastObject[@"label"]=r==PFRailChip&&!f.chipComplete?PFChipWatts(f):PFRibbonWatts(v);
            routes.lastObject[@"pulseEligible"]=@(pulse&&confirmedSource&&isfinite(v)&&v>.009&&
                ![routes.lastObject[@"dotted"] boolValue]&&(r!=PFRailOther||f.splitBalanced));
            routes.lastObject[@"pulseRoute"]=r==PFRailOther?@"balance":@"load";
            routes.lastObject[@"pulseSink"]=railName(r,f.hasBattery);
            top+=thickness; row+=bar+outputGap;
        }
    }
    if(f.screenshotReplay)for(NSMutableDictionary *route in routes)route[@"legacyLabelPlacement"]=@YES;
    if(!f.showsCharge&&!f.screenshotReplay)for(NSMutableDictionary *route in routes)
        if(![route[@"dotted"] boolValue])route[@"exactForkWidths"]=@YES;
    for(NSNumber *r in _facets)if(![visible containsObject:r])[_facets[r] hide];
    for (NSUInteger side=0;side<2;side++) {
        NSArray *ordered=[[routes filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *o,NSDictionary *b){
            (void)b; return [o[@"stack"] unsignedIntegerValue]==side&&[o[@"showLabel"] boolValue];
        }]] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"labelY"] compare:b[@"labelY"]];}];
        CGFloat next=6;
        NSUInteger i=0;
        for(NSMutableDictionary *o in ordered){
            CGFloat ceiling=height-6-(ordered.count-1-i)*12;
            CGFloat y=MAX(next,MIN(ceiling,[o[@"labelY"] doubleValue]));
            o[@"labelY"]=@(y); next=y+12; i++;
        }
    }
    NSMutableArray *contours=[NSMutableArray new];
    NSMutableDictionary *ports=[NSMutableDictionary new];
    for(NSNumber *rail in [[_facets allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        PFPort *node=_facets[rail];
        if(node.wrapper.superview){
            NSString *key=railName(rail.unsignedIntegerValue,f.hasBattery);
            NSMutableDictionary *desc=[[node glassDescriptor:key] mutableCopy];
            NSString *sourceNode=pulseNodeID(rail.unsignedIntegerValue);
            if(sourceNode)desc[@"pulseNodeID"]=sourceNode;
            [contours addObject:desc];ports[key]=node;
        }
    }
    for(NSUInteger i=0;i<spareCount;i++){
        NSString *k=[NSString stringWithFormat:@"电源 %@",spares[i][@"slot"]];
        [contours addObject:[_standbyPorts[i] glassDescriptor:k]];ports[k]=_standbyPorts[i];
    }
    _glassNodes=contours;
    _livePorts=ports;_bands=routes;
    BOOL animated=liveGeometry&&fresh&&!f.sourceTransition&&NSEqualSizes(_lastChartSize,self.bounds.size);
    _lastChartSize=self.bounds.size;
    [_ribbons setStreams:_bands nodes:_glassNodes animated:animated];
    [self setAccessibilityLabel:[NSString stringWithFormat:PFL(@"%@；整机 %@；芯片 %@；内屏 %@；外供 %@"),PFModeLabel(f.mode),
                                 PFWatts(f.system),PFChipWatts(f),PFWatts(f.display),PFWatts(f.usb)]];
}

@end
@interface PFPanel () 
@end
static const PFRail PFPanelSectionRails[] = {PFRailAdapter,PFRailBattery,PFRailChip,PFRailOther};
static const NSInteger PFNoInline=-1, PFOptionsInline=-2;

@interface PFPanel ()
- (void)layoutPanel;
- (void)toggleRail:(PFRail)rail;
- (void)openRail:(NSInteger)rail;
- (void)updateInline;
- (CGFloat)layoutDetailRows:(NSArray *)rows options:(BOOL)options width:(CGFloat)docW trailingInset:(CGFloat)tail;
- (void)applyInlineHeight:(CGFloat)height;
- (void)requestPanelHeight;
@end

@implementation PFPanel {
    NSView *_summary,*_inlineCard;
    NSMutableArray<NSButton *> *_optionButtons;
    NSButton *_actions;
    NSImageView *_actionGlyph,*_detailIcon;
    PFChart *_chart;
    PFMeter *_meter;
    NSTextField *_modeText,*_badge,*_note,*_inlineValue;
    PFDetailCell *_inlineTitle,*_inlineSubtitle;
    PFNumberView *_inlineTicker;
    NSMutableArray<PFNumberView *> *_summaryTickers;
    NSMutableArray<PFDetailCell *> *_headings;
    NSMutableArray<NSTextField *> *_values;
    NSScrollView *_scroll;
    PFDetailDocument *_document;
    NSMutableArray<PFDetailCell *> *_rowLabels,*_rowValues,*_rowShares;
    NSArray<NSDictionary *> *_inlineAlignment;
    NSDictionary *_reading;
    PFFlow _flow;
    NSInteger _numberContextRevision,_detailNumberSession;
    NSArray *_numberContext;
    NSString *_numberDecimal;
    NSInteger _numberPresentation;
    BOOL _readoutsRolling;
    NSString *_demo;
    BOOL _paused,_expanded,_showExamples,_showLanguage,_revealScroller;
    NSInteger _activeRail;
    CGFloat _requestedHeight,_detailCap,_detailNatural;
    NSString *_flash;
    NSUInteger _flashTicket;
}

- (BOOL)isFlipped {return YES;}
- (instancetype)initWithFrame:(NSRect)frame {
    if(!(self=[super initWithFrame:frame]))return nil;
    _reading=@{};_activeRail=PFNoInline;_expanded=YES;
    _optionButtons=[NSMutableArray new];
    _meter=[[PFMeter alloc] initWithFrame:NSZeroRect];[self addSubview:_meter];
    [_meter setAccessibilityLabel:PFL(@"电池电量")];
    _modeText=field(self,NSZeroRect,10,NSFontWeightMedium,NSColor.labelColor,NSTextAlignmentLeft,NO);
    _badge=field(self,NSZeroRect,10,NSFontWeightMedium,NSColor.labelColor,NSTextAlignmentRight,NO);
    _chart=[[PFChart alloc] initWithFrame:NSZeroRect];[self addSubview:_chart];
    __weak typeof(self) weakSelf=self;
    _chart.selectedRail=^(PFRail rail) {
        PFPanel *p=weakSelf;
        if(rail==PFRailMac){p.expanded=!p.expanded;if(p.expansionChanged)p.expansionChanged(p.expanded);return;}
        [p toggleRail:rail==PFRailCharge ? PFRailBattery:rail];
    };
    _note=field(self,NSZeroRect,10,NSFontWeightRegular,NSColor.labelColor,NSTextAlignmentLeft,NO);
    _note.maximumNumberOfLines=2;_note.lineBreakMode=NSLineBreakByWordWrapping;

    PFPlane *summaryBody=[PFPlane new];
    _summary=glass(NSZeroRect,summaryBody,PFSpecRadius,nil,NO,NO);[self addSubview:_summary];
    [_summary setAccessibilityElement:YES];[_summary setAccessibilityRole:NSAccessibilityGroupRole];
    // A lone low-emphasis affordance beside the existing readouts; no extra header or row.
    _actionGlyph=sym(summaryBody,NSZeroRect,@"ellipsis",@"",13,NSColor.labelColor);[_actionGlyph setAccessibilityElement:NO];
    _actions=[NSButton buttonWithTitle:@"" target:self action:@selector(toggleOptions:)];_actions.bordered=NO;
    _actions.toolTip=PFL(@"在功率图下展开选项");[_actions setAccessibilityLabel:PFL(@"更多选项")];[self addSubview:_actions];
    _headings=[NSMutableArray new];_values=[NSMutableArray new];_summaryTickers=[NSMutableArray new];
    for(NSUInteger i=0;i<3;i++){
        PFDetailCell *heading=[PFDetailCell new];heading.decorative=YES;[summaryBody addSubview:heading];[_headings addObject:heading];
        [_values addObject:field(summaryBody,NSZeroRect,11.2,NSFontWeightSemibold,NSColor.labelColor,NSTextAlignmentCenter,NO)];
        _values.lastObject.hidden=YES;
        PFNumberView *ticker=[PFNumberView new];[summaryBody addSubview:ticker];[_summaryTickers addObject:ticker];[ticker setAccessibilityElement:NO];
    }

    PFPlane *inlineBody=[PFPlane new];
    inlineBody.wantsLayer=YES;inlineBody.layer.cornerRadius=PFSpecRadius;
    inlineBody.layer.cornerCurve=kCACornerCurveContinuous;inlineBody.layer.masksToBounds=YES;
    _inlineCard=glass(NSZeroRect,inlineBody,PFSpecRadius,nil,NO,NO);[self addSubview:_inlineCard];
    _inlineTitle=[PFDetailCell new];_inlineTitle.semanticHeading=YES;[inlineBody addSubview:_inlineTitle];
    _detailIcon=sym(inlineBody,NSZeroRect,@"list.bullet",@"",12,NSColor.labelColor);[_detailIcon setAccessibilityElement:NO];
    _inlineValue=field(inlineBody,NSZeroRect,10.1,NSFontWeightMedium,NSColor.secondaryLabelColor,NSTextAlignmentRight,NO);
    _inlineValue.hidden=YES;
    _inlineSubtitle=[PFDetailCell new];[inlineBody addSubview:_inlineSubtitle];
    _inlineTicker=[PFNumberView new];[inlineBody addSubview:_inlineTicker];
    _scroll=[[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.hasVerticalScroller=YES;_scroll.hasHorizontalScroller=NO;_scroll.autohidesScrollers=YES;
    _scroll.scrollerStyle=NSScroller.preferredScrollerStyle;_scroll.drawsBackground=NO;_scroll.borderType=NSNoBorder;
    _scroll.verticalScroller.controlSize=NSControlSizeSmall;
    _scroll.horizontalScrollElasticity=NSScrollElasticityNone;
    _scroll.automaticallyAdjustsContentInsets=NO;_scroll.contentInsets=NSEdgeInsetsMake(0,0,0,0);
    [inlineBody addSubview:_scroll];
    _document=[PFDetailDocument new];_scroll.documentView=_document;
    _rowLabels=[NSMutableArray new];_rowValues=[NSMutableArray new];_rowShares=[NSMutableArray new];
    [self setReading:@{} demoKey:nil paused:NO];
    return self;
}

- (void)layoutPanel {
    CGFloat width=NSWidth(self.bounds)>0?NSWidth(self.bounds):PFPanelWidth;
    CGFloat content=width-2*ContentInset;
    _meter.frame=NSMakeRect(ContentInset,8,content,21);
    CGFloat badgeW=MIN(floor(content*.46),MAX(48,ceil([_badge.stringValue sizeWithAttributes:@{NSFontAttributeName:_badge.font}].width)+6));
    _modeText.frame=NSMakeRect(ContentInset,32,content-badgeW-9,15);
    _badge.frame=NSMakeRect(ContentInset+content-badgeW,32,badgeW,15);
    CGFloat spares=0;
    NSArray *sources=PFAdapterSources(_reading);
    for(NSDictionary *row in sources)if(![row[@"state"] isEqual:@"active"])spares+=20;
    spares=MIN(160,spares);
    if(PFDedicatedZeroPort(_flow,sources))spares+=20;
    CGFloat chartH=_expanded?ChartH+MAX(0,spares-60):ChartCompactH+spares;
    _chart.frame=NSMakeRect(ContentInset,GraphY+3,content,chartH);
    CGFloat end=NSMaxY(_chart.frame);
    NSString *note=_note.stringValue;
    BOOL wraps=[note sizeWithAttributes:@{NSFontAttributeName:_note.font}].width>content-4;
    CGFloat noteSpace=!note.length?0:wraps?29:16;
    _note.hidden=!note.length;
    _note.frame=NSMakeRect(ContentInset,end+1,content,noteSpace);
    _summary.frame=NSMakeRect(ContentInset,end+6+noteSpace,content,42);
    CGFloat col=(content-32)/3;
    _actionGlyph.frame=NSMakeRect(content-25,13,15,15);
    _actions.frame=NSMakeRect(NSMaxX(_summary.frame)-33,NSMinY(_summary.frame)+5,32,32);
    for(NSUInteger i=0;i<3;i++){
        _headings[i].frame=NSMakeRect(col*i+3,5,col-6,15);
        _values[i].frame=NSMakeRect(col*i+3,21,col-6,15);
        _summaryTickers[i].frame=_values[i].frame;
    }
    BOOL show=_activeRail!=PFNoInline;
    _inlineCard.hidden=!show;
    CGFloat inlineY=NSMaxY(_summary.frame)+8;
    CGFloat offered=_activeRail==PFOptionsInline&&(_showExamples||_showLanguage)?184:151;
    CGFloat room=self.maximumPanelHeight>0?self.maximumPanelHeight-inlineY-ContentInset:offered;
    _detailCap=MIN(offered,MAX(PFDetailHeader+PFDetailMinViewport,room));
    _inlineCard.frame=NSMakeRect(ContentInset,inlineY,content,show?MIN(_detailCap,MAX(PFDetailHeader+PFDetailMinViewport,NSHeight(_inlineCard.frame))):0);
    _detailIcon.frame=NSMakeRect(PFDetailPad,8,14,14);
    CGFloat titleX=PFDetailPad+22,valueStart=floor(content*.54);
    _inlineTitle.frame=NSMakeRect(titleX,7,MAX(0,valueStart-titleX-9),20);
    _inlineValue.frame=NSMakeRect(valueStart,7,content-valueStart-PFDetailPad,20);
    _inlineSubtitle.frame=_inlineValue.frame;
    _inlineTicker.frame=_inlineValue.frame;
    [self applyInlineHeight:NSHeight(_inlineCard.frame)];
}
- (void)applyInlineHeight:(CGFloat)height {
    NSRect card=_inlineCard.frame;card.size.height=height;_inlineCard.frame=card;
    // Outer clip owns both the width and rounded bottom edge. The separate
    // document margins protect text from the native scroller and the corners.
    _scroll.frame=NSMakeRect(0,PFDetailHeader,NSWidth(card),MAX(0,height-PFDetailHeader));
}
- (void)requestPanelHeight {
    CGFloat height=ceil(NSMaxY(_inlineCard.hidden?_summary.frame:_inlineCard.frame)+ContentInset);
    if(height!=_requestedHeight){
        _requestedHeight=height;
        if(_heightChanged)_heightChanged(height);else [self setFrameSize:NSMakeSize(NSWidth(self.bounds),height)];
    }
}
- (void)toggleRail:(PFRail)rail { [self openRail:_activeRail==(NSInteger)rail?PFNoInline:(NSInteger)rail]; }
- (void)openRail:(NSInteger)rail {
    if(_activeRail==rail)return;
    _detailNumberSession++;
    _activeRail=rail;_showExamples=NO;_showLanguage=NO;_revealScroller=rail!=PFNoInline;
    [_scroll.contentView scrollToPoint:NSZeroPoint];
    [self setReading:_reading demoKey:_demo paused:_paused];
}
- (void)resetForMenuOpening {
    _numberContext=nil;_detailNumberSession++;
    _activeRail=PFNoInline;_showExamples=NO;_showLanguage=NO;_revealScroller=NO;_flash=nil;
    for(NSButton *button in _optionButtons){button.hidden=YES;[button setAccessibilityElement:NO];}
    [_scroll.contentView scrollToPoint:NSZeroPoint];
}
- (BOOL)isExpanded {return _expanded;}
- (void)setExpanded:(BOOL)expanded {
    if(_expanded==expanded)return;
    _expanded=expanded;
    [self setReading:_reading demoKey:_demo paused:_paused];
}
- (void)setLoginItem:(PFLoginItem)state {
    if(_loginItem==state)return;
    _loginItem=state;
    if(_activeRail==PFOptionsInline)[self updateInline];
}
- (void)setWelcome:(NSString *)text {
    _welcome=[text copy];
    [self setReading:_reading demoKey:_demo paused:_paused];
}
- (void)flash:(NSString *)message {
    _flash=[message copy];NSUInteger ticket=++_flashTicket;
    [self setReading:_reading demoKey:_demo paused:_paused];
    NSAccessibilityPostNotificationWithUserInfo(NSApp,NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey:message,NSAccessibilityPriorityKey:@(NSAccessibilityPriorityMedium)});
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        PFPanel *p=weakSelf;
        if(!p||p->_flashTicket!=ticket||!p->_flash)return;
        p->_flash=nil;[p setReading:p->_reading demoKey:p->_demo paused:p->_paused];
    });
}
- (void)openPowerLedger { [self openRail:PFRailOther]; }
- (void)openInputs { [self openRail:PFRailAdapter]; }
- (void)openBattery { [self openRail:PFRailBattery]; }
- (void)openChip { [self openRail:PFRailChip]; }
- (void)simulateNodeClick:(PFRail)rail { [_chart performRailPress:rail]; }
- (void)simulateOptionsClick { [_actions performClick:nil]; }
- (void)toggleOptions:(id)sender {(void)sender;[self openRail:_activeRail==PFOptionsInline?PFNoInline:PFOptionsInline];}

- (NSArray<NSArray<NSString *> *> *)optionRows {
    NSMutableArray *list=[NSMutableArray arrayWithObject:@[@"language",PFLFormat(@"语言 · %@",PFLanguageName(PFLanguageOverride()))]];
    if(_showLanguage)for(NSString *choice in @[@"system",@"zh-Hans",@"zh-Hant",@"en"])
        [list addObject:@[[@"lang:" stringByAppendingString:choice],PFLanguageName(choice)]];
    [list addObjectsFromArray:@[
        @[@"battery",PFL(@"电池明细")],@[@"copy",PFL(@"复制完整功率明细")],
        @[@"examples",_showExamples?PFL(@"收起示例与原图回放"):PFL(@"展开示例与原图回放")]
    ]];
    if(_showExamples)for(NSString *k in [PFDemoOrder() arrayByAddingObjectsFromArray:@[@"dualAdapter",@"reference1",@"reference2"]]){
        NSString *name=PFModeLabel(PFCompute(PFDemos()[k]).mode);
        if([k isEqual:@"reference1"])name=PFLFormat(@"原图 · %@",PFCenterWatts(129));
        else if([k isEqual:@"reference2"])name=PFLFormat(@"原图 · %@",PFCenterWatts(89));
        else if([k isEqual:@"dualAdapter"])name=PFL(@"两路外接电源");
        [list addObject:@[[ @"demo:" stringByAppendingString:k],[ @"    " stringByAppendingString:name]]];
    }
    [list addObject:@[_demo?@"live":@"pause",_demo?PFL(@"返回本机实时"):_paused?PFL(@"继续实时采样"):PFL(@"暂停本次采样")]];
    NSDictionary *nodes=[_chart geometry][@"nodes"];
    if(!nodes[railName(PFRailAdapter,_flow.hasBattery)])[list addObject:@[@"power",PFL(@"外接电源明细")]];
    if(!nodes[railName(PFRailChip,_flow.hasBattery)])[list addObject:@[@"chip",PFL(@"芯片明细")]];
    if(!nodes[railName(PFRailOther,_flow.hasBattery)])[list addObject:@[@"ledger",PFL(@"整机明细")]];
    if(_loginItem!=PFLoginUnavailable)
        [list addObject:@[@"login",_loginItem==PFLoginNeedsApproval?PFL(@"登录时启动 · 待系统允许"):PFL(@"登录时启动")]];
    [list addObject:@[@"quit",PFL(@"退出 PowerSankey")]];
    return list;
}
- (void)pickOption:(NSButton *)sender {
    NSArray *list=[self optionRows];
    if(sender.tag<0||sender.tag>=(NSInteger)list.count)return;
    NSString *act=list[sender.tag][0];
    if([act isEqual:@"language"]){
        _showLanguage=!_showLanguage;
        _showExamples=NO;
        [self scrollDetailToTopForAudit];
        _revealScroller=YES;[self layoutPanel];[self updateInline];return;
    }
    if([act hasPrefix:@"lang:"]){
        if(PFSetLanguageOverride([act substringFromIndex:5])){
            [self setReading:_reading demoKey:_demo paused:_paused];
            if(_languageChanged)_languageChanged();
        }
        return;
    }
    if([act isEqual:@"examples"]){
        _showLanguage=NO;
        _showExamples=!_showExamples;_revealScroller=YES;[self layoutPanel];[self updateInline];return;
    }
    if([act isEqual:@"battery"]){[self openBattery];return;}
    if([act isEqual:@"power"]){[self openInputs];return;}
    if([act isEqual:@"chip"]){[self openChip];return;}
    if([act isEqual:@"ledger"]){[self openPowerLedger];return;}
    if([act isEqual:@"copy"]){[self copyLedger:nil];[self openRail:PFNoInline];[self flash:PFL(@"已复制明细")];return;}
    if([act isEqual:@"login"]){if(_toggleLogin)_toggleLogin();return;}
    if([act isEqual:@"quit"]){if(_quitApp)_quitApp();return;}
    [self openRail:PFNoInline];
    if([act isEqual:@"pause"]){if(_togglePause)_togglePause();return;}
    if([act isEqual:@"live"]){if(_chooseDemo)_chooseDemo(nil);return;}
    if([act hasPrefix:@"demo:"]&&_chooseDemo)_chooseDemo([act substringFromIndex:5]);
}
- (void)scrollDetailToTopForAudit {
    [_scroll.contentView scrollToPoint:NSZeroPoint];[_scroll reflectScrolledClipView:_scroll.contentView];
}
- (void)scrollDetailToEndForAudit {
    [_scroll.contentView scrollToPoint:NSMakePoint(0,MAX(0,NSHeight(_document.bounds)-NSHeight(_scroll.contentView.bounds)))];
    [_scroll reflectScrolledClipView:_scroll.contentView];
}
- (void)simulateOptionAction:(NSString *)action {
    NSArray *rows=[self optionRows];
    for(NSUInteger i=0;i<rows.count&&i<_optionButtons.count;i++){
        if([rows[i][0] isEqualToString:action]&&!_optionButtons[i].hidden){[_optionButtons[i] performClick:nil];return;}
    }
}
- (NSDictionary *)auditOptions {
    NSMutableArray *items=[NSMutableArray new];
    for(NSArray *row in [self optionRows])[items addObject:row[1]];
    NSPasteboard *pb=[NSPasteboard pasteboardWithUniqueName];
    [self copyTo:pb];
    NSString *copy=[pb stringForType:NSPasteboardTypeString]?:@"";
    BOOL same=[copy isEqual:[self ledgerText]];
    [pb releaseGlobally];
    return @{@"items":items,@"copyMatches":@(same),@"copyHasChip":@([copy containsString:PFL(@"芯片")]),@"copyHasBattery":@([copy containsString:PFL(@"电池净功率")])};
}

static NSString *PFBatteryText(double w) {return !isfinite(w)?@"—":w>.004?[NSString stringWithFormat:@"+%@",PFWatts(w)]:PFWatts(w);}
static NSString *PFDifference(double w) {return isfinite(w)?[NSString stringWithFormat:@"%@%@",w>.004?@"+":@"",PFWatts(w)]:@"—";}

// A load derived as input − battery always matches its own input. That zero is
// arithmetic, not a check, so only an independent load reading gets a number.
static NSArray<NSString *> *PFInputDifferenceRow(PFFlow f) {
    if(f.derived)return @[PFL(@"输入采样差额"),@"—",PFL(@"整机负载由输入与电池推算，无法独立核对。")];
    return @[PFL(@"输入采样差额"),PFDifference(f.inputDifference)];
}

- (NSArray<NSArray<NSString *> *> *)rowsForRail:(NSInteger)rail {
    PFFlow f=_flow;NSDictionary *r=_reading,*a=PFAccount(r,f);
    NSString *rated=capacityText(@{@"cap":r[@"rated"]?:NSNull.null});
    NSString *low=PFValue(r,@"low")==1?PFL(@"开启"):PFValue(r,@"low")==0?PFL(@"关闭"):@"—";
    NSString *system=(!isfinite(f.system)?@"—":[NSString stringWithFormat:@"%@%@ W",f.derived?@"≈ ":@"",PFDecimal(f.system,2)]);
    NSMutableArray<NSArray<NSString *> *> *rows=[NSMutableArray new];
    if(rail==PFRailAdapter){
        [rows addObject:@[PFL(@"实际外接总输入"),PFWatts(f.adapter)]];
        if([PFAdapterSources(r) count]){
            for(NSDictionary *port in PFAdapterSources(r)) {
                [rows addObject:@[PFLFormat(@"电源 %@",slotText(port)),adapterState(port,f.adapter)]];
                if([port[@"name"] length])[rows addObject:@[portTitle(port),@""]];
                [rows addObject:@[PFL(@"协商上限"),capacityText(port)]];
            }
            [rows addObject:@[PFL(@"协商上限不相加，不是实际瓦数。"),@""]];
        } else {
            [rows addObject:@[PFL(@"当前协商上限"),rated]];
            [rows addObject:@[PFL(@"系统没有提供可列出的端口明细。"),@""]];
        }
        [rows addObject:PFInputDifferenceRow(f)];
    } else if(rail==PFRailBattery){
        NSString *percent=isfinite(f.percent)?PFPercent(f.percent,0):f.presenceKnown&&!f.hasBattery?PFL(@"无电池"):@"—";
        double temp=PFValue(r,@"temp");NSString *t=isfinite(temp)?[PFDecimal(temp,1) stringByAppendingString:@" °C"]:@"—";
        [rows addObjectsFromArray:@[@[PFL(@"剩余电量"),percent],@[PFL(@"电池净功率"),PFBatteryText(f.battery)],
                                  @[PFL(@"电池温度"),t],@[PFL(@"预计充满"),PFDuration(PFValue(r,@"minutes"))],@[PFL(@"低电量模式"),low],@[PFL(@"+ 表示充电，− 表示放电。"),@""]]];
    } else if(rail==PFRailChip){
        [rows addObject:@[PFL(@"芯片合计"),PFChipWatts(f)]];
        NSString *source=r[@"chipSource"]; if([source isKindOfClass:NSString.class]&&source.length)[rows addObject:@[PFL(source),@""]];
        NSArray *names=@[@"CPU",@"GPU",PFL(@"神经引擎"),PFL(@"内存"),PFL(@"内存控制器")];
        NSArray *keys=@[@"cpu",@"gpu",@"ane",@"dram",@"dcs"];
        for(NSUInteger i=0;i<names.count;i++) {
            double w=PFValue(r,keys[i]);
            [rows addObject:@[names[i],f.chipComplete&&isfinite(w)?[NSString stringWithFormat:@"%@ · %@",PFWatts(w),PFPercentOf(w,f.chip)]:PFWatts(w)]];
        }
        if(!f.chipComplete)[rows addObject:@[PFL(@"读数不全时，「≥」是下限，不是完整功耗。"),@""]];
    } else if(rail==PFRailDisplay||rail==PFRailUSB||rail==PFRailWiFi){
        BOOL display=rail==PFRailDisplay, usb=rail==PFRailUSB;
        double power=display?f.display:usb?f.usb:f.wifi;
        [rows addObjectsFromArray:@[@[PFL(@"实际功率"),PFWatts(power)],@[PFL(@"整机占比"),PFPercentOf(power,f.system)],
           @[display?PFL(@"只包含能读到的内屏背光，不包含外接显示器。"):usb?PFL(@"指 Mac 向外接设备供出的功率，不是 USB-C 适配器的输入。"):PFL(@"指系统提供的无线模块独立功率读数。"),@""]]];
    } else {
        [rows addObjectsFromArray:@[@[PFL(@"整机负载"),system],@[PFL(@"剩余未计量"),isfinite(f.other)?[NSString stringWithFormat:@"%@ · %@",PFWatts(f.other),a[@"residualShare"]]:@"—"],
                                    PFInputDifferenceRow(f),@[a[@"formula"],@""]]];
        if([r[@"source"] isKindOfClass:NSString.class])[rows addObject:@[PFLFormat(@"整机来源 · %@",PFL(r[@"source"])),@""]];
        for(NSDictionary *row in a[@"measured"]){
            NSString *v=row[@"readout"]?:PFWatts(PFValue(row,@"value"));
            [rows addObject:@[row[@"name"],[row[@"share"] isEqual:@"—"]?v:[NSString stringWithFormat:@"%@ · %@",v,row[@"share"]],row[@"source"]?:@""]];
        }
        [rows addObject:@[PFL(@"以下只作估算，不从余量扣除"),@""]];
        for(NSDictionary *row in a[@"estimates"]){
            double w=PFValue(row,@"value");[rows addObject:@[row[@"name"],isfinite(w)?[@"≈ " stringByAppendingString:PFWatts(w)]:@"—",row[@"source"]?:@""]];
        }
        [rows addObject:@[PFL(@"未计量可能来自这些部件或误差"),@""]];
        for(NSString *name in a[@"unknown"])[rows addObject:@[[@"· " stringByAppendingString:name],@""]];
    }
    return rows;
}
- (void)updateInline {
    [_actions setAccessibilityValue:_activeRail==PFOptionsInline?PFL(@"已展开"):PFL(@"未展开")];
    _actionGlyph.contentTintColor=_activeRail==PFOptionsInline?NSColor.controlAccentColor:NSColor.labelColor;
    BOOL options=_activeRail==PFOptionsInline;
    if(!options)for(NSButton *button in _optionButtons){button.hidden=YES;[button setAccessibilityElement:NO];}
    [_actions setAccessibilityExpanded:options];
    _inlineTicker.hidden=options||_activeRail==PFNoInline;
    _inlineSubtitle.hidden=!options;
    if(_activeRail==PFNoInline){
        _detailNatural=0;_inlineAlignment=@[];_document.frame=NSZeroRect;
        [self requestPanelHeight];return;
    }
    NSString *heading=options?PFL(@"更多选项"):_activeRail==PFRailAdapter?PFL(@"外接电源"):_activeRail==PFRailBattery?PFL(@"电池"):
      _activeRail==PFRailChip?PFL(@"芯片分项"):_activeRail==PFRailDisplay?PFL(@"内屏背光"):_activeRail==PFRailUSB?PFL(@"USB 外供"):
      _activeRail==PFRailWiFi?@"Wi-Fi":PFL(@"整机功率明细");
    NSString *image=options?@"ellipsis":_activeRail==PFRailOther?@"list.bullet":railIcon((PFRail)_activeRail);
    _detailIcon.image=[[NSImage imageWithSystemSymbolName:image accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightMedium]];
    [_inlineTitle prepare:heading font:[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]
        color:NSColor.labelColor width:NSWidth(_inlineTitle.frame) align:NSTextAlignmentLeft];
    _inlineValue.stringValue=options?PFL(@"只读"):_activeRail==PFRailAdapter?PFWatts(_flow.adapter):
      _activeRail==PFRailBattery?PFBatteryText(_flow.battery):_activeRail==PFRailChip?PFChipWatts(_flow):
      _activeRail==PFRailDisplay?PFWatts(_flow.display):_activeRail==PFRailUSB?PFWatts(_flow.usb):
      _activeRail==PFRailWiFi?PFWatts(_flow.wifi):PFWatts(_flow.system);
    if(!options){
        [_inlineTicker setNumberContextRevision:_numberContextRevision+_detailNumberSession];
        [_inlineTicker setWatts:_inlineValue.stringValue size:11 dim:NO trailing:YES];
    }
    else { _inlineSubtitle.toolTip=PFL(@"只读 · 不控制充电");
       [_inlineSubtitle prepare:_inlineValue.stringValue font:[NSFont systemFontOfSize:10.2 weight:NSFontWeightMedium]
          color:NSColor.secondaryLabelColor width:NSWidth(_inlineSubtitle.frame) align:NSTextAlignmentRight]; }
    [_scroll setAccessibilityLabel:heading];
    NSArray *rows=options?[self optionRows]:[self rowsForRail:_activeRail];
    while(_rowLabels.count<rows.count){
        PFDetailCell *l=[PFDetailCell new],*v=[PFDetailCell new],*q=[PFDetailCell new];
        [_document addSubview:l];[_document addSubview:v];[_document addSubview:q];
        [_rowLabels addObject:l];[_rowValues addObject:v];[_rowShares addObject:q];
    }
    if(options)while(_optionButtons.count<rows.count){
        NSButton *hot=[NSButton buttonWithTitle:@"" target:self action:@selector(pickOption:)];
        hot.bordered=NO;
        [hot setAccessibilityElement:YES];[hot setAccessibilityRole:NSAccessibilityButtonRole];
        [_document addSubview:hot];[_optionButtons addObject:hot];
    }
    NSClipView *clip=_scroll.contentView;
    CGFloat previousY=NSMinY(clip.bounds),available=0,natural=0;
    // Legacy scrollers reserve horizontal space; overlay scrollers don't.
    // Reflow only if AppKit's native tiling actually changes the clip width.
    for(NSUInteger pass=0;pass<3;pass++){
        CGFloat docW=MAX(1,NSWidth(clip.bounds));
        CGFloat tail=PFDetailPad+(_scroll.scrollerStyle==NSScrollerStyleOverlay?3:0);
        natural=[self layoutDetailRows:rows options:options width:docW trailingInset:tail];
        CGFloat viewport=MIN(MAX(0,_detailCap-PFDetailHeader),natural);
        [self applyInlineHeight:PFDetailHeader+viewport];
        available=NSHeight(clip.bounds);
        _document.frame=NSMakeRect(0,0,docW,MAX(natural,available));
        [_scroll reflectScrolledClipView:clip];
        if(fabs(NSWidth(clip.bounds)-docW)<.1)break;
    }
    _detailNatural=natural;
    CGFloat limit=MAX(0,NSHeight(_document.bounds)-NSHeight(clip.bounds));
    NSPoint target=NSMakePoint(0,MIN(MAX(0,previousY),limit));
    if(fabs(NSMinY(clip.bounds)-target.y)>.1)[clip scrollToPoint:target];
    [_scroll reflectScrolledClipView:clip];
    if(limit>.5&&_revealScroller)[_scroll flashScrollers];
    _revealScroller=NO;
    [self requestPanelHeight];
}
- (CGFloat)layoutDetailRows:(NSArray *)rows options:(BOOL)options width:(CGFloat)docW trailingInset:(CGFloat)tail {
    CGFloat left=PFDetailPad,right=docW-tail;
    CGFloat valueLeft=floor(left+(right-left)*.49), y=2;
    NSMutableArray *stats=[NSMutableArray new], *dividers=[NSMutableArray new];
    BOOL columns=NO;
    for(NSArray *row in rows)if(!options&&[row[1] containsString:@" W · "]&&[row[1] componentsSeparatedByString:@" · "].count==2){columns=YES;break;}
    CGFloat shareWidth=47, shareGap=8, shareX=right-shareWidth;
    for(NSUInteger i=0;i<_rowLabels.count;i++){
        PFDetailCell *l=_rowLabels[i],*v=_rowValues[i],*q=_rowShares[i];
        NSButton *button=i<_optionButtons.count?_optionButtons[i]:nil;
        BOOL visible=i<rows.count;
        l.hidden=!visible;v.hidden=!visible||options;q.hidden=YES;button.hidden=!visible||!options;
        [button setAccessibilityElement:visible&&options];
        if(!visible){
            [v showNumber:@"" separator:_numberDecimal presentation:_numberPresentation identity:@"" rolling:NO];
            [q showNumber:@"" separator:_numberDecimal presentation:_numberPresentation identity:@"" rolling:NO];
            continue;
        }
        NSArray<NSString *> *row=rows[i];
        NSString *title=options?row[1]:row[0],*value=options?@"":row[1],*share=@"";
        if(columns&&[value containsString:@" W · "]&&[value componentsSeparatedByString:@" · "].count==2){
            NSArray *parts=[value componentsSeparatedByString:@" · "];value=parts.firstObject;share=parts.lastObject;
        }
        BOOL valueUsesShareColumn=columns&&([value hasSuffix:@" W"]||[value isEqual:@"—"]);
        BOOL group=!options&&!value.length&&([title isEqualToString:PFL(@"以下只作估算，不从余量扣除")]||[title isEqualToString:PFL(@"未计量可能来自这些部件或误差")]);
        BOOL secondary=!options&&!value.length&&!group;
        BOOL languageControl=options&&[row[0] isEqual:@"language"];
        BOOL languageChoice=options&&[row[0] hasPrefix:@"lang:"];
        BOOL languageSelected=languageChoice&&[[row[0] substringFromIndex:5] isEqual:PFLanguageOverride()];
        BOOL nested=options&&([row[0] hasPrefix:@"demo:"]||languageChoice);
        NSString *mark=languageControl?(_showLanguage?@"⌃":@"⌄"):(languageSelected||(options&&[row[0] isEqual:@"login"]&&_loginItem==PFLoginOn))?@"✓":@"";
        if(mark.length) share=mark;
        NSString *name=nested?[title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]:title;
        if(group||(options&&[row[0] isEqual:@"quit"])){
            [dividers addObject:@(y+2)];y+=9;
        }
        CGFloat x=left+(nested?14:0);
        CGFloat leftWidth=MAX(1,value.length?valueLeft-PFDetailGap-x:right-x-(mark.length?22:0));
        CGFloat rightWidth=MAX(1,(valueUsesShareColumn?shareX-shareGap:right)-valueLeft);
        NSFont *labelFont=[NSFont systemFontOfSize:secondary?10.5:11 weight:secondary?NSFontWeightRegular:group?NSFontWeightSemibold:NSFontWeightMedium];
        BOOL digits=[value rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound||[value isEqual:@"—"];
        NSFont *valueFont=digits?[NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium]:
            [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        CGFloat lH=[l prepare:name font:labelFont color:NSColor.labelColor width:leftWidth align:NSTextAlignmentLeft];
        CGFloat vH=[v prepare:value font:valueFont color:NSColor.labelColor width:rightWidth align:NSTextAlignmentRight];
        CGFloat qH=[q prepare:share font:valueFont color:NSColor.labelColor width:shareWidth align:NSTextAlignmentRight];
        CGFloat h=MAX(options?27:23,MAX(MAX(lH,vH),qH)+6);
        CGFloat textY=y+(options?3:1);
        l.frame=NSMakeRect(x,textY,leftWidth,h-(textY-y));v.frame=NSMakeRect(valueLeft,textY,rightWidth,h-(textY-y));
        q.frame=NSMakeRect(shareX,textY,shareWidth,h-(textY-y));q.hidden=!share.length;q.decorative=options;
        l.decorative=options;l.semanticHeading=group;
        l.toolTip=row.count>2&&[row[2] length]?row[2]:name;v.toolTip=row.count>2&&[row[2] length]?row[2]:value;
        v.hidden=!value.length;
        NSString *context=[NSString stringWithFormat:@"%ld/%ld/%ld:%@:%@",
           (long)_detailNumberSession,(long)_activeRail,(long)_numberContextRevision,title,row.count>2?row[2]:@""];
        // Negotiated capacity is information about the connector, not
        // metered power. Keep its text static even when negotiation changes.
        BOOL metadata=[title isEqual:PFL(@"协商上限")]||[title isEqual:PFL(@"当前协商上限")];
        [v showNumber:(options||metadata)?@"":value separator:_numberDecimal presentation:_numberPresentation identity:context rolling:NO];
        [q showNumber:options?@"":share separator:_numberDecimal presentation:_numberPresentation identity:context rolling:NO];
        if(options){
            button.frame=NSMakeRect(x-4,y,right-x+8,h);button.tag=i;button.title=@"";
            button.toolTip=name;[button setAccessibilityLabel:name];
            [button setAccessibilitySelected:languageSelected];
            [button setAccessibilityExpanded:languageControl?_showLanguage:([row[0] isEqual:@"examples"]&&_showExamples)];
            [button setAccessibilityValue:languageControl?(_showLanguage?PFL(@"已展开"):PFL(@"已收起")):
                languageChoice?(languageSelected?PFL(@"当前语言"):nil):
                [row[0] isEqual:@"login"]?(_loginItem==PFLoginOn?PFL(@"开启"):PFL(@"关闭")):
                [row[0] isEqual:@"examples"]?(_showExamples?PFL(@"已展开"):PFL(@"已收起")):nil];
        }
        [stats addObject:@{@"row":@(i),@"left":[l inkStats],@"right":value.length?[v inkStats]:NSNull.null,
             @"share":share.length?[q inkStats]:NSNull.null,@"fullWidth":@(!value.length),
             @"rowFrame":PFBox(NSMakeRect(left,y,right-left,h)),@"accessibleText":@([l isAccessibilityElement]),
             @"accessibleButton":@(options&&button&&!button.hidden)}];
        y+=h;
    }
    _document.dividers=dividers;_document.trailingInset=tail;_document.needsDisplay=YES;
    _inlineAlignment=stats;
    return y+PFDetailTail;
}
- (NSString *)ledgerText {
    NSArray *sections=@[PFL(@"电源"),PFL(@"电池"),PFL(@"芯片"),PFL(@"整机明细")];
    NSMutableArray *out=[NSMutableArray arrayWithArray:@[PFL(@"PowerSankey · 完整功率明细"),PFModeLabel(_flow.mode),
         _demo?PFL(@"示例／截图回放 · 非实测"):_paused?PFL(@"已暂停 · 上次读数"):PFL(@"本机读数")]];
    for(NSUInteger i=0;i<4;i++){
        [out addObjectsFromArray:@[@"",sections[i]]];
        for(NSArray<NSString *> *r in [self rowsForRail:PFPanelSectionRails[i]]){
            [out addObject:r[1].length?[NSString stringWithFormat:PFL(@"%@：%@%@"),r[0],r[1],r.count>2&&r[2].length?PFLFormat(@"明细补充 %@",r[2]):@""]:r[0]];
        }
    }
    return [out componentsJoinedByString:@"\n"];
}
- (void)copyTo:(NSPasteboard *)pb {
    [pb clearContents];[pb setString:[self ledgerText] forType:NSPasteboardTypeString];
}
- (void)copyLedger:(id)sender {(void)sender;[self copyTo:NSPasteboard.generalPasteboard];}

- (void)setReading:(NSDictionary *)reading demoKey:(NSString *)key paused:(BOOL)paused {
    _reading=reading;_demo=[key copy];_paused=paused;_flow=PFCompute(reading);
    NSInteger presentation=PFPresentationRevision();
    NSString *decimal=PFDecimalSeparator();
    _numberDecimal=decimal;_numberPresentation=presentation;
    [_meter setAccessibilityLabel:PFL(@"电池电量")];
    _actions.toolTip=PFL(@"在功率图下展开选项");[_actions setAccessibilityLabel:PFL(@"更多选项")];
    for(PFNumberView *ticker in _summaryTickers)[ticker setDecimalSeparator:decimal presentationRevision:presentation];
    [_inlineTicker setDecimalSeparator:decimal presentationRevision:presentation];
    [_chart setDecimalSeparator:decimal presentationRevision:presentation];
    PFFlow f=_flow;NSArray *ports=PFAdapterSources(reading);
    _chart.sourceAdapters=ports;
    // Warm-up lasts under half a second and the badge already names it. A note here would
    // only make the panel grow and shrink each time it opens.
    BOOL settling=f.mode==PFStarting||PFValue(reading,@"cachedFrame")==1||PFValue(reading,@"warmingChip")==1;
    NSString *settlingNote=f.mode==PFStarting?PFL(@"正在读取本机电源、芯片和屏幕…"):PFValue(reading,@"cachedFrame")==1?
        PFL(@"短暂显示上次完整读数，正在采样更新。"):PFL(@"正在取第二帧芯片读数；确认后再计算余量。");
    _note.stringValue=_welcome.length?_welcome:settling?@"":
      isfinite(f.inputDifference)&&fabs(f.inputDifference)>=.15?[NSString stringWithFormat:PFL(@"输入与负载相差 %@，不分摊到支路。"),PFWatts(fabs(f.inputDifference))]:
      !isfinite(f.system)&&reading.count?PFL(@"整机读数缺失；有数值的虚线不代表比例。"):
      !f.chipComplete&&isfinite(f.system)?PFL(@"芯片读数不全，余量不计算。"):
      !f.splitBalanced&&isfinite(f.system)?PFL(@"分项读数未对齐，支路宽度仅供参考。"):
      @"";
    _note.toolTip=_note.stringValue;
    NSString *mode=PFCompactModeLabel(f.mode);
    _modeText.stringValue=ports.count>1?PFLFormat(@"%@ · %@ 路电源",mode,PFDecimal(ports.count,0)):mode;
    _badge.stringValue=f.screenshotReplay?PFL(@"原图回放 · 非实测"):key?PFL(@"演示 · 非实测"):paused?PFL(@"已暂停 · 上次读数"):PFValue(reading,@"cachedFrame")==1?PFL(@"上次读数 · 更新中"):PFValue(reading,@"warmingChip")==1?PFL(@"芯片采样中"):f.mode==PFTransition?PFL(@"读数更新中"):reading.count?PFL(@"本机实测"):PFL(@"等待读取");
    _modeText.toolTip=PFModeLabel(f.mode);
    if(_flash)_badge.stringValue=_flash;
    _badge.toolTip=settling?settlingNote:_badge.stringValue;
    [self layoutPanel];
    _meter.readout=f.presenceKnown&&!f.hasBattery?PFL(@"无电池"):!isfinite(f.percent)?@"—":PFPercent(f.percent,0);
    BOOL plugged=PFValue(reading,@"plugged")==1;
    _meter.color=f.screenshotReplay?rgb(16,166,86):(!plugged||f.mode==PFDischarging)?NSColor.systemOrangeColor:
      (f.mode==PFCharging||f.mode==PFHybrid||f.mode==PFFull)?NSColor.systemGreenColor:NSColor.controlAccentColor;
    _meter.percent=f.percent;_meter.limit=f.screenshotReplay?PFValue(reading,@"limit"):NAN;_meter.marker=isfinite(_meter.limit);
    NSString *state=plugged?(f.mode==PFCharging?@"charging":@"plugged"):@"battery";
    if(![_meter.iconState isEqual:state]){
        _meter.iconState=state;
        NSImage *icon=plugged?verticalPlug(f.mode==PFCharging,13):
            [[NSImage imageWithSystemSymbolName:@"battery.75" accessibilityDescription:nil] imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightMedium]];
        if(icon) _meter.statusImage=[NSImage imageWithSize:icon.size flipped:NO drawingHandler:^BOOL(NSRect r){
            [icon drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
            [[NSColor.labelColor colorWithAlphaComponent:.72] setFill];NSRectFillUsingOperation(r,NSCompositingOperationSourceAtop);
            return YES;
        }];
    }
    [_meter setNeedsDisplay:YES];
    BOOL readingFresh=!paused&&PFValue(reading,@"cachedFrame")!=1;
    BOOL settled=f.mode!=PFStarting&&f.mode!=PFTransition&&f.mode!=PFStateUnknown&&f.mode!=PFChargePending;
    BOOL eligible=readingFresh&&settled&&!f.screenshotReplay&&isfinite(f.system)&&f.system>.009;
    _readoutsRolling=readingFresh&&settled&&!f.screenshotReplay&&PFValue(reading,@"warmingChip")!=1;
    [_chart setNumericRollingAllowed:_readoutsRolling];
    NSMutableArray *sourceContext=[NSMutableArray new];
    for(NSDictionary *port in ports)
        [sourceContext addObject:@[port[@"slot"]?:NSNull.null,port[@"name"]?:@"",port[@"state"]?:@""]];
    NSArray *newContext=@[PFModeKey(f.mode),sourceContext,@(_readoutsRolling),key?:@""];
    if(![_numberContext isEqual:newContext]){
        _numberContextRevision++;
        _numberContext=[newContext copy];
    }
    // Preserve each existing live field through an unrelated optional outlet
    // change. The balance carries its own route revision independently.
    [_chart setNumberContextRevision:_numberContextRevision];
    [_chart updateOptionalRails:reading flow:f demo:key fresh:readingFresh];
    [_chart update:f expanded:_expanded liveGeometry:isfinite(PFValue(reading,@"stamp")) fresh:readingFresh pulse:eligible];
    for(PFNumberView *ticker in _summaryTickers)[ticker setNumberContextRevision:_numberContextRevision];
    // Digits roll only inside the diagram; every other readout switches directly.
    for(PFNumberView *ticker in _summaryTickers)[ticker setRollingAllowed:NO];
    [_inlineTicker setRollingAllowed:NO];
    [_meter applyNumberFormat:decimal presentation:presentation context:_numberContextRevision rolling:NO];
    NSArray *titles=@[ports.count>1?PFL(@"外接合计"):PFL(@"外接输入"),PFL(@"摘要 · 电池净功率"),PFL(@"未计量余量")];
    for(NSUInteger i=0;i<3;i++){
        [_headings[i] prepare:titles[i] font:[NSFont systemFontOfSize:10 weight:NSFontWeightMedium]
          color:NSColor.labelColor width:NSWidth(_headings[i].frame) align:NSTextAlignmentCenter];
    }
    _values[0].stringValue=PFWatts(f.adapter);
    _values[1].stringValue=PFBatteryText(f.battery);_values[1].toolTip=PFL(@"+ 充电，− 放电");
    _values[2].stringValue=PFWatts(f.other);
    for(NSUInteger j=0;j<2;j++)[_summaryTickers[j] setWatts:_values[j].stringValue size:11.2 dim:NO trailing:NO];
    [_summaryTickers[2] setWatts:@"—" size:11.2 dim:NO trailing:NO];
    [_summaryTickers[2] setBalanceWatts:_values[2].stringValue routeRevision:_chart.balanceRouteRevision
                              animated:NO];
    [_summary setAccessibilityLabel:[NSString stringWithFormat:PFL(@"外接输入 %@，电池净功率 %@，未计量余量 %@"),_values[0].stringValue,_values[1].stringValue,_values[2].stringValue]];
    [self updateInline];
}
- (NSDictionary *)animationProbe {
    NSMutableDictionary *report=[[_chart animationProbe] mutableCopy];
    report[@"balanceFooter"]=[_summaryTickers[2] balanceProbe];
    report[@"balanceFooterBox"]=PFBox([self convertRect:_summaryTickers[2].bounds fromView:_summaryTickers[2]]);
    return report;
}
- (void)setPulseDisplayed:(BOOL)displayed {[_chart setPulseDisplayed:displayed];}
- (NSDictionary *)pulseProbe {return [_chart pulseProbe];}
- (NSDictionary *)diagnostic {
    NSMutableArray *controls=[NSMutableArray new];
    for(NSView *v in self.subviews) if([v isKindOfClass:NSButton.class]&&NSMinY(v.frame)<NSMinY(_chart.frame)) [controls addObject:@(NSMinY(v.frame))];
    NSInteger i=_activeRail;
    NSArray *contents=i==PFOptionsInline?[self optionRows]:i>=0?[self rowsForRail:i]:@[];
    NSMutableArray *optionAX=[NSMutableArray new];
    if(i==PFOptionsInline)for(NSUInteger j=0;j<contents.count&&j<_optionButtons.count;j++){
        NSButton *b=_optionButtons[j];
        [optionAX addObject:@{@"key":contents[j][0],@"label":b.accessibilityLabel?:@"",
                              @"role":b.accessibilityRole?:@"",@"value":b.accessibilityValue?:@"",
                              @"expanded":@(b.isAccessibilityExpanded),@"selected":@(b.isAccessibilitySelected),
                              @"box":PFBox(b.frame)}];
    }
    NSUInteger exposed=0;
    for(NSButton *b in _optionButtons)if(b.isAccessibilityElement&&!b.hidden)exposed++;
    return @{@"optionsExposedAX":@(exposed),@"locale":PFLanguage(),@"languageOverride":PFLanguageOverride(),@"decimalSeparator":PFDecimalSeparator(),
       @"choiceRows":i==PFOptionsInline?contents:@[],@"optionAX":optionAX,@"optionsBox":PFBox(_actions.frame),
       @"modeAX":_modeText.toolTip?:@"",@"meterAX":_meter.accessibilityLabel?:@"",
       @"summaryLabels":@[_headings[0].inkStats[@"text"]?:@"",_headings[1].inkStats[@"text"]?:@"",_headings[2].inkStats[@"text"]?:@""],
       @"mode":PFModeKey(_flow.mode),@"title":_modeText.stringValue,@"power":PFWatts(_flow.system),
       @"adapter":PFWatts(_flow.adapter),@"battery":PFWatts(_flow.battery),@"display":PFWatts(_flow.display),
       @"charge":_flow.showsCharge?PFWatts(isfinite(_flow.battery)?_flow.charge:NAN):PFL(@"无支路"),
       @"readMode":_badge.stringValue,@"percent":_meter.readout,@"meterAlignment":[_meter alignmentMetrics],@"detailAlignment":_inlineAlignment?:@[],
       @"detailViewport":PFBox(_scroll.frame),@"detailClip":PFBox(_scroll.contentView.bounds),
       @"detailDocument":PFBox(_document.bounds),@"detailDocumentNatural":@(_detailNatural),
       @"detailScrollMax":@(MAX(0,NSHeight(_document.bounds)-NSHeight(_scroll.contentView.bounds))),
       @"detailTopTolerance":@(fabs(NSMinY(_scroll.contentView.bounds))),
       @"detailLastRowVisible":@(!_inlineAlignment.count||NSMaxY(_scroll.contentView.bounds)+.01>=
          [_inlineAlignment.lastObject[@"rowFrame"][1] doubleValue]+[_inlineAlignment.lastObject[@"rowFrame"][3] doubleValue]),
       @"detailHasHint":@NO,@"detailClipRounded":@(_inlineTitle.superview.layer.masksToBounds),
       @"detailScrollerRole":_scroll.accessibilityRole?:@"",
       @"detailOrigin":PFBox(_inlineCard.frame),@"detailTitleAlignment":[_inlineTitle inkStats],@"notes":_note.stringValue,
       @"thermal":(isfinite(PFValue(_reading,@"temp"))?[PFDecimal(PFValue(_reading,@"temp"),1) stringByAppendingString:@" °C"]:@"—"),
       @"timeToFull":PFDuration(PFValue(_reading,@"minutes")),@"externalInputs":PFAdapterSources(_reading),
       @"width":@(NSWidth(self.bounds)),@"height":@(_requestedHeight),@"pulse":[self pulseProbe],@"graphOrigin":@[@(NSMinX(_chart.frame)),@(NSMinY(_chart.frame))],
       @"summaryCorner":@(PFSpecRadius),
       @"headerControls":controls,@"topButtonCount":@(controls.count),@"meterInteractive":@([_meter isKindOfClass:NSControl.class]),
       @"optionsBelowChart":@(NSMinY(_actions.frame)>NSMaxY(_chart.frame)),@"modeTextFits":@([_modeText.stringValue sizeWithAttributes:@{NSFontAttributeName:_modeText.font}].width<=NSWidth(_modeText.frame)),
       @"chartVisible":@(!_chart.hidden),@"oneInline":@(i!=PFNoInline),@"inlineRail":i==PFOptionsInline?@"选项":i<0?@"none":railName((PFRail)i,_flow.hasBattery),
       @"inlineBelowChart":@(i==PFNoInline||NSMinY(_inlineCard.frame)>NSMaxY(_chart.frame)),
       @"inlineRows":contents,@"geometry":[_chart geometry],
       @"centerReadout":PFCenterWatts(_flow.system),@"screenshotReplay":@(_flow.screenshot),
       @"routes":[_chart routes],@"bandWidths":[_chart bandWidths],
       @"nativeGlass":@(_chart.nativeGlassCount),@"glassBands":@(_chart.glassBandCount),
       @"interactiveGlass":@(_chart.interactiveGlassCount),@"expanded":@(_expanded),@"usb":PFWatts(_flow.usb),
       @"account":PFAccount(_reading,_flow),@"chipReadout":PFChipWatts(_flow),@"ledgerText":[self ledgerText],
       @"showingLedger":@(i==PFRailOther),@"showingInputs":@(i==PFRailAdapter)};
}
@end
