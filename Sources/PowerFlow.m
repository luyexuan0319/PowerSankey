#import "PowerFlow.h"
#import "Localization.h"
#include <math.h>

double PFValue(NSDictionary *d, NSString *key) {
    id x = d[key];
    double v = [x isKindOfClass:NSNumber.class] ? [x doubleValue] : NAN;
    return isfinite(v) ? v : NAN;
}
static double range(double value, double lo, double hi) {
    return isfinite(value) && value>=lo && value<=hi ? value : NAN;
}
static double zeroIfMissing(double x) { return isfinite(x) ? x : 0; }
NSString *PFWatts(double w) {
    if (!isfinite(w)) return @"—";
    if (fabs(w) > .0001 && fabs(w) < .01)
        return [NSString stringWithFormat:@"%@%@ W",w<0?@"−<":@"<",PFDecimal(.01,2)];
    return [PFDecimal(w,fabs(w)>=100?1:2) stringByAppendingString:@" W"];
}
NSString *PFRibbonWatts(double w) {
    if (!isfinite(w)) return @"—";
    if (w>0 && w<.01) return [NSString stringWithFormat:@"<%@ W",PFDecimal(.01,2)];
    return [PFDecimal(w,w>=10?1:2) stringByAppendingString:@" W"];
}
NSString *PFCenterWatts(double w) {
    if (!isfinite(w)) return @"—";
    if (w>0 && w<1) return PFRibbonWatts(w);
    return [PFDecimal(lround(w),0) stringByAppendingString:@" W"];
}
NSString *PFModeKey(PFMode mode) {
    switch(mode) {
        case PFStarting:return @"starting"; case PFCharging:return @"charging";
        case PFChargePending:return @"chargePending"; case PFDischarging:return @"battery";
        case PFHybrid:return @"hybrid"; case PFIdle:return @"idle"; case PFFull:return @"full";
        case PFACOnly:return @"acOnly"; case PFTransition:return @"transition";
        case PFStateUnknown:return @"unknown"; case PFMicroCharge:return @"microCharge";
        case PFBatteryExternalUnknown:return @"batteryExternalUnknown";
    }
    return @"unknown";
}
NSString *PFModeLabel(PFMode mode) {
    switch(mode) {
        case PFStarting:return PFL(@"读取传感器"); case PFCharging:return PFL(@"正在充电");
        case PFChargePending:return PFL(@"待确认充电功率"); case PFDischarging:return PFL(@"电池供电");
        case PFHybrid:return PFL(@"电源 + 电池供电"); case PFIdle:return PFL(@"接电 · 暂无明显充放电"); case PFFull:return PFL(@"电池已充满");
        case PFACOnly:return PFL(@"外接电源 · 无电池"); case PFTransition:return PFL(@"电源切换中");
        case PFStateUnknown:return PFL(@"供电状态不明"); case PFMicroCharge:return PFL(@"电池近零 · 微量补电");
        case PFBatteryExternalUnknown:return PFL(@"电池供电 · 外接未读取");
    }
    return PFL(@"供电状态不明");
}

