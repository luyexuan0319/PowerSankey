#import "../Sources/GlassPanel.h"
#import <assert.h>
#import <math.h>

static NSDictionary *route(NSDictionary *g,NSString *k){
    for(NSDictionary *r in g[@"ribbons"])if([r[@"key"] isEqual:k])return r;
    return nil;
}
static void optional(NSDictionary *g,BOOL usb,BOOL wifi){
    assert((route(g,@"Mac→USB")!=nil)==usb);
    assert((route(g,@"Mac→Wi-Fi")!=nil)==wifi);
}
static NSDictionary *feed(PFPanel *p,NSDictionary *o,NSString *key){
    NSMutableDictionary *r=[PFDemos()[@"idle"] mutableCopy];
    [r addEntriesFromDictionary:o];
    [p setReading:r demoKey:key];
    return p.diagnostic[@"geometry"];
}
void PFTestOutputVisibility(void){
  for(NSNumber *wide in @[@340,@290]){@autoreleasepool{
    PFPanel *p=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,wide.doubleValue,420)];
    NSDictionary *g=feed(p,@{@"stamp":@1,@"adapter":@19,@"system":@19,@"display":@.2,@"usb":@.96,@"wifi":@.94},nil);
    assert([route(g,@"Mac→内屏")[@"label"] isEqual:PFRibbonWatts(.2)]);
    assert([route(g,@"Mac→USB")[@"label"] isEqual:PFRibbonWatts(.96)]);
    assert(![route(g,@"Mac→内屏")[@"dotted"] boolValue]&&[route(g,@"Mac→内屏")[@"width"] doubleValue]>0);
    optional(g,YES,NO);
    NSArray *mac=g[@"nodes"][@"Mac"][@"box"],*ac=g[@"nodes"][@"适配器"][@"box"];
    g=feed(p,@{@"stamp":@2,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@.96,@"wifi":@.99},nil);
    optional(g,YES,NO); // 4.80% held, but Wi-Fi at 4.95% cannot rise
    assert([g[@"nodes"][@"Mac"][@"box"] isEqual:mac]&&[g[@"nodes"][@"适配器"][@"box"] isEqual:ac]);
    g=feed(p,@{@"stamp":@3,@"adapter":@20,@"system":@20,@"display":@0,@"usb":@.60,@"wifi":@1.0},nil);
    optional(g,YES,YES); // exact 3.0% holds, exact 5.0% appears
    assert(g[@"nodes"][@"内屏"]&&[g[@"nodes"][@"内屏"][@"readout"] isEqual:PFCenterWatts(0)]&&!route(g,@"Mac→内屏"));
    g=feed(p,@{@"stamp":@4,@"adapter":@20,@"system":@20,@"display":NSNull.null,@"usb":@.599,@"wifi":@.86},nil);
    optional(g,NO,YES);
    assert(g[@"nodes"][@"内屏"]&&[g[@"nodes"][@"内屏"][@"readout"] isEqual:@"—"]&&!route(g,@"Mac→内屏"));
    g=feed(p,@{@"stamp":@4,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@1.12,@"wifi":@.68},nil);
    optional(g,NO,YES); // relayout is not a new telemetry stamp
    g=feed(p,@{@"stamp":@5,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@1.10,@"wifi":@.45,@"cachedFrame":@1},nil);
    optional(g,NO,YES); // cache cannot alter either latch
    g=feed(p,@{@"stamp":@6,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@.82,@"wifi":@.45},nil);
    optional(g,NO,NO); // First fresh reading after cache drops Wi-Fi below 3%.
    g=feed(p,@{@"stamp":@7,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@.82,@"wifi":@.82},nil);
    optional(g,NO,NO); // Both stay below the 5% threshold to reappear.
    assert([p.diagnostic[@"display"] isEqual:PFWatts(.2)]);
    assert([p.diagnostic[@"ledgerText"] containsString:PFWatts(.82)]); // still included in sum/account
    assert([route(g,@"Mac→剩余未计量")[@"label"] isEqual:PFRibbonWatts(13.98)]);
    g=feed(p,@{@"stamp":@7.5,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@.82,@"wifi":@1.0},nil);
    optional(g,NO,YES); // Restore Wi-Fi at 5% before testing missing totals.
    g=feed(p,@{@"stamp":@8,@"system":NSNull.null,@"display":@.2,@"usb":@.82,@"wifi":@.82},nil);
    optional(g,YES,YES);
    for(NSString *key in @[@"Mac→USB",@"Mac→Wi-Fi",@"Mac→内屏"])
        assert([route(g,key)[@"dotted"] boolValue]&&![route(g,key)[@"pulseEligible"] boolValue]);
    g=feed(p,@{@"stamp":@9,@"adapter":@0,@"system":@0,@"display":@.2,@"usb":@.82,@"wifi":@.82,@"chip":@0},nil);
    optional(g,YES,YES);
    assert([route(g,@"Mac→USB")[@"dotted"] boolValue]&&[route(g,@"Mac→USB")[@"label"] isEqual:PFRibbonWatts(.82)]);
    g=feed(p,@{@"stamp":@10,@"adapter":@20,@"system":@20,@"display":@.2,@"usb":@.82,@"wifi":@.82},nil);
    optional(g,NO,YES);
    NSDictionary *charge=@{@"stamp":@11,@"adapter":@100,@"battery":@80,@"charging":@YES,@"system":@20,@"display":@.2,@"usb":@1.0,@"wifi":@.59};
    g=feed(p,charge,nil);
    optional(g,YES,NO);
    assert([route(g,@"适配器→电池")[@"label"] isEqual:PFRibbonWatts(80)]); // actual charge, not divisor
    g=feed(p,@{@"stamp":@12,@"adapter":@0,@"plugged":@NO,@"battery":@(-20),@"system":@20,@"usb":@.82,@"wifi":@.82},nil);
    optional(g,NO,NO); // real supply change cannot carry latch at 4.1%
    g=feed(p,@{@"stamp":@13,@"adapter":@20,@"system":@20,@"usb":@1.05,@"wifi":@.82},@"demo-a");
    optional(g,YES,NO);
    g=feed(p,@{@"stamp":@14,@"adapter":@20,@"system":@20,@"usb":@.82,@"wifi":@1.05},@"demo-b");
    optional(g,NO,YES);
    g=feed(p,@{@"stamp":@15,@"adapter":@20,@"system":@20,@"usb":@.82,@"wifi":@.82},nil);
    optional(g,NO,NO); // no live/demo latch crossover
    g=feed(p,@{@"stamp":@16,@"adapter":@100,@"system":@100,@"usb":@6,@"wifi":@6},nil);
    optional(g,YES,YES);
    g=feed(p,@{@"stamp":@17,@"adapter":@100,@"system":NSNull.null,@"usb":@0,@"wifi":@4},nil);
    optional(g,NO,YES);
    g=feed(p,@{@"stamp":@18,@"adapter":@100,@"system":@100,@"usb":@4,@"wifi":@4},nil);
    optional(g,NO,YES);
    g=feed(p,@{@"stamp":@19,@"adapter":@100,@"system":@100,@"usb":@6,@"wifi":@6},nil);
    optional(g,YES,YES);
    g=feed(p,@{@"stamp":@20,@"adapter":@100,@"system":NSNull.null,@"usb":@6,@"wifi":NSNull.null},nil);
    optional(g,YES,NO);
    g=feed(p,@{@"stamp":@21,@"adapter":@100,@"system":@100,@"usb":@4,@"wifi":@4},nil);
    optional(g,YES,NO);
    // Same 100 W input and 40 W system load; only the optional Wi-Fi rail
    // differs. Existing positive rails, left inlet and charge cards stay put
    // in power space, while the 5-row column gets less decorative padding.
    NSDictionary *four=feed(p,@{@"stamp":@22,@"adapter":@100,@"battery":@60,@"charging":@YES,
        @"system":@40,@"chip":@27,@"display":@4,@"usb":@2.0,@"wifi":@.79},nil);
    NSDictionary *five=feed(p,@{@"stamp":@23,@"adapter":@100,@"battery":@60,@"charging":@YES,
        @"system":@40,@"chip":@27,@"display":@4,@"usb":@2.0,@"wifi":@2.0},nil);
    optional(four,YES,NO);optional(five,YES,YES);
    for(NSString *k in @[@"适配器",@"Mac",@"充电"])assert([four[@"nodes"][k][@"box"] isEqual:five[@"nodes"][k][@"box"]]);
    for(NSString *k in @[@"适配器→Mac",@"适配器→电池",@"Mac→芯片",@"Mac→内屏",@"Mac→USB"]){
       assert([route(four,k)[@"width"] isEqual:route(five,k)[@"width"]]);
    }
    NSArray *fourChip=four[@"nodes"][@"芯片"][@"box"],*fiveChip=five[@"nodes"][@"芯片"][@"box"];
    NSArray *fourScreen=four[@"nodes"][@"内屏"][@"box"],*fiveScreen=five[@"nodes"][@"内屏"][@"box"];
    double fourGap=[fourScreen[1] doubleValue]-[fourChip[1] doubleValue]-[fourChip[3] doubleValue];
    double fiveGap=[fiveScreen[1] doubleValue]-[fiveChip[1] doubleValue]-[fiveChip[3] doubleValue];
    assert(fabs(fiveGap-6.923)<.02&&fourGap>fiveGap);
    NSArray *tail=five[@"nodes"][@"剩余未计量"][@"box"];
    assert(fabs([tail[1] doubleValue]+[tail[3] doubleValue]-[fiveChip[1] doubleValue]-95.99)<.03);
    assert(fabs([route(five,@"Mac→内屏")[@"y2"] doubleValue]-[fiveScreen[1] doubleValue]-[fiveScreen[3] doubleValue]/2)<1e-7);
  }}
  puts("Output visibility: thresholds/cache, charging divisor, static screen, uncertain totals, and same-power 4↔5 row density passed");
}
