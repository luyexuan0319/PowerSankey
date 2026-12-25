#import "../Sources/GlassPanel.h"
#import "../Sources/Localization.h"
#include <assert.h>

extern void PFTestFixedPowerLayout(void);
extern void PFTestOutputVisibility(void);

static void assertText(NSString *a, NSString *fragment){
    if(![a containsString:fragment]){
        fprintf(stderr,"Expected %s inside %s\n",fragment.UTF8String,a.UTF8String);
        abort();
    }
}
static void verifyLayout(PFPanel *panel, NSDictionary *reading, NSString *key, BOOL paused) {
    [panel setReading:reading demoKey:key paused:paused];
    NSDictionary *r=panel.diagnostic;
    if(![r[@"modeTextFits"] boolValue]){
        fprintf(stderr,"Mode did not fit: %s @%g\n",[r[@"title"] UTF8String], [r[@"width"] doubleValue]);abort();
    }
    assert([r[@"topButtonCount"] intValue]==0 && [r[@"optionsBelowChart"] boolValue] && [r[@"chartVisible"] boolValue]);
}
int main(int argc,const char *argv[]){
 @autoreleasepool {
    assert(argc==2);
    NSString *root=@(argv[1]);
    [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyProhibited];
    assert([PFResolveLanguage(@[@"fr-CA",@"zh-TW"]) isEqual:@"zh-Hant"]);
    assert([PFResolveLanguage(@[@"zh-Hant-CN",@"en-US"]) isEqual:@"zh-Hant"]);
    assert([PFResolveLanguage(@[@"zh-Hans-HK"]) isEqual:@"zh-Hans"]);
    assert([PFResolveLanguage(@[@"zh-SG"]) isEqual:@"zh-Hans"]);
    assert([PFResolveLanguage(@[@"zh-HK"]) isEqual:@"zh-Hant"]);
    assert([PFResolveLanguage(@[@"yue-Hant-HK"]) isEqual:@"zh-Hant"]);
    assert([PFResolveLanguage(@[@"fr-CA",@"de-DE"]) isEqual:@"en"]);
    assert([PFResolveLanguage(@[@"not-supported",@"en-GB",@"zh-TW"]) isEqual:@"en"]);
    PFTestLocalization(root,@[@"zh-CN"],@"de_DE",@"en");
    assert([PFLanguage() isEqual:@"en"]&&[PFDecimalSeparator() isEqual:@","]);
    assert([PFWatts(.003) isEqual:@"<0,01 W"]);
    assert([PFWatts(27.60) isEqual:@"27,60 W"]);
    assertText(PFPercentOf(.3,1),@"30,0");
    assert([PFDuration(61) isEqual:@"1 hour 1 minute"]);
    assert([PFDuration(62) isEqual:@"1 hour 2 minutes"]);
    assert([PFDuration(120) isEqual:@"2 hours"]);
    assert([PFChipWatts(PFCompute(PFDemos()[@"partialChip"])) isEqual:@"≥ 0,52 W"]);
    NSInteger before=PFPresentationRevision();
    assert(PFSetLanguageOverride(@"zh-Hant")&&[PFLanguage() isEqual:@"zh-Hant"]);
    assert(PFPresentationRevision()!=before&&[PFDecimalSeparator() isEqual:@","]);
    assert(!PFSetLanguageOverride(@"fr")&&!PFSetLanguageOverride(@"zh-Hant"));
    assert([PFDuration(61) isEqual:@"1 小時 1 分鐘"]);
    assert(PFSetLanguageOverride(@"system")&&[PFLanguage() isEqual:@"zh-Hans"]);
    assert([PFDuration(61) isEqual:@"1 小时 1 分钟"]);
    PFTestFixedPowerLayout();
    PFTestOutputVisibility();
    for(NSString *language in @[@"zh-Hans",@"zh-Hant",@"en"]){
      PFTestLocalization(root,@[language],@"en_US",@"system");
      for(NSNumber *width in @[@340,@290]){
        PFPanel *panel=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,width.doubleValue,420)];
        panel.maximumPanelHeight=380;
        for(NSString *fixture in @[@"dualAdapter",@"dualUnresolved",@"charging",@"battery",@"hybrid",@"full",
                         @"idle",@"chargePending",@"microCharge",@"transition",@"invalidTelemetry",@"noSystem",
                         @"acOnly",@"trueZero",@"reference1",@"reference2",@"partialChip",@"missingChip"]){
            NSDictionary *d=PFDemos()[fixture];
            verifyLayout(panel,d,fixture,NO);
            PFFlow f=PFCompute(d);
            assert(!isfinite(f.system)||[panel.diagnostic[@"centerReadout"] isEqual:PFCenterWatts(f.system)]);
        }
        verifyLayout(panel,PFDemos()[@"acOnly"],nil,NO);
        NSDictionary *desktop=panel.diagnostic;
        assert(desktop[@"geometry"][@"nodes"][@"交流电源"]&&!desktop[@"geometry"][@"nodes"][@"适配器"]);
        NSArray *sourceCues=[desktop[@"pulse"][@"nodeCues"] filteredArrayUsingPredicate:
           [NSPredicate predicateWithFormat:@"role == %@",@"input"]];
        assert(sourceCues.count==1&&[sourceCues.firstObject[@"id"] isEqual:@"交流电源"]);
        assert([desktop[@"pulse"][@"eligibleInputs"] isEqual:@[@"适配器→Mac"]]);
        verifyLayout(panel,@{},nil,NO);
        NSMutableDictionary *d=[PFDemos()[@"dualAdapter"] mutableCopy];
        d[@"wifi"]=@2.25;d[@"temp"]=@18.5;d[@"minutes"]=@61;
        verifyLayout(panel,d,nil,NO);
        NSDictionary *canvas=panel.diagnostic[@"geometry"];
        assert(canvas[@"nodes"][@"芯片"] && canvas[@"nodes"][@"剩余未计量"]); // IDs don't change with UI copy
        [panel openInputs];
        assertText(panel.diagnostic[@"ledgerText"],PFL(@"协商上限不相加，不是实际瓦数。"));
        [panel openBattery];
        assertText(panel.diagnostic[@"ledgerText"],PFL(@"电池温度"));
        [panel openChip];
        assertText(panel.diagnostic[@"ledgerText"],PFL(@"芯片合计"));
        for(NSString *source in @[@"IOReport · 芯片封装",@"IOReport · 芯片分项合计",@"IOReport · 部分芯片实测"]){
            NSMutableDictionary *live=[d mutableCopy];live[@"chipSource"]=source;
            [panel setReading:live demoKey:nil paused:NO];
            BOOL found=NO;
            for(NSArray *row in panel.diagnostic[@"inlineRows"])found|=[row[0] isEqual:PFL(source)];
            assert(found);
            if(![language isEqual:@"zh-Hans"])assert(![panel.diagnostic[@"ledgerText"] containsString:source]);
        }
        [panel setReading:d demoKey:nil paused:NO];
        for(NSString *fixture in @[@"charging",@"dualAdapter"]){
            BOOL derived=PFCompute(PFDemos()[fixture]).derived;
            assert(derived==[fixture isEqual:@"charging"]);
            [panel setReading:PFDemos()[fixture] demoKey:nil paused:NO];
            for(int page=0;page<2;page++){
                [panel resetForMenuOpening];
                if(page)[panel openPowerLedger];else [panel openInputs];
                NSUInteger seen=0;
                for(NSArray *row in panel.diagnostic[@"inlineRows"])if([row[0] isEqual:PFL(@"输入采样差额")]){
                    seen++;assert([row[1] isEqual:derived?@"—":PFWatts(0)]);
                }
                assert(seen==1);
            }
        }
        [panel resetForMenuOpening];
        // Opening steps through cached and warming frames without changing height.
        [panel setReading:d demoKey:nil paused:NO];
        NSNumber *settled=panel.diagnostic[@"height"];
        for(NSString *flag in @[@"cachedFrame",@"warmingChip"]){
            NSMutableDictionary *early=[d mutableCopy];early[flag]=@YES;
            [panel setReading:early demoKey:nil paused:NO];
            assert([panel.diagnostic[@"height"] isEqual:settled]&&![panel.diagnostic[@"notes"] length]);
        }
        panel.welcome=PFL(@"PowerSankey 在菜单栏运行，点这个图标随时打开。");
        assert([panel.diagnostic[@"notes"] isEqual:panel.welcome]);panel.welcome=nil;
        [panel setReading:d demoKey:nil paused:NO];
        assert([panel.diagnostic[@"height"] isEqual:settled]);
        for(NSString *message in @[PFL(@"已复制明细"),PFL(@"登录项设置失败")]){
            [panel flash:message];
            assert([panel.diagnostic[@"readMode"] isEqual:message]&&[panel.diagnostic[@"modeTextFits"] boolValue]);
        }
        [panel resetForMenuOpening];
        __block int logins=0;__block BOOL told=NO;
        panel.toggleLogin=^{logins++;};panel.expansionChanged=^(BOOL open){told=!open;};
        [panel simulateOptionsClick];
        [panel simulateOptionAction:@"login"];assert(logins==0); // hidden before macOS 13
        for(NSNumber *state in @[@(PFLoginOff),@(PFLoginOn),@(PFLoginNeedsApproval)]){
            panel.loginItem=state.integerValue;NSDictionary *row=nil;
            for(NSDictionary *a in panel.diagnostic[@"optionAX"])if([a[@"key"] isEqual:@"login"])row=a;
            assert([row[@"value"] isEqual:state.integerValue==PFLoginOn?PFL(@"开启"):PFL(@"关闭")]);
            [panel simulateOptionAction:@"login"];
        }
        assert(logins==3);panel.loginItem=PFLoginUnavailable;
        [panel simulateNodeClick:PFRailMac];[panel resetForMenuOpening];
        assert(told&&!panel.expanded); // the choice outlives closing the panel
        panel.expanded=YES;panel.toggleLogin=nil;panel.expansionChanged=nil;
        [panel setReading:d demoKey:nil paused:NO];
        [panel openPowerLedger];
        NSDictionary *detail=panel.diagnostic;
        assert([detail[@"showingLedger"] boolValue] && [detail[@"detailClipRounded"] boolValue]);
        assert([detail[@"detailScrollMax"] doubleValue]>0);
        [panel scrollDetailToEndForAudit];
        assert([panel.diagnostic[@"detailLastRowVisible"] boolValue]);
        [panel resetForMenuOpening];[panel simulateOptionsClick];[panel simulateOptionAction:@"language"];
        NSArray *rows=panel.diagnostic[@"choiceRows"];
        assert(rows.count>=5&&[[rows[0] firstObject] isEqual:@"language"]&&[rows[1][0] isEqual:@"lang:system"]);
        assert([rows[2][1] isEqual:@"简体中文"]&&[rows[3][1] isEqual:@"繁體中文"]&&[rows[4][1] isEqual:@"English"]);
        NSString *to=[language isEqual:@"en"]?@"zh-Hant":@"en";
        __block int menuChanges=0;
        panel.languageChanged=^{menuChanges++;};
        [panel simulateOptionAction:[@"lang:" stringByAppendingString:to]];
        NSDictionary *after=panel.diagnostic;
        assert(menuChanges==1 && [after[@"locale"] isEqual:to] && [after[@"languageOverride"] isEqual:to]);
        assertText(after[@"ledgerText"],PFL(@"PowerSankey · 完整功率明细"));
        assert([after[@"meterAX"] isEqual:PFL(@"电池电量")]);
        for(NSDictionary *a in after[@"optionAX"]){
            assert([a[@"role"] isEqual:NSAccessibilityButtonRole]);
            if([a[@"key"] isEqual:[@"lang:" stringByAppendingString:to]]){
                assert([a[@"label"] isEqual:PFLanguageName(to)]&&[a[@"value"] isEqual:PFL(@"当前语言")]&&[a[@"selected"] boolValue]);
            }
        }
        assert([after[@"geometry"] isEqual:canvas]); // same watts, geometry and stable identity
        assert([after[@"optionAX"][0][@"expanded"] boolValue]);
        [panel simulateOptionAction:@"lang:system"];
        assert(menuChanges==2 && [panel.diagnostic[@"locale"] isEqual:language]);
        [panel simulateOptionAction:@"language"];
        assert(![panel.diagnostic[@"optionAX"][0][@"expanded"] boolValue]);
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==[panel.diagnostic[@"choiceRows"] count]);
        [panel simulateOptionsClick];
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==0);
        [panel simulateOptionsClick];
        [panel simulateOptionAction:@"language"];
        [panel resetForMenuOpening];
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==0);
        assert(!panel.window); // AppKit production view, no popup or input.
      }
    }
    PFTestLocalization(root,@[@"en"],@"ar_EG@numbers=arab",@"system");
    PFPanel *arabic=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,290,420)];
    arabic.expanded=NO;
    verifyLayout(arabic,PFDemos()[@"dualAdapter"],nil,NO);
    NSDictionary *collapsed=arabic.diagnostic[@"geometry"];
    assert([collapsed[@"nodes"][@"Mac"][@"badge"] isEqual:@"٤"]);
    assert([PFWatts(27.60) isEqual:@"٢٧٫٦٠ W"]);
    assert([arabic.diagnostic[@"centerReadout"] isEqual:@"٢٨ W"]);
    puts("Localization: 3 languages × 2 widths, locale menu, stable IDs, AC-only source cue, Arabic digits, layout/scroll/AX data OK");
 }
}
