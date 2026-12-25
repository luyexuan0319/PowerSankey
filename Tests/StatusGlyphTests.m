#import "../Sources/StatusGlyph.h"
#include <assert.h>

static NSBitmapImageRep *mask(NSImage *image, NSInteger scale) {
    NSInteger n=18*scale;
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4
        hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    assert(bitmap);
    NSGraphicsContext *target=[NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:target];
    [NSColor.clearColor setFill];NSRectFillUsingOperation(NSMakeRect(0,0,n,n),NSCompositingOperationCopy);
    [image drawInRect:NSMakeRect(0,0,n,n) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
        fraction:1 respectFlipped:YES hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    return bitmap;
}

static NSImage *raster(NSBitmapImageRep *rep) {
    NSImage *im=[[NSImage alloc] initWithSize:rep.size];
    [im addRepresentation:rep];return im;
}
static CGFloat opacity(NSBitmapImageRep *bm,NSInteger x,NSInteger y) {
    return [bm colorAtX:x y:y].alphaComponent;
}
static NSInteger separateLanes(NSBitmapImageRep *bm,NSInteger sampleX,NSInteger scale) {
    NSInteger lanes=0;BOOL prior=NO;
    for(NSInteger y=4*scale;y<14*scale;y++){
        BOOL inside=opacity(bm,sampleX,y)>.43;
        if(inside&&!prior)lanes++;
        prior=inside;
    }
    return lanes;
}
static void printBounds(NSBitmapImageRep *bm, NSInteger scale) {
    NSInteger n=18*scale,minX=n,minY=n,maxX=-1,maxY=-1,dense=0;
    for(NSInteger y=0;y<n;y++)for(NSInteger x=0;x<n;x++){
        if(opacity(bm,x,y)>.42){
            minX=MIN(x,minX);maxX=MAX(x,maxX);minY=MIN(y,minY);maxY=MAX(y,maxY);dense++;
        }
    }
    NSInteger w=maxX-minX+1,h=maxY-minY+1;
    NSInteger left=separateLanes(bm,4*scale,scale),right=separateLanes(bm,13*scale,scale);
    printf("%ldx: canvas=%ldpx, ink=%ld x %ldpx, branches=%ld in / %ld out, alpha occupancy=%.1f%%\n",
        (long)scale,(long)n,(long)w,(long)h,(long)left,(long)right,100.0*dense/(n*n));
    assert(minX>=1&&minY>=1&&w==h&&w>=14*scale&&w<=16*scale);
    assert(opacity(bm,0,0)==0&&opacity(bm,3*scale,9*scale)<.2);
    assert(left==2&&right==3);
    assert(dense<n*n*.53);
}

static void type(NSString *s,CGFloat x,CGFloat y,CGFloat size,NSFontWeight weight,NSColor *color) {
    [s drawAtPoint:NSMakePoint(x,y) withAttributes:@{
        NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],NSForegroundColorAttributeName:color}];
}
static void preview(NSString *path, NSBitmapImageRep *one, NSBitmapImageRep *two) {
    // Both strips derive from the exact AppKit source, not a menu bar capture.
    // Actual pixels in the left columns; nearest-neighbour enlargement at right.
    NSBitmapImageRep *sheet=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:940 pixelsHigh:430
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *target=[NSGraphicsContext graphicsContextWithBitmapImageRep:sheet];
    [NSGraphicsContext saveGraphicsState];[NSGraphicsContext setCurrentContext:target];
    NSColor *paper=[NSColor colorWithCalibratedRed:.10 green:.11 blue:.13 alpha:1];
    [paper setFill];NSRectFill(NSMakeRect(0,0,940,430));
    type(@"PowerSankey · 方形菜单栏图标",26,372,25,NSFontWeightSemibold,NSColor.whiteColor);
    type(@"18 pt 模板 · 两入三出 · 浅深配色预览（非菜单栏截图）",27,344,14,NSFontWeightRegular,
        [NSColor colorWithWhite:.78 alpha:1]);
    type(@"浅色",30,300,13,NSFontWeightSemibold,NSColor.whiteColor);
    type(@"深色",30,156,13,NSFontWeightSemibold,NSColor.whiteColor);
    for(NSInteger i=0;i<2;i++){
        CGFloat y=i?47:191;
        NSColor *bg=i?[NSColor colorWithWhite:.12 alpha:1]:[NSColor colorWithWhite:.94 alpha:1];
        NSColor *ink=i?[NSColor colorWithWhite:.94 alpha:1]:[NSColor colorWithWhite:.12 alpha:1];
        [bg setFill];[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(28,y,884,103) xRadius:12 yRadius:12] fill];
        NSBitmapImageRep *sizes[2]={one,two};
        for(NSInteger d=0;d<2;d++){
            CGFloat side=18*(d+1),left=58+d*150;
            NSRect placement=NSMakeRect(left,y+(103-side)*.5,side,side);
            // Tint the mask with the simulated native foreground, using its
            // own isolated bitmap instead of deriving a second geometry.
            NSBitmapImageRep *tintRep=[[NSBitmapImageRep alloc]
                initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)side pixelsHigh:(NSInteger)side bitsPerSample:8
                samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace
                bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:0 bitsPerPixel:0];
            unsigned char channel=i?240:31;
            for(NSInteger a=0;a<(NSInteger)side;a++)for(NSInteger b=0;b<(NSInteger)side;b++){
                unsigned char *pixel=tintRep.bitmapData+b*tintRep.bytesPerRow+4*a;
                pixel[0]=channel;pixel[1]=channel;pixel[2]=channel;
                pixel[3]=(unsigned char)lround(255*opacity(sizes[d],a,b));
            }
            // Replace the preview base beneath the tinted glyph.
            [bg setFill];NSRectFill(placement);
            NSImage *tinted=raster(tintRep);
            [tinted drawInRect:placement fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
            type(d?@"Retina 2× / 36 px":@"标准 1× / 18 px",left+side+8,y+45,11,NSFontWeightMedium,ink);
            if(d==1){
                NSGraphicsContext.currentContext.imageInterpolation=NSImageInterpolationNone;
                [tinted drawInRect:NSMakeRect(412,y+3,96,96) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
                NSGraphicsContext.currentContext.imageInterpolation=NSImageInterpolationDefault;
                type(@"放大检查轮廓和间隙",526,y+45,13,NSFontWeightMedium,ink);
            }
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    assert([[sheet representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES]);
}
int main(int argc,const char **argv) { @autoreleasepool {
    NSImage *icon=PFStatusBarGlyph();
    assert(icon.isTemplate&&NSEqualSizes(icon.size,NSMakeSize(18,18)));
    NSBitmapImageRep *one=mask(icon,1),*two=mask(icon,2);
    printBounds(one,1);printBounds(two,2);
    if(argc>1)preview(@(argv[1]),one,two);
    return 0;
} }