NSString *PFCompactModeLabel(PFMode mode) {
    switch(mode) {
        case PFIdle: return PFL(@"接电 · 电池空闲");
        case PFChargePending: return PFL(@"待确认充电");
        case PFACOnly: return PFL(@"交流供电 · 无电池");
        case PFMicroCharge: return PFL(@"微量补电");
        default: return PFModeLabel(mode);
    }
}
PFFlow PFCompute(NSDictionary *r) {
    PFFlow f = {0};
    double present=PFValue(r,@"present"), plugged=PFValue(r,@"plugged"), chargeFlag=PFValue(r,@"charging");
    f.presenceKnown=isfinite(present)||(!r[@"present"]&&r.count>0);
    f.hasBattery=present!=0; // unknown is distinct from absent; it does not imply AC
    f.percent = range(PFValue(r,@"percent"),0,100);
    f.adapter = (plugged==0) ? 0 : range(PFValue(r,@"adapter"),0,700);
    f.battery = f.hasBattery ? range(PFValue(r,@"battery"),-450,450) : NAN;
    f.system = range(PFValue(r,@"system"),0,700);
    f.display = range(PFValue(r,@"display"),0,100);
    f.chip = range(PFValue(r,@"chip"),0,600);
    f.chipComplete = isfinite(f.chip) && (!r[@"chipComplete"] || PFValue(r,@"chipComplete")==1);
    f.screenshot=(NSUInteger)zeroIfMissing(PFValue(r,@"screenshot"));
    f.screenshotReplay=f.screenshot==1||f.screenshot==2;
    f.usb=range(PFValue(r,@"usb"),0,240); f.wifi=range(PFValue(r,@"wifi"),0,30);
    f.derived=PFValue(r,@"derived")==1;
    double measuredDirection=!isfinite(f.battery)?NAN:f.battery>=.12?1:f.battery<=-.12?-1:0;
    double direction=f.hasBattery&&r[@"batteryDirection"]?PFValue(r,@"batteryDirection"):measuredDirection;
    f.sourceTransition=PFValue(r,@"sourceTransition")==1 || (plugged==0 && f.battery>=.12);
    f.charge=(plugged!=0&&f.battery>.009&&(direction==1||(chargeFlag==1&&f.battery<.12)))?f.battery:0;
    f.discharge=(f.battery<-.009&&direction==-1)?-f.battery:0;
    f.showsCharge=f.hasBattery&&plugged!=0&&(f.charge>0||(chargeFlag==1&&f.discharge==0));
    f.showsAdapter=plugged==1||f.adapter>.025||(!f.hasBattery&&f.presenceKnown);
    f.showsBattery=f.hasBattery&&(f.discharge>0||plugged==0);
    f.total=isfinite(f.system)?f.system+f.charge:NAN;
    double inputBattery=f.battery;
    if (isfinite(inputBattery)&&fabs(inputBattery)<.009) inputBattery=0;
    f.inputDifference=isfinite(f.system)&&isfinite(f.adapter)&&(isfinite(inputBattery)||!f.hasBattery)
        ? f.system+(f.hasBattery?inputBattery:0)-f.adapter : NAN;
    f.inputBalanced=isfinite(f.inputDifference)&&fabs(f.inputDifference)<=fmax(.2,f.total*.02)&&f.adapter>=f.charge-.03;
    // Only independently reported, disjoint rails are subtracted. Estimates deliberately stay outside.
    double outKnown=zeroIfMissing(f.chip)+zeroIfMissing(f.display)+zeroIfMissing(f.usb)+zeroIfMissing(f.wifi);
    f.measuredTotal=outKnown;
    f.splitBalanced=f.chipComplete&&isfinite(f.system)&&outKnown<=f.system+.01;
    const double residual=f.system-outKnown;
    // Suppress only floating-point dust, not an actual measured small watt.
    f.other=f.splitBalanced?(residual>1e-9?residual:0):NAN;
    if(!r.count) f.mode=PFStarting;
    else if(f.sourceTransition) f.mode=PFTransition;
    else if(!f.presenceKnown) f.mode=PFStateUnknown;
    else if(!f.hasBattery) f.mode=PFACOnly;
    else if(f.charge>=.12&&direction==1) f.mode=PFCharging;
    else if(f.charge>0) f.mode=PFMicroCharge;
    else if(f.showsCharge) f.mode=PFChargePending;
    else if(f.discharge>0&&f.adapter>.04) f.mode=PFHybrid;
    else if(f.discharge>0&&(plugged==0||isfinite(f.adapter))) f.mode=PFDischarging;
    else if(plugged==1&&f.discharge>0&&!isfinite(f.adapter)) f.mode=PFBatteryExternalUnknown;
    else if(plugged==1 && PFValue(r,@"fullyCharged")==1) f.mode=PFFull;
    else if(plugged==1 && f.percent==100 && !isfinite(PFValue(r,@"fullyCharged")) && isfinite(f.battery) && fabs(f.battery)<.009 && chargeFlag==0) f.mode=PFFull;
    else if(plugged==1 && isfinite(f.battery)) f.mode=PFIdle;
    else f.mode=PFStateUnknown;
    return f;
}

