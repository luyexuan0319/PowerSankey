#import "StatusGlyph.h"

static const CGFloat Canvas=18.0;

NSImage *PFStatusBarGlyph(void) {
    NSImage *image=[NSImage imageWithSize:NSMakeSize(Canvas,Canvas) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        if(NSIsEmptyRect(rect))return NO;
        [NSGraphicsContext saveGraphicsState];
        NSAffineTransform *fit=[NSAffineTransform transform];
        [fit translateXBy:NSMinX(rect) yBy:NSMinY(rect)];
        [fit scaleXBy:NSWidth(rect)/Canvas yBy:NSHeight(rect)/Canvas];
        [fit concat];

        // The system draws a template from its alpha. No background tile,
        // appearance detection, external asset, or alternate desktop icon.
        [NSColor.blackColor setStroke];
        [NSColor.blackColor setFill];
        NSBezierPath *outline=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1.85,1.85,14.30,14.30)
            xRadius:2.35 yRadius:2.35];
        outline.lineWidth=1.30;
        [outline stroke];

        // Retain the branded two inputs and three outputs, but drop the
        // tiny terminal boxes and keep the branch clear all the way to 1x.
        NSBezierPath *ribbons=[NSBezierPath bezierPath];
        ribbons.lineWidth=1.28;
        ribbons.lineCapStyle=NSLineCapStyleRound;
        for(NSNumber *end in @[@6.25,@11.75]){
            CGFloat y=end.doubleValue;
            [ribbons moveToPoint:NSMakePoint(4.3,y)];
            [ribbons curveToPoint:NSMakePoint(7.94,9.0)
                controlPoint1:NSMakePoint(6.14,y) controlPoint2:NSMakePoint(6.25,9.0)];
        }
        for(NSNumber *end in @[@5.95,@12.05]){
            CGFloat y=end.doubleValue;
            [ribbons moveToPoint:NSMakePoint(10.06,9.0)];
            [ribbons curveToPoint:NSMakePoint(13.70,y)
                controlPoint1:NSMakePoint(11.86,9.0) controlPoint2:NSMakePoint(11.91,y)];
        }
        [ribbons moveToPoint:NSMakePoint(10.06,9.0)];
        [ribbons lineToPoint:NSMakePoint(13.70,9.0)];
        [ribbons stroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(7.63,6.95,2.74,4.10)
            xRadius:.66 yRadius:.66] fill];
        [NSGraphicsContext restoreGraphicsState];
        return YES;
    }];
    image.template=YES;
    return image;
}
