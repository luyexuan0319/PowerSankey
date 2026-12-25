#import "../Sources/GlassPanel.h"
#import <assert.h>
#import <math.h>

// These checks enter through PFPanel's live renderer, not a duplicate geometry
// formula. A separate set of synthetic inputs traverses changing wattages in
// the same panel, including pause/cache, standby, and a change of topology.
static NSArray *box(NSDictionary *g,NSString *k){
    NSArray *b=g[@"nodes"][k][@"box"];assert(b.count==4);return b;
}
static NSDictionary *ribbon(NSDictionary *g,NSString *key){
    for(NSDictionary *r in g[@"ribbons"])if([r[@"key"] isEqual:key])return r;
    return nil;
}
static void near(double a,double b){if(fabs(a-b)>1e-5){fprintf(stderr,"%g != %g\n",a,b);abort();}}
static NSDictionary *render(PFPanel *p,NSString *key,NSDictionary *values,BOOL paused){
    NSMutableDictionary *r=[PFDemos()[key] mutableCopy];[r addEntriesFromDictionary:values];
    r[@"stamp"]=@(NSProcessInfo.processInfo.systemUptime);
    [p setReading:r demoKey:nil paused:paused];return p.diagnostic;
}
static void chkCharge(PFPanel *p,BOOL full,double sys,double charge){
    NSDictionary *g=render(p,@"charging",@{@"adapter":@(sys+charge),@"system":@(sys),@"battery":@(charge),
        @"chip":@(sys*.4),@"display":@0},NO)[@"geometry"];
    NSArray *ac=box(g,@"适配器"), *mac=box(g,@"Mac"), *cell=box(g,@"充电");
    near([ac[3] doubleValue],full?90:54);near([mac[3] doubleValue]+[cell[3] doubleValue],[ac[3] doubleValue]);
    assert([mac[3] doubleValue]>=(full?36:34)&&[cell[3] doubleValue]>=(full?16:14));
    assert(!g[@"nodes"][@"电池"]);
    NSDictionary *a=ribbon(g,@"适配器→Mac"),*b=ribbon(g,@"适配器→电池");
    assert(a&&b&&[a[@"fixedInletCollar"] isEqual:b[@"fixedInletCollar"]]);
    near([a[@"fixedInletCollar"][1] doubleValue]-[a[@"fixedInletCollar"][0] doubleValue],[ac[3] doubleValue]);
    near([a[@"width"] doubleValue]/[b[@"width"] doubleValue],sys/charge);
}
void PFTestFixedPowerLayout(void){
 for(NSNumber *width in @[@340,@290]) for(NSNumber *expanded in @[@YES,@NO]){
    @autoreleasepool{
    PFPanel *p=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,width.doubleValue,420)];
    BOOL wide=expanded.boolValue;p.expanded=wide;double H=wide?90:54;
    for(NSString *state in @[@"idle",@"full",@"battery",@"acOnly",@"dualAdapter",@"dualUnresolved"]){
        NSArray *fixedInput=nil,*fixedMac=nil;
        for(NSNumber *watts in @[@1.2,@18,@2,@90,@240,@22,@1.2]){
            double w=watts.doubleValue; BOOL batt=[state isEqual:@"battery"];
            NSDictionary *v=@{@"adapter":@(batt?0:w),@"system":watts,@"battery":@(batt?-w:0),
               @"chip":@(w*.45),@"display":@(w*.2),@"usb":@(w*.15),@"wifi":@(w*.012)};
            for(int k=0;k<2;k++){BOOL paused=k==1;NSMutableDictionary *vv=[v mutableCopy];
              if(paused)vv[@"cachedFrame"]=@1;
              NSDictionary *d=render(p,state,vv,paused),*g=d[@"geometry"];
              NSString *input=batt?@"电池":[state isEqual:@"acOnly"]?@"交流电源":@"适配器";
              NSArray *a=box(g,input),*m=box(g,@"Mac");
              near([a[3] doubleValue],H);near([m[3] doubleValue],H);
              if(fixedMac){assert([m isEqual:fixedMac]&&[a isEqual:fixedInput]);}else{fixedMac=m;fixedInput=a;}
              assert(!g[@"nodes"][@"充电"]&&[d[@"centerReadout"] isEqual:PFCenterWatts(w)]);
              NSDictionary *r=ribbon(g,batt?@"电池→Mac":@"适配器→Mac");assert(r&&![r[@"dotted"] boolValue]);
              if([state isEqual:@"dualUnresolved"]||paused)assert(![r[@"pulseEligible"] boolValue]);
              // Three visible subrails may be added/removed without moving the primary ports.
              if(wide){NSDictionary *chip=ribbon(g,@"Mac→芯片");assert(chip);
                if(w>=2)near([chip[@"width"] doubleValue]/[r[@"width"] doubleValue],.45);}
            }
        }
    }
    NSArray *center=nil;double oldBattery=-1;
    for(NSArray *pair in @[@[@30,@10],@[@60,@20],@[@10,@30],@[@80,@.14],@[@.14,@80]]){
        double adapter=[pair[0] doubleValue],bat=[pair[1] doubleValue],w=adapter+bat;
        NSDictionary *g=render(p,@"hybrid",@{@"adapter":@(adapter),@"system":@(w),@"battery":@(-bat),
              @"chip":@(w*.3),@"display":@0,@"usb":@0,@"wifi":@0},NO)[@"geometry"];
        NSArray *a=box(g,@"适配器"),*b=box(g,@"电池"),*m=box(g,@"Mac");
        near([a[3] doubleValue]+[b[3] doubleValue],H);near([m[3] doubleValue],H);
        if(center)assert([m isEqual:center]);else center=m;
        double inputGap=[a[1] doubleValue]-([b[1] doubleValue]+[b[3] doubleValue]);
        if(wide)assert(inputGap>=7-1e-6&&inputGap<=26+1e-6);
        else near(inputGap,5);
        assert([a[3] doubleValue]>=(wide?16:14)&&[b[3] doubleValue]>=(wide?16:14));
        if(adapter==30)oldBattery=[b[3] doubleValue];
        if(adapter==60)near(oldBattery,[b[3] doubleValue]);
        if(adapter==10)assert([b[3] doubleValue]>oldBattery);
        NSDictionary *ai=ribbon(g,@"适配器→Mac"),*bi=ribbon(g,@"电池→Mac");
        double aw=[ai[@"width"] doubleValue],bw=[bi[@"width"] doubleValue];
        assert(aw>0&&bw>0&&aw<=[a[3] doubleValue]+.01&&bw<=[b[3] doubleValue]+.01);
        if(aw>1.01&&bw>1.01)near(aw/bw,adapter/bat);
    }
    NSDictionary *g=render(p,@"chargePending",@{},NO)[@"geometry"];
    assert([ribbon(g,@"输入待确认")[@"dotted"] boolValue]);
    assert([ribbon(g,@"适配器→电池（功率待定）")[@"dotted"] boolValue]);
    assert(!ribbon(g,@"适配器→Mac")&&!ribbon(g,@"适配器→电池"));
    near([box(g,@"Mac")[3] doubleValue]+[box(g,@"充电")[3] doubleValue],H);
    g=render(p,@"adapterUnknown",@{},NO)[@"geometry"];
    assert([ribbon(g,@"输入待确认")[@"dotted"] boolValue]&&!ribbon(g,@"适配器→Mac"));
    assert(ribbon(g,@"电池→Mac")&&![ribbon(g,@"电池→Mac")[@"dotted"] boolValue]);
    g=render(p,@"idleOutputConflict",@{},NO)[@"geometry"];
    if(wide){
        // 9 + 2 W measured against an 8 W total: both stay drawn in proportion, inside the Mac.
        NSDictionary *chip=ribbon(g,@"Mac→芯片"),*screen=ribbon(g,@"Mac→内屏");
        assert(![chip[@"dotted"] boolValue]&&![screen[@"dotted"] boolValue]);
        assert([chip[@"label"] isEqual:PFRibbonWatts(9)]&&[screen[@"label"] isEqual:PFRibbonWatts(2)]);
        double a=[chip[@"width"] doubleValue],b=[screen[@"width"] doubleValue];
        assert(fabs(a/b-4.5)<.02&&a+b<=[g[@"nodes"][@"Mac"][@"box"][3] doubleValue]+.01);
        assert([ribbon(g,@"Mac→剩余未计量")[@"dotted"] boolValue]&&[ribbon(g,@"Mac→剩余未计量")[@"label"] isEqual:@"—"]);
    }
    for(NSArray *pair in @[@[@50,@49],@[@26,@2],@[@250,@220]]){
        g=render(p,@"charging",@{@"adapter":pair[0],@"battery":pair[1],@"system":NSNull.null},NO)[@"geometry"];
        assert(!ribbon(g,@"适配器→Mac")&&!ribbon(g,@"适配器→电池"));
        NSDictionary *q=ribbon(g,@"适配器→电池（功率待定）");assert(q&&[q[@"dotted"] boolValue]&&![q[@"pulseEligible"] boolValue]);
        assert([q[@"label"] isEqual:PFRibbonWatts([pair[1] doubleValue])]);
        for(NSDictionary *r in g[@"ribbons"]){
          assert([r[@"dotted"] boolValue]&&![r[@"pulseEligible"] boolValue]&&[r[@"width"] doubleValue]<=1);
          assert([r[@"y1"] doubleValue]>=0&&[r[@"y2"] doubleValue]>=0);
        }
    }
    for(NSNumber *cell in @[@50,@49.995]){
        g=render(p,@"charging",@{@"adapter":@50,@"battery":cell,@"system":@.02,
              @"chip":@.01,@"display":@0},NO)[@"geometry"];
        assert(!ribbon(g,@"适配器→Mac")&&!ribbon(g,@"适配器→电池"));
        NSDictionary *q=ribbon(g,@"适配器→电池（功率待定）");
        assert(q&&[q[@"dotted"] boolValue]&&[q[@"label"] isEqual:PFRibbonWatts(cell.doubleValue)]);
        assert(![q[@"pulseEligible"] boolValue]&&[q[@"width"] doubleValue]<=1);
    }
    g=render(p,@"charging",@{@"adapter":@40,@"battery":@40,@"system":@0,@"chip":@0,@"display":@0},NO)[@"geometry"];
    assert(!ribbon(g,@"适配器→Mac")&&!ribbon(g,@"输入待确认")&&ribbon(g,@"适配器→电池"));
    assert(![ribbon(g,@"适配器→电池")[@"dotted"] boolValue]);
    near([ribbon(g,@"适配器→电池")[@"width"] doubleValue],[box(g,@"充电")[3] doubleValue]);
    g=render(p,@"hybrid",@{@"adapter":@0,@"battery":@(-22),@"system":@22,@"chip":@10,@"display":@0,@"usb":@0,@"wifi":@0},NO)[@"geometry"];
    assert(!ribbon(g,@"适配器→Mac")&&ribbon(g,@"电池→Mac"));
    near([box(g,@"电池")[3] doubleValue],H);near([box(g,@"Mac")[3] doubleValue],H);
    assert([box(g,@"适配器")[1] doubleValue]+[box(g,@"适配器")[3] doubleValue]<[box(g,@"电池")[1] doubleValue]);
    g=render(p,@"dualAdapter",@{@"adapter":@.006,@"battery":@(-4),@"system":@4.006,
        @"chip":@2,@"display":@0,@"usb":@0,@"wifi":@0},NO)[@"geometry"];
    NSArray *parked=box(g,@"适配器"),*supply=box(g,@"电池");
    assert(!ribbon(g,@"适配器→Mac")&&ribbon(g,@"电池→Mac"));
    near([parked[1] doubleValue]-[supply[1] doubleValue]-[supply[3] doubleValue],wide?7:5);
    g=render(p,@"hybrid",@{@"adapter":@1.85,@"battery":@(-.15),@"system":@2,
        @"chip":@.50,@"display":@.16,@"usb":@.02,@"wifi":@.01},NO)[@"geometry"];
    if(wide){
        NSArray *battery=box(g,@"电池"),*adapter=box(g,@"适配器"),*chip=box(g,@"芯片"),*other=box(g,@"剩余未计量");
        near([battery[1] doubleValue],[chip[1] doubleValue]);
        near([adapter[1] doubleValue]+[adapter[3] doubleValue],[other[1] doubleValue]+[other[3] doubleValue]);
        near([battery[3] doubleValue]+[adapter[3] doubleValue],H);
    }
    g=render(p,@"charging",@{@"adapter":@48,@"battery":@44,@"system":@4,@"chip":@3,
        @"display":@.20,@"usb":@0,@"wifi":@0},NO)[@"geometry"];
    if(wide){
        NSArray *upper=box(g,@"芯片"),*mac=box(g,@"Mac");
        NSDictionary *wire=ribbon(g,@"Mac→芯片");
        near([mac[1] doubleValue]-[upper[1] doubleValue],3.0); // the top-alignment clamp wins
        near([wire[@"y2"] doubleValue],[upper[1] doubleValue]+[upper[3] doubleValue]*.5);
    }else assert(!g[@"nodes"][@"芯片"]);
    chkCharge(p,wide,30.67,24.18);chkCharge(p,wide,4,44);chkCharge(p,wide,9.94,.06);
    // The positions probed by PFPanel are the actual SwiftUI caption
    // centres. Preserve a truly horizontal route, while a dense chart
    // keeps its live labels on or just beside their particular flow.
    render(p,@"idle",@{@"adapter":@40,@"system":@40,@"battery":@0,@"chip":@22,@"display":@4},NO);
    NSDictionary *items=[p animationProbe][@"items"];
    NSDictionary *horizontal=items[@"band/适配器→Mac"];
    assert([horizontal[@"labelVisible"] boolValue]);
    near([horizontal[@"renderedLabelPoint"][0] doubleValue],
         ([horizontal[@"start"][0] doubleValue]+[horizontal[@"end"][0] doubleValue])*0.5);
    near([horizontal[@"renderedLabelPoint"][1] doubleValue],[horizontal[@"labelTrueMidY"] doubleValue]);
    render(p,@"charging",@{@"adapter":@48,@"battery":@44,@"system":@4,@"chip":@2.30,
                       @"display":@.31,@"usb":@.21,@"wifi":@.21},NO);
    items=[p animationProbe][@"items"];
    NSMutableArray *outputLabels=[NSMutableArray new];
    for(NSString *key in items){
        NSDictionary *entry=items[key];
        if(![entry[@"labelVisible"] boolValue])continue;
        NSArray *center=entry[@"labelAxisCenter"],*caption=entry[@"renderedLabelPoint"],*textBox=entry[@"labelTextBoxCenter"];
        assert(center.count==2 && caption.count==2 && textBox.count==2);
        assert(fabs([center[1] doubleValue]-[entry[@"labelTrueMidY"] doubleValue])<.25);
        assert(fabs([caption[1] doubleValue]-[textBox[1] doubleValue])<=1.21);
        if([key hasPrefix:@"band/Mac→"]){
            assert(fabs([caption[1] doubleValue]-[center[1] doubleValue])<6.2);
            [outputLabels addObject:caption[1]];
        }
    }
    if(wide){
        assert(outputLabels.count==5);
        [outputLabels sortUsingSelector:@selector(compare:)];
        for(NSUInteger i=1;i<outputLabels.count;i++)
            assert([outputLabels[i] doubleValue]-[outputLabels[i-1] doubleValue]>=10.49);
    } else assert(outputLabels.count==0);
    render(p,@"reference2",@{},NO);
    items=[p animationProbe][@"items"];
    for(NSDictionary *entry in items.allValues)
        if([entry[@"labelVisible"] boolValue])assert([entry[@"labelLegacy"] boolValue]);
    }
 }
 puts("Fixed ports: live PFPanel in both widths and sizes; six single-source states, mixed source share/minimums, pause/cache, charging seam and unsettled telemetry passed");
}