NSString *PFChipWatts(PFFlow f) {
    if (!isfinite(f.chip)) return PFL(@"未读取");
    return f.chipComplete ? PFWatts(f.chip) : [@"≥ " stringByAppendingString:PFWatts(f.chip)];
}
// AdapterDetails identifies the elected source; AppleRawAdapterDetails lists physical inputs.
NSArray<NSDictionary *> *PFNormalizeAdapterSources(NSDictionary *battery, BOOL plugged) {
    if(!plugged)return @[];
    id raw=battery[@"AppleRawAdapterDetails"], selected=battery[@"AdapterDetails"];
    if(![raw isKindOfClass:NSArray.class])return @[];
    NSArray *ports=raw;
    double best=PFValue(battery,@"BestAdapterIndex");
    NSInteger elected=NSNotFound;
    if ([selected isKindOfClass:NSDictionary.class] && [selected count]) {
        NSUInteger matches=0;
        for(NSUInteger i=0;i<ports.count;i++) {
            if ([ports[i] isEqual:selected]) { elected=(NSInteger)i; matches++; }
        }
        if(matches!=1) {
            elected=NSNotFound;
            if(isfinite(best)&&best>=0&&best<ports.count&&floor(best)==best
               && [ports[(NSUInteger)best] isKindOfClass:NSDictionary.class]) {
                NSDictionary *candidate=ports[(NSUInteger)best];
                double selectedW=PFValue(selected,@"Watts");
                id name=[selected objectForKey:@"Name"];
                BOOL matchedIdentity=[candidate isEqual:selected]
                    || ([name isKindOfClass:NSString.class] && [name length] && [name isEqual:candidate[@"Name"]]
                        && isfinite(selectedW) && selectedW==PFValue(candidate,@"Watts"));
                if (matchedIdentity) elected=(NSInteger)best;
            }
        }
    }
    NSMutableArray *a=[NSMutableArray new];
    for(NSUInteger i=0;i<ports.count;i++){
        if(![ports[i] isKindOfClass:NSDictionary.class])continue;
        NSDictionary *item=ports[i];
        double cap=range(PFValue(item,@"Watts"),1,700);
        double volt=range(PFValue(item,@"AdapterVoltage"),3000,60000), current=range(PFValue(item,@"Current"),100,6000);
        if(!isfinite(cap)&&isfinite(volt)&&isfinite(current))cap=volt*current/1000000;
        id name=item[@"Name"];
        // Empty firmware placeholders are not physical ports. Nonempty dictionaries without a watt rating still count.
        if (!item.count) continue;
        if([name isKindOfClass:NSString.class]) {
            name=[[name componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@" "];
            name=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
        if(![name isKindOfClass:NSString.class]||[name length]==0)name=[NSString stringWithFormat:@"外接电源 %lu",(unsigned long)i+1];
        if([name length]>90)name=[name substringToIndex:90];
        NSString *state=elected==(NSInteger)i?@"active":elected==NSNotFound?@"unknown":@"standby";
        [a addObject:@{@"slot":@(i+1),@"name":name,@"cap":isfinite(cap)?(id)@(cap):NSNull.null,@"state":state}];
    }
    return a;
}
NSArray<NSDictionary *> *PFAdapterSources(NSDictionary *r) {
    id list=r[@"adapterSources"];
    return [list isKindOfClass:NSArray.class]?list:@[];
}
static id PFJSONNumber(double value) { return isfinite(value)?@(value):NSNull.null; }
NSString *PFPercentOf(double watts,double whole) {
    if (!isfinite(watts)||!isfinite(whole)||whole<=.001||watts>whole+.015) return @"—";
    const double percent=fmax(0,fmin(100,watts/whole*100));
    if(percent>.0001&&percent<.1) return [@"<" stringByAppendingString:PFPercent(.1,1)];
    return PFPercent(percent,1);
}
static NSDictionary *PFAccountRow(NSString *name, double value, double system, NSString *source) {
    return @{@"name":name,@"value":PFJSONNumber(value),@"share":PFPercentOf(value,system),@"source":source};
}
NSDictionary *PFAccount(NSDictionary *reading, PFFlow f) {
    NSString *chip=reading[@"chipSource"];
    if (![chip isKindOfClass:NSString.class]) chip=PFL(@"IOReport · 封装或已测分项");
    NSArray *measured=@[
        @{@"name":PFL(@"芯片"),@"value":PFJSONNumber(f.chip),@"share":f.chipComplete?PFPercentOf(f.chip,f.system):@"—",@"source":PFL(chip),@"readout":PFChipWatts(f)},
        PFAccountRow(PFL(@"内屏背光"),f.display,f.system,PFL(@"SMC · 不含外接显示器")),
        PFAccountRow(PFL(@"USB 外供"),f.usb,f.system,PFL(@"IOKit / SMC · Mac 送出的电")),
        PFAccountRow(@"Wi-Fi",f.wifi,f.system,PFL(@"SMC · 无线模块")),
    ];
    NSArray *estimates=@[
        PFAccountRow(PFL(@"SSD 存储"),range(PFValue(reading,@"ssdEstimate"),0,30),NAN,PFL(@"根据内部 SSD 的读写速率")),
        PFAccountRow(PFL(@"风扇"),range(PFValue(reading,@"fanEstimate"),0,10),NAN,PFL(@"根据风扇转速")),
        PFAccountRow(PFL(@"键盘背光"),range(PFValue(reading,@"keyboardEstimate"),0,10),NAN,PFL(@"没有可用的独立功率读数")),
    ];
    NSArray *unknown=@[
        PFL(@"主板基础用电与电源转换损耗"),
        PFL(@"没单列的控制器、音频及输入设备"),
        PFL(@"没有独立传感器读数的存储、散热及其他部件"),
        PFL(@"不同传感器采样间隔造成的差额")
    ];
    NSString *math=isfinite(f.other)?[NSString stringWithFormat:@"%@ − %@ = %@",(f.derived?[@"≈ " stringByAppendingString:PFWatts(f.system)]:PFWatts(f.system)),PFWatts(f.measuredTotal),PFWatts(f.other)]:
      !f.chipComplete?PFL(@"芯片读数缺失或不全，余量不计算。"):
      isfinite(f.system)?PFL(@"计量之和超过整机读数；暂不计算差额。"):PFL(@"未读到整机负载，无法计算差额。");
    return @{@"total":PFJSONNumber(f.system),@"measuredTotal":PFJSONNumber(f.measuredTotal),@"residual":PFJSONNumber(f.other),
      @"residualShare":PFPercentOf(f.other,f.system),@"formula":math,@"inputDifference":PFJSONNumber(f.derived?NAN:f.inputDifference),
      @"measured":measured,@"estimates":estimates,@"unknown":unknown,@"synchronized":@(f.splitBalanced),@"basis":f.derived?PFL(@"推算的整机负载"):PFL(@"整机读数"),@"chipComplete":@(f.chipComplete)};
}

NSArray<NSString *> *PFDemoOrder(void) {
    return @[@"charging",@"battery",@"idle",@"full",@"hybrid",@"acOnly",@"chargePending",@"transition"];
}
NSDictionary<NSString *,NSDictionary *> *PFDemos(void) {
    static NSDictionary *demo;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      demo = @{
        @"missingChip":@{@"plugged":@YES,@"percent":@64,@"adapter":@24.1,@"battery":@0,@"system":@24.1,@"display":@4,@"usb":@7},
        @"partialChip":@{@"plugged":@YES,@"percent":@64,@"adapter":@24.1,@"battery":@0,@"system":@24.1,@"chip":@.52,@"chipComplete":@NO,@"display":@4,@"usb":@7},
        @"tinyChip":@{@"plugged":@YES,@"percent":@64,@"adapter":@24.1,@"battery":@0,@"system":@24.1,@"chip":@.52,@"chipComplete":@YES,@"display":@4,@"usb":@7},
        @"reference1":@{@"screenshot":@1,@"limit":@80,@"plugged":@YES,@"charging":@NO,@"percent":@71,@"adapter":@83.79,@"battery":@(-40.70),@"system":@128.78,@"chip":@88.90,@"display":@2.79,@"temp":@35.2,@"minutes":@0,@"low":@NO},
        @"reference2":@{@"screenshot":@2,@"limit":@80,@"plugged":@YES,@"charging":@NO,@"percent":@46,@"adapter":@84.02,@"rated":@100,@"battery":@(-3.47),@"system":@89.13,@"chip":@58.56,@"display":@3.90,@"temp":@33.3,@"minutes":@81,@"low":@NO},
        @"charging":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@42,@"adapter":@54.85,@"battery":@24.18,@"system":@30.67,@"chip":@17.43,@"display":@4.24,@"temp":@32.7,@"minutes":@64,@"cpu":@12.20,@"gpu":@4.81,@"dram":@.32,@"ane":@.10,@"wifi":@.21,@"usb":@0,@"ssdEstimate":@.12,@"fanEstimate":@.04,@"derived":@YES},
        @"battery":@{@"plugged":@NO,@"present":@YES,@"percent":@63,@"adapter":@0,@"battery":@(-13.42),@"system":@13.42,@"chip":@6.12,@"display":@2.1,@"temp":@30.2,@"low":@YES,@"wifi":@.31,@"usb":@1.83,@"ssdEstimate":@.08,@"fanEstimate":@0,@"derived":@YES},
        @"idle":@{@"plugged":@YES,@"present":@YES,@"percent":@80,@"adapter":@14.24,@"battery":@0,@"system":@14.24,@"chip":@4.18,@"display":@2.45,@"temp":@29.2,@"wifi":@.18,@"usb":@2.14,@"ssdEstimate":@.08,@"derived":@YES},
        @"full":@{@"plugged":@YES,@"present":@YES,@"fullyCharged":@YES,@"charging":@NO,@"percent":@100,@"adapter":@11.55,@"battery":@0,@"system":@11.55,@"chip":@4,@"display":@2.8,@"temp":@30.1,@"derived":@YES},
        @"dualAdapter":@{@"plugged":@YES,@"present":@YES,@"percent":@68,@"adapter":@27.60,@"rated":@68,@"battery":@0,@"system":@27.60,@"chip":@5.12,@"display":@4.0,@"usb":@3.8,@"temp":@31.2,@"low":@NO,
            @"adapterSources":@[@{@"slot":@1,@"name":@"20W USB-C Power Adapter",@"cap":@20,@"state":@"standby"},@{@"slot":@2,@"name":@"70W USB-C Power Adapter",@"cap":@68,@"state":@"active"}]},
        @"hybrid":@{@"plugged":@YES,@"present":@YES,@"percent":@71,@"adapter":@83.79,@"battery":@(-40.70),@"system":@124.49,@"chip":@88.90,@"display":@2.79,@"temp":@35.2,@"usb":@5.32,@"wifi":@.38,@"ssdEstimate":@.6,@"fanEstimate":@.9,@"derived":@YES},
        @"acOnly":@{@"plugged":@YES,@"present":@NO,@"adapter":@26.9,@"system":@26.9,@"chip":@10.2,@"usb":@4.1,@"wifi":@.23},
        @"chargeInputDriftPositive":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@72,@"adapter":@60.16,@"battery":@20,@"system":@40,@"chip":@20,@"display":@5},
        @"chargeInputDriftNegative":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@72,@"adapter":@59.84,@"battery":@20,@"system":@40,@"chip":@20,@"display":@5},
        @"idleHiddenOutputConflict":@{@"plugged":@YES,@"present":@YES,@"charging":@NO,@"percent":@80,@"adapter":@8,@"battery":@0,@"system":@8,@"chip":@7.95,@"display":@.30,@"wifi":@.20},
        @"idleOutputConflict":@{@"plugged":@YES,@"present":@YES,@"charging":@NO,@"percent":@80,@"adapter":@8,@"battery":@0,@"system":@8,@"chip":@9,@"display":@2},
        @"chargeSevereInputConflict":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@52,@"adapter":@100,@"battery":@5,@"system":@8,@"chip":@4,@"display":@1},
        @"chargeOutputConflict":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@72,@"adapter":@60,@"battery":@20,@"system":@40,@"chip":@45,@"display":@5},
        @"chargePending":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@17,@"adapter":@36.1,@"system":@14.8,@"chip":@7.1,@"display":@2.2,@"temp":@32.1},
        @"microCharge":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@99,@"adapter":@10,@"battery":@.06,@"system":@9.94,@"chip":@2},
        @"officialCharging":@{@"plugged":@YES,@"present":@YES,@"charging":@YES,@"percent":@61,@"adapter":@13.06,@"battery":@6.39,@"system":@6.67,@"chip":@1.86},
        @"noSystem":@{@"plugged":@YES,@"present":@YES,@"adapter":@15,@"battery":@0,@"chip":@8,@"display":@3,@"usb":@4},
        @"adapterUnknown":@{@"plugged":@YES,@"present":@YES,@"battery":@(-4),@"system":@16,@"chip":@8},
        @"trueZero":@{@"plugged":@YES,@"present":@YES,@"charging":@NO,@"adapter":@0,@"battery":@0,@"system":@0,@"chip":@0},
        @"dualUnresolved":@{@"plugged":@YES,@"present":@YES,@"adapter":@27.6,@"battery":@0,@"system":@27.6,@"chip":@4,
           @"adapterSources":@[@{@"slot":@1,@"name":@"USB-C A",@"cap":@20,@"state":@"unknown"},@{@"slot":@2,@"name":@"USB-C B",@"cap":NSNull.null,@"state":@"unknown"}]},
        @"invalidTelemetry":@{@"plugged":NSNull.null,@"present":NSNull.null},
        @"transition":@{@"plugged":@NO,@"present":@YES,@"charging":@NO,@"percent":@37,@"adapter":@50,@"battery":@6.2,@"system":@8.1,@"chip":@4.3,@"display":@1.6}
      };
    });
    return demo;
}
