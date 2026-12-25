#import "../Sources/PowerFlow.h"
#import "../Sources/Localization.h"
#import <Foundation/Foundation.h>
#include <assert.h>
#include <math.h>
#define CLOSE(a,b) assert(fabs((a)-(b))<.0001)
int main(int argc,const char *argv[]){
 @autoreleasepool{
    assert(argc==2);
    PFTestLocalization(@(argv[1]),@[@"zh-CN"],@"en_US",@"system");
    const NSDictionary *d=PFDemos();
    PFFlow partialSupply=PFCompute(PFDemos()[@"adapterUnknown"]);
    assert(partialSupply.mode==PFBatteryExternalUnknown&&partialSupply.discharge==4&&isnan(partialSupply.adapter));
    PFFlow exactResidual=PFCompute(@{@"plugged":@YES,@"adapter":@.8,@"battery":@0,
        @"system":@.8,@"chip":@.7,@"display":@.08,@"wifi":@.02});
    assert(exactResidual.splitBalanced&&exactResidual.other==0);
    PFFlow realTiny=PFCompute(@{@"plugged":@YES,@"adapter":@.805,@"battery":@0,
        @"system":@.805,@"chip":@.7,@"display":@.08,@"wifi":@.02});
    assert(realTiny.splitBalanced&&fabs(realTiny.other-.005)<1e-9);
    const PFMode modes[]={PFCharging,PFDischarging,PFIdle,PFFull,PFHybrid,PFACOnly,PFChargePending,PFTransition};
    NSUInteger i=0;
    for(NSString *key in PFDemoOrder()) {
        PFFlow f=PFCompute(d[key]);
        assert(f.mode==modes[i++]);
    }
    PFFlow f=PFCompute(d[@"charging"]);
    assert(f.showsCharge&&f.inputBalanced&&f.splitBalanced);
    assert(!f.showsBattery&&f.showsAdapter);
    CLOSE(f.adapter,54.85); CLOSE(f.system,30.67); CLOSE(f.charge,24.18); CLOSE(f.total,54.85);
    CLOSE(f.other,8.79);
    f=PFCompute(d[@"battery"]);
    assert(!f.showsAdapter&&f.showsBattery&&!f.showsCharge&&f.inputBalanced);
    CLOSE(f.adapter,0); CLOSE(f.discharge,13.42);
    f=PFCompute(d[@"full"]);
    assert(!f.showsCharge&&f.showsAdapter&&!f.showsBattery);
    f=PFCompute(d[@"hybrid"]);
    assert(f.showsAdapter&&f.showsBattery&&!f.showsCharge);
    CLOSE(f.system,124.49);
    f=PFCompute(d[@"chargePending"]);
    assert(f.showsCharge&&!f.inputBalanced&&f.charge==0);
    assert(!isfinite(f.battery));
    f=PFCompute(d[@"transition"]);
    assert(!f.showsCharge&&!f.inputBalanced);
    f=PFCompute(@{@"present":@YES,@"plugged":@YES});
    assert(f.mode==PFStateUnknown&&!f.inputBalanced&&!f.splitBalanced);
    f=PFCompute(@{@"plugged":@YES,@"adapter":@13,@"battery":@0,@"system":@13,@"chip":@20,@"display":@3});
    assert(f.inputBalanced&&!f.splitBalanced&&!isfinite(f.other));
    f=PFCompute(@{@"plugged":@YES,@"adapter":@8,@"battery":@0,@"system":@8,@"chip":@2});
    assert(f.inputBalanced&&f.splitBalanced&&!isfinite(f.display));
    CLOSE(f.other,6);
    NSDictionary *full=@{@"plugged":@YES,@"adapter":@22.17,@"battery":@0,@"system":@22.17,@"chip":@2.39,@"display":@4.92,@"usb":@10.95,@"wifi":@.0085,@"ssdEstimate":@.03,@"fanEstimate":@.05,@"derived":@YES};
    f=PFCompute(full);
    CLOSE(f.measuredTotal,18.2685);
    CLOSE(f.other,3.9015);
    NSDictionary *report=PFAccount(full,f);
    assert([report[@"measured"] count]==4);
    assert([report[@"estimates"] count]==3);
    assert([report[@"unknown"] count]==4);
    assert([report[@"residualShare"] isEqualToString:@"17.6%"]);
    assert([report[@"formula"] isEqualToString:@"≈ 22.17 W − 18.27 W = 3.90 W"]);
    NSDictionary *estimatesOnly=@{@"system":@8,@"ssdEstimate":@4,@"fanEstimate":@2};
    f=PFCompute(estimatesOnly);
    assert(!f.splitBalanced&&isnan(f.other));
    assert([PFAccount(estimatesOnly,f)[@"formula"] isEqualToString:@"芯片读数缺失或不全，余量不计算。"]);
    NSDictionary *missingCPU=@{@"system":@52,@"chip":@2,@"chipComplete":@NO,@"display":@4};
    f=PFCompute(missingCPU);
    assert(!f.splitBalanced&&isnan(f.other)&&f.chip==2);
    NSDictionary *lightCPU=@{@"system":@24,@"chip":@.16,@"chipComplete":@YES,@"display":@4};
    f=PFCompute(lightCPU);
    CLOSE(f.other,19.84);
    assert([PFCenterWatts(128.78) isEqualToString:@"129 W"] && [PFCenterWatts(89.13) isEqualToString:@"89 W"]);
    assert([PFRibbonWatts(84.02) isEqualToString:@"84.0 W"]);
    assert([PFRibbonWatts(58.56) isEqualToString:@"58.6 W"]);
    assert([PFRibbonWatts(3.9) isEqualToString:@"3.90 W"]);
    f=PFCompute(d[@"reference1"]); CLOSE(f.other,37.09); assert(!f.inputBalanced&&f.screenshotReplay);
    f=PFCompute(d[@"reference2"]); CLOSE(f.other,26.67); assert(f.screenshotReplay);
    NSDictionary *mismatch=@{@"system":@8,@"chip":@6,@"display":@3,@"usb":@5};
    f=PFCompute(mismatch);
    assert(!f.splitBalanced&&isnan(f.other)&&PFAccount(mismatch,f)[@"residual"]==NSNull.null);
    NSDictionary *old=@{@"Watts":@20,@"Name":@"20W USB-C Power Adapter"};
    NSDictionary *current=@{@"Watts":@68,@"Name":@" 70W USB-C Power Adapter "};
    NSDictionary *adapterInfo=@{@"AppleRawAdapterDetails":@[old,current],@"BestAdapterIndex":@1,@"AdapterDetails":current};
    NSArray *adapters=PFNormalizeAdapterSources(adapterInfo,YES);
    assert(adapters.count==2&&[adapters[0][@"state"] isEqual:@"standby"]&&[adapters[1][@"state"] isEqual:@"active"]);
    assert([adapters[1][@"name"] isEqual:@"70W USB-C Power Adapter"]&&[adapters[1][@"cap"] isEqual:@68]);
    assert(PFNormalizeAdapterSources(adapterInfo,NO).count==0);
    assert([PFNormalizeAdapterSources(@{@"AppleRawAdapterDetails":@[old,old],@"AdapterDetails":old},YES)[0][@"state"] isEqual:@"unknown"]);
    assert([PFNormalizeAdapterSources(@{@"AppleRawAdapterDetails":@[old,old],@"AdapterDetails":old,@"BestAdapterIndex":@1},YES)[1][@"state"] isEqual:@"active"]);
    f=PFCompute(d[@"dualAdapter"]); CLOSE(f.total,27.60); CLOSE(f.adapter,27.60);
    f=PFCompute(d[@"reference1"]); CLOSE(f.inputDifference,4.29); assert(f.showsAdapter&&f.showsBattery);
    f=PFCompute(d[@"reference2"]); CLOSE(f.inputDifference,1.64);
    f=PFCompute(d[@"officialCharging"]); CLOSE(f.charge,6.39); CLOSE(f.system,6.67); assert(f.inputBalanced);
    f=PFCompute(d[@"noSystem"]); assert(isnan(f.system)&&f.chip==8&&isnan(f.other));
    f=PFCompute(d[@"invalidTelemetry"]); assert(f.mode==PFStateUnknown&&!f.presenceKnown&&!f.showsAdapter);
    f=PFCompute(@{@"plugged":@YES,@"present":@YES,@"percent":@100,@"adapter":@15,@"system":@15});
    assert(f.mode==PFStateUnknown);
    f=PFCompute(d[@"trueZero"]); assert(f.mode==PFIdle&&f.battery==0&&f.system==0);
    f=PFCompute(d[@"microCharge"]); assert(f.mode==PFMicroCharge); CLOSE(f.charge,.06);
    f=PFCompute(@{@"plugged":@YES,@"present":@YES,@"battery":@(-.05),@"adapter":@10,@"system":@10.05});
    assert(f.mode==PFIdle&&f.discharge==0);
    f=PFCompute(d[@"partialChip"]);
    assert([[PFAccount(d[@"partialChip"],f)[@"measured"] firstObject][@"readout"] isEqual:@"≥ 0.52 W"]);
    assert([[PFAccount(d[@"partialChip"],f)[@"measured"] firstObject][@"share"] isEqual:@"—"]);
    NSArray *unknown=PFNormalizeAdapterSources(@{@"AppleRawAdapterDetails":@[old,@{@"Name":@"Hub"}]},YES);
    assert(unknown.count==2&&[unknown[0][@"state"] isEqual:@"unknown"]&&unknown[1][@"cap"]==NSNull.null);
    puts("PowerFlow: 8 supply states, conservation, pending/missing sensors, no double-count of charging OK");
    return 0;
 }
}
