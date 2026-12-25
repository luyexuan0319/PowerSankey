#import "../Sources/GlassPanel.h"
#import "../Sources/Localization.h"
#include <assert.h>

@interface PFPanel (OptionsTesting)
- (void)updateHoverAtPoint:(NSPoint)point;
- (void)beginDisclosure;
- (void)applyDisclosurePhase:(double)phase;
- (void)finishDisclosure;
- (void)toggleOptionsWithModifiers:(NSEventModifierFlags)flags;
@end

extern void PFTestFixedPowerLayout(void);
extern void PFTestOutputVisibility(void);

static void assertText(NSString *a, NSString *fragment){
    if(![a containsString:fragment]){
        fprintf(stderr,"Expected %s inside %s\n",fragment.UTF8String,a.UTF8String);
        abort();
    }
}
static void verifyLayout(PFPanel *panel, NSDictionary *reading, NSString *key) {
    [panel setReading:reading demoKey:key];
    NSDictionary *r=panel.diagnostic;
    if(![r[@"modeTextFits"] boolValue]){
        fprintf(stderr,"Mode did not fit: %s @%g\n",[r[@"title"] UTF8String], [r[@"width"] doubleValue]);abort();
    }
    assert([r[@"topButtonCount"] intValue]==3 && ![r[@"optionsBelowChart"] boolValue] && [r[@"chartVisible"] boolValue]);
}
static BOOL hasDetail(NSDictionary *snapshot,NSString *label){
    for(NSArray *row in snapshot[@"inlineRows"])if([row[0] isEqual:label])return YES;
    return NO;
}
static NSButton *hitBox(PFPanel *p,NSArray *box){
    NSPoint pt=NSMakePoint([box[0] doubleValue]+[box[2] doubleValue]/2,[box[1] doubleValue]+[box[3] doubleValue]/2);
    NSView *v=[p hitTest:[p convertPoint:pt toView:p.superview]];
    assert([v isKindOfClass:NSButton.class]&&v.accessibilityLabel.length);
    return (NSButton *)v;
}
// Step the real geometry path deterministically, independently of window
// occlusion, display refresh rate and the user's Reduce Motion preference.
static void verifyDisclosure(CGFloat width) {
    PFPanel *panel=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,width,420)];
    panel.maximumPanelHeight=390;
    for(NSString *fixture in @[@"charging",@"hybrid",@"battery",@"dualAdapter",@"acOnly",@"missingChip",@"reference1"]){
        [panel resetForMenuOpening];
        [panel setReading:PFDemos()[fixture] demoKey:nil];
        panel.expanded=NO;
        NSDictionary *small=panel.animationProbe;
        NSArray *foldedRoutes=panel.pulseProbe[@"measuredRoutes"];
        panel.expanded=YES;
        NSDictionary *large=panel.animationProbe;
        // A fold can remove destinations, but must keep the current pulse source.
        NSDictionary *pulse=panel.pulseProbe;
        assert([foldedRoutes isEqual:pulse[@"measuredRoutes"]]);
        if([fixture isEqual:@"charging"]){
            assert([pulse[@"sourceCount"] intValue]==1);
            assert([foldedRoutes containsObject:@"Mac→芯片"]&&[foldedRoutes containsObject:@"Mac→内屏"]);
        }
        NSArray *top=panel.diagnostic[@"disclosureBox"];
        [panel beginDisclosure];
        CGFloat lastX=width, lastY=0;
        double opening[11];
        NSDictionary *mid=nil;
        for(int i=0;i<=10;i++){
            [panel applyDisclosurePhase:i/10.0];
            NSDictionary *moving=panel.pulseProbe;
            assert([moving[@"sourceCount"] isEqual:pulse[@"sourceCount"]]);
            assert([moving[@"measuredRoutes"] isEqual:foldedRoutes]);
            NSDictionary *frame=panel.animationProbe;
            NSArray *mac=frame[@"items"][@"node/Mac"][@"box"];
            assert([frame[@"disclosing"] boolValue]&&mac.count==4);
            CGFloat x=[mac[0] doubleValue], y=[frame[@"summaryY"] doubleValue];
            assert(x<=lastX+.001&&y>=lastY);
            assert(fabs(y-[frame[@"chartHeight"] doubleValue]-([large[@"summaryY"] doubleValue]-[large[@"chartHeight"] doubleValue]))<.01);
            assert([panel.diagnostic[@"disclosureBox"] isEqual:top]);
            lastX=x;lastY=y;
            if(i==0||i==10){
                NSDictionary *target=i==0?small:large;
                assert([frame[@"chartHeight"] isEqual:target[@"chartHeight"]]);
                assert(fabs(x-[target[@"items"][@"node/Mac"][@"box"][0] doubleValue])<.01);
                assert((frame[@"items"][@"node/芯片"]!=nil)==(i==10));
            }
            double amount=[frame[@"disclosurePhase"] doubleValue];
            opening[i]=amount;
            if(i==1)assert([frame[@"outputOpacity"] doubleValue]==0);
            if(i==8)assert(amount>.99 && amount<1);
            if(i==5){
                mid=frame;
                assert(amount>.93 && amount<.98);
                assert([frame[@"outputOpacity"] doubleValue]==1);
                assert(x>[large[@"items"][@"node/Mac"][@"box"][0] doubleValue]);
                assert(x<[small[@"items"][@"node/Mac"][@"box"][0] doubleValue]);
            }
        }
        [panel applyDisclosurePhase:.5];
        assert([panel.animationProbe[@"items"] isEqual:mid[@"items"]]);
        [panel finishDisclosure];
        assert(![panel.animationProbe[@"disclosing"] boolValue]);
        assert([panel.animationProbe[@"chartHeight"] isEqual:large[@"chartHeight"]]);
        panel.expanded=NO;
        [panel beginDisclosure];
        for(int i=0;i<=10;i++){
            [panel applyDisclosurePhase:(10-i)/10.0];
            NSDictionary *moving=panel.pulseProbe;
            assert([moving[@"sourceCount"] isEqual:pulse[@"sourceCount"]]);
            assert([moving[@"measuredRoutes"] isEqual:foldedRoutes]);
            double amount=[panel.animationProbe[@"disclosurePhase"] doubleValue];
            assert(fabs(amount + opening[i] - 1)<.001);
        }
        [panel finishDisclosure];
        panel.expanded=YES;
    }
    NSMutableDictionary *cached=[PFDemos()[@"charging"] mutableCopy];
    cached[@"cachedFrame"]=@YES;
    [panel setReading:cached demoKey:nil];
    [panel beginDisclosure];
    [panel applyDisclosurePhase:.5];
    assert([panel.pulseProbe[@"sourceCount"] intValue]==0);
    assert([panel.pulseProbe[@"measuredRoutes"] count]==0);
    [panel finishDisclosure];
    [panel setReading:PFDemos()[@"charging"] demoKey:nil];
    [panel openChip];
    [panel beginDisclosure];
    [panel applyDisclosurePhase:.6];
    assert([panel.diagnostic[@"height"] doubleValue]<=panel.maximumPanelHeight);
    [panel setReading:PFDemos()[@"battery"] demoKey:nil];
    assert([panel.diagnostic[@"mode"] isEqual:@"charging"]);
    [panel setPulseDisplayed:NO];
    assert(![panel.animationProbe[@"disclosing"] boolValue]);
    assert([panel.diagnostic[@"mode"] isEqual:@"battery"]);
}

// Crossing buttons must clear the previous hover without relying on the old
// tracking area sending an exit event. Include moving labels and fixed controls.
static void collectHoverButtons(NSView *view,NSMutableArray<NSButton *> *buttons){
    if([view respondsToSelector:@selector(pfHovered)])[buttons addObject:(NSButton *)view];
    for(NSView *child in view.subviews)collectHoverButtons(child,buttons);
}
static void verifyHover(PFPanel *p){
    NSMutableArray<NSButton *> *buttons=[NSMutableArray new];
    [p layoutSubtreeIfNeeded];
    collectHoverButtons(p,buttons);
    NSUInteger crossed=0,icons=0;
    for(NSButton *button in buttons){
        if(button.isHiddenOrHasHiddenAncestor||NSIsEmptyRect(button.visibleRect))continue;
        NSPoint center=[button convertPoint:NSMakePoint(NSMidX(button.bounds),NSMidY(button.bounds)) toView:p];
        if([p hitTest:[p convertPoint:center toView:p.superview]]!=button)continue;
        [p updateHoverAtPoint:center];
        for(NSButton *other in buttons){
            assert([[other valueForKey:@"pfHovered"] boolValue]==(other==button));
            id glyph=[other valueForKey:@"graphGlyph"];
            if(glyph)assert([[glyph valueForKey:@"active"] boolValue]==(other==button));
        }
        if([button valueForKey:@"graphGlyph"])icons++;
        crossed++;
    }
    assert(crossed>=12&&icons>=4);
    [p updateHoverAtPoint:NSMakePoint(-1,-1)];
    for(NSButton *button in buttons)assert(![[button valueForKey:@"pfHovered"] boolValue]);
    [p updateHoverAtPoint:NSMakePoint(20,20)];
    [p resetForMenuOpening];
    for(NSButton *button in buttons)assert(![[button valueForKey:@"pfHovered"] boolValue]);
}

static void verifyDetailPages(CGFloat width){
    // Native glass tiles its content when attached to a window. Keep it offscreen.
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,width,720)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    NSView *host=window.contentView;
    PFPanel *p=[[PFPanel alloc] initWithFrame:host.bounds];
    [host addSubview:p];p.maximumPanelHeight=680;
    NSMutableDictionary *r=[PFDemos()[@"charging"] mutableCopy];
    r[@"chipSource"]=@"IOReport · 芯片封装";r[@"dcs"]=@0;r[@"low"]=@NO;
    [p setReading:r demoKey:nil];
    verifyHover(p);
    NSDictionary *home=p.diagnostic;
    assert(![home[@"badgeVisible"] boolValue]);
    [hitBox(p,home[@"powerBox"]) performClick:nil];
    assert([p.diagnostic[@"detailValue"] isEqual:PFPercent(42,0)]);
    [hitBox(p,home[@"powerBox"]) performClick:nil];
    NSButton *gear=hitBox(p,home[@"optionsBox"]);
    assert([gear.accessibilityLabel isEqual:PFL(@"设置")]);
    [gear performClick:nil];
    assert([p.diagnostic[@"choiceRows"][0][0] isEqual:@"language"]);
    assert(![p.diagnostic[@"canGoBack"] boolValue]);
    [hitBox(p,home[@"optionsBox"]) performClick:nil];
    for(int i=0;i<2;i++){
        [hitBox(p,home[@"disclosureBox"]) performClick:nil];
        assert(p.expanded==(i==1));
    }
    NSMutableDictionary *cached=[r mutableCopy];cached[@"cachedFrame"]=@1;
    [p setReading:cached demoKey:nil];
    assert([p.diagnostic[@"badgeVisible"] boolValue]);
    [p setReading:r demoKey:nil];
    for(int i=0;i<2;i++){
        NSDictionary *snapshot=p.diagnostic;
        NSArray *origin=snapshot[@"graphOrigin"],*mac=snapshot[@"geometry"][@"nodes"][@"Mac"][@"box"];
        NSButton *button=hitBox(p,@[@([origin[0] doubleValue]+[mac[0] doubleValue]),
            @([origin[1] doubleValue]+[mac[1] doubleValue]),mac[2],mac[3]]);
        assert(button.tag==PFRailMac&&button.isAccessibilityExpanded==p.expanded);
        assertText(button.toolTip,p.expanded?PFL(@"；点按收起功率去向"):PFL(@"；点按展开功率去向"));
        [button performClick:nil];
        assert(p.expanded==(i==1)&&![p.diagnostic[@"oneInline"] boolValue]);
        assert(button.isAccessibilityExpanded==p.expanded);
        assert(hitBox(p,home[@"disclosureBox"]).isAccessibilityExpanded==p.expanded);
    }
    // Hit the actual text centers used by the renderer, not hand-picked positions.
    NSDictionary *labels=p.animationProbe[@"items"];
    for(NSDictionary *band in p.diagnostic[@"geometry"][@"ribbons"]){
        if(![band[@"showLabel"] boolValue])continue;
        NSArray *at=labels[[@"band/" stringByAppendingString:band[@"key"]]][@"labelTextBoxCenter"];
        assert(at.count==2);
        NSPoint pt=NSMakePoint([home[@"graphOrigin"][0] doubleValue]+[at[0] doubleValue],
                               [home[@"graphOrigin"][1] doubleValue]+[at[1] doubleValue]);
        NSButton *hit=(NSButton *)[p hitTest:[p convertPoint:pt toView:host]];
        assert([hit isKindOfClass:NSButton.class]&&hit.tag==[band[@"detailRail"] integerValue]);
        [hit performClick:nil];
        if(hit.tag==PFRailMac){
            assert(!p.expanded&&![p.diagnostic[@"oneInline"] boolValue]);
            [p simulateDisclosureClick];
            assert(p.expanded);
        }else{
            assert([p.diagnostic[@"oneInline"] boolValue]);
            [hit performClick:nil];assert(![p.diagnostic[@"oneInline"] boolValue]);
        }
    }
    [p simulateNodeClick:PFRailChip];
    NSDictionary *d=p.diagnostic;
    assert([d[@"canCloseDetail"] boolValue]&&![d[@"canGoBack"] boolValue]);
    assert([d[@"detailValue"] isEqual:PFWatts(17.43)]&&[d[@"detailScrollMax"] doubleValue]==0);
    assert([d[@"inlineRows"] count]==5&&[d[@"inlineRows"][0][0] isEqual:@"CPU"]);
    assert(!hasDetail(d,PFL(@"芯片合计"))&&!hasDetail(d,PFL(r[@"chipSource"])));
    assert(fabs([d[@"detailAlignment"][0][@"fraction"] doubleValue]-12.2/17.43)<1e-6);
    assert([d[@"detailAlignment"][4][@"fraction"] isEqual:@0]); // known zero is not missing
    for(NSDictionary *row in d[@"detailAlignment"]){
        assert([row[@"left"][@"lines"] intValue]==1&&[row[@"right"][@"lines"] intValue]==1);
        assert([row[@"share"][@"lines"] intValue]==1);
    }
    r[@"chip"]=@10;
    [p setReading:r demoKey:nil];
    assert(p.diagnostic[@"detailAlignment"][0][@"fraction"]==NSNull.null);
    assert(hasDetail(p.diagnostic,@"CPU"));
    r[@"chipComplete"]=@NO;
    [p setReading:r demoKey:nil];
    assert([p.diagnostic[@"detailValue"] hasPrefix:@"≥ "]);
    assert(p.diagnostic[@"detailAlignment"][1][@"fraction"]==NSNull.null);
    [p setReading:PFDemos()[@"missingChip"] demoKey:nil];
    assert([p.diagnostic[@"inlineRows"] count]==1&&!hasDetail(p.diagnostic,@"GPU"));
    [p layoutSubtreeIfNeeded];[window displayIfNeeded];
    NSArray *close=p.diagnostic[@"closeBox"],*origin=p.diagnostic[@"detailOrigin"];
    NSPoint x=NSMakePoint([origin[0] doubleValue]+[close[0] doubleValue]+[close[2] doubleValue]/2,
        [origin[1] doubleValue]+[close[1] doubleValue]+[close[3] doubleValue]/2);
    NSButton *closeButton=(NSButton *)[p hitTest:[p convertPoint:x toView:host]];
    assert([closeButton isKindOfClass:NSButton.class]&&[closeButton.accessibilityLabel isEqual:PFL(@"收起明细")]);
    [closeButton performClick:nil];assert(![p.diagnostic[@"oneInline"] boolValue]);
    [p setReading:PFDemos()[@"charging"] demoKey:nil];
    [p simulateNodeClick:PFRailCharge];
    assert(hasDetail(p.diagnostic,PFL(@"充电功率"))&&hasDetail(p.diagnostic,PFL(@"预计充满")));
    assert([p.diagnostic[@"detailValue"] isEqual:PFPercent(42,0)]);
    [p setReading:PFDemos()[@"reference2"] demoKey:nil];
    assert(hasDetail(p.diagnostic,PFL(@"放电功率"))&&!hasDetail(p.diagnostic,PFL(@"预计充满")));
    [p setReading:PFDemos()[@"dualAdapter"] demoKey:nil];
    [p openInputs];
    assert([p.diagnostic[@"inlineRows"][0][1] isEqual:PFL(@"系统选用")]);
    assert([p.diagnostic[@"inlineRows"][1][0] isEqual:@"70W USB-C Power Adapter"]);
    [p setReading:PFDemos()[@"battery"] demoKey:nil];
    assert([p.diagnostic[@"inlineRows"] count]==1&&hasDetail(p.diagnostic,PFL(@"未连接外接电源。")));
    [p simulateNodeClick:PFRailOther];
    assert(hasDetail(p.diagnostic,PFL(@"已计量合计")));
    for(NSNumber *key in @[@(PFRailDisplay),@(PFRailUSB),@(PFRailWiFi)]){
        [p simulateNodeClick:key.unsignedIntegerValue];
        assert(!hasDetail(p.diagnostic,PFL(@"实际功率"))&&hasDetail(p.diagnostic,PFL(@"整机占比")));
    }
    [p simulateOptionAction:@"close"];
    [p setReading:PFDemos()[@"chargeOutputConflict"] demoKey:nil];
    [p simulateNodeClick:PFRailMac];
    assert(!p.expanded&&![p.diagnostic[@"oneInline"] boolValue]);
    [p simulateDisclosureClick];
    assert(p.expanded);
    [p setReading:PFDemos()[@"idle"] demoKey:nil];
    NSUInteger i=0;
    for(NSArray *box in p.diagnostic[@"summaryBoxes"]){
        NSPoint center=NSMakePoint([box[0] doubleValue]+[box[2] doubleValue]/2,[box[1] doubleValue]+[box[3] doubleValue]/2);
        NSButton *hit=(NSButton *)[p hitTest:[p convertPoint:center toView:host]];
        assert([hit isKindOfClass:NSButton.class]&&hit.accessibilityLabel.length);
        [hit performClick:nil];
        assert([p.diagnostic[@"canCloseDetail"] boolValue]&&hit.isAccessibilityExpanded);
        if(i==1)assert([p.diagnostic[@"detailValue"] isEqual:PFPercent(80,0)]);
        [hit performClick:nil];assert(![p.diagnostic[@"oneInline"] boolValue]);
        i++;
    }
    assert(i==3);
    [p setReading:@{@"chip":@123.45,@"system":@290,@"display":@99.99,@"usb":@114.0} demoKey:nil];
    for(NSNumber *rail in @[@(PFRailDisplay),@(PFRailChip),@(PFRailUSB)]){
        [p simulateNodeClick:rail.unsignedIntegerValue];
        assert([p.diagnostic[@"detailTitleAlignment"][@"lines"] intValue]==1);
    }
    [p setReading:PFDemos()[@"acOnly"] demoKey:nil];
    [p simulateOptionsClick];
    assert([p.diagnostic[@"choiceRows"] count]==3);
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
        if([language isEqual:@"zh-Hans"])verifyDisclosure(width.doubleValue);
        verifyDetailPages(width.doubleValue);
        PFPanel *panel=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,width.doubleValue,420)];
        panel.maximumPanelHeight=380;
        for(NSString *fixture in @[@"dualAdapter",@"dualUnresolved",@"charging",@"battery",@"hybrid",@"full",
                         @"idle",@"chargePending",@"microCharge",@"transition",@"invalidTelemetry",@"noSystem",
                         @"acOnly",@"trueZero",@"reference1",@"reference2",@"partialChip",@"missingChip"]){
            NSDictionary *d=PFDemos()[fixture];
            verifyLayout(panel,d,fixture);
            PFFlow f=PFCompute(d);
            assert(!isfinite(f.system)||[panel.diagnostic[@"centerReadout"] isEqual:PFCenterWatts(f.system)]);
        }
        verifyLayout(panel,PFDemos()[@"acOnly"],nil);
        NSDictionary *desktop=panel.diagnostic;
        assert(desktop[@"geometry"][@"nodes"][@"交流电源"]&&!desktop[@"geometry"][@"nodes"][@"适配器"]);
        NSArray *sourceCues=[desktop[@"pulse"][@"nodeCues"] filteredArrayUsingPredicate:
           [NSPredicate predicateWithFormat:@"role == %@",@"input"]];
        assert(sourceCues.count==1&&[sourceCues.firstObject[@"id"] isEqual:@"交流电源"]);
        assert([desktop[@"pulse"][@"eligibleInputs"] isEqual:@[@"适配器→Mac"]]);
        verifyLayout(panel,@{},nil);
        NSMutableDictionary *d=[PFDemos()[@"dualAdapter"] mutableCopy];
        d[@"wifi"]=@2.25;d[@"temp"]=@18.5;d[@"minutes"]=@61;
        verifyLayout(panel,d,nil);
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
            [panel setReading:live demoKey:nil];
            assert([panel.diagnostic[@"detailSource"] isEqual:PFL(source)]);
            assertText(panel.diagnostic[@"ledgerText"],PFL(source));
            assert(!hasDetail(panel.diagnostic,PFL(source)));
            if(![language isEqual:@"zh-Hans"])assert(![panel.diagnostic[@"ledgerText"] containsString:source]);
        }
        [panel setReading:d demoKey:nil];
        for(NSString *fixture in @[@"charging",@"dualAdapter"]){
            BOOL derived=PFCompute(PFDemos()[fixture]).derived;
            assert(derived==[fixture isEqual:@"charging"]);
            [panel setReading:PFDemos()[fixture] demoKey:nil];
            [panel resetForMenuOpening];
            [panel openInputs];
            assert(!hasDetail(panel.diagnostic,PFL(@"输入采样差额")));
            NSString *line=PFLFormat(@"%@：%@",PFL(@"输入采样差额"),derived?@"—":PFWatts(0));
            assertText(panel.diagnostic[@"ledgerText"],line);
        }
        [panel resetForMenuOpening];
        // Opening steps through cached and warming frames without changing height.
        [panel setReading:d demoKey:nil];
        NSNumber *settled=panel.diagnostic[@"height"];
        for(NSString *flag in @[@"cachedFrame",@"warmingChip"]){
            NSMutableDictionary *early=[d mutableCopy];early[flag]=@YES;
            [panel setReading:early demoKey:nil];
            assert([panel.diagnostic[@"height"] isEqual:settled]&&![panel.diagnostic[@"notes"] length]);
        }
        panel.welcome=PFL(@"PowerSankey 在菜单栏运行，点这个图标随时打开。");
        assert([panel.diagnostic[@"notes"] isEqual:panel.welcome]);panel.welcome=nil;
        [panel setReading:d demoKey:nil];
        assert([panel.diagnostic[@"height"] isEqual:settled]);
        {
            NSString *message=PFL(@"登录项设置失败");
            [panel flash:message];
            assert([panel.diagnostic[@"readMode"] isEqual:message]&&[panel.diagnostic[@"modeTextFits"] boolValue]);
        }
        [panel resetForMenuOpening];
        __block int logins=0;__block BOOL told=NO;
        panel.toggleLogin=^{logins++;};panel.expansionChanged=^(BOOL open){told=!open;};
        [panel simulateOptionsClick];
        assert([panel.diagnostic[@"choiceRows"] count]==3);
        [panel simulateOptionAction:@"login"];assert(logins==0); // hidden before macOS 13
        for(NSNumber *state in @[@(PFLoginOff),@(PFLoginOn),@(PFLoginNeedsApproval)]){
            panel.loginItem=state.integerValue;
            NSDictionary *info=panel.diagnostic;
            assert([info[@"choiceRows"] count]==4&&[info[@"optionsExposedAX"] intValue]==4);
            assert([info[@"choiceRows"][0][0] isEqual:@"language"]);
            assert([info[@"choiceRows"][3][0] isEqual:@"quit"]);
            NSDictionary *row=info[@"optionAX"][1];
            assert([row[@"key"] isEqual:@"login"]);
            if(state.integerValue==PFLoginNeedsApproval)
                assert([row[@"label"] isEqual:PFL(@"登录时启动 · 待系统允许")]);
            else {
                assert([row[@"value"] boolValue]==(state.integerValue==PFLoginOn));
                assert([row[@"box"][2] doubleValue]>0);
            }
            [panel simulateOptionAction:@"login"];
            panel.loginItem=state.integerValue; // reconcile a declined change
            if(state.integerValue!=PFLoginNeedsApproval)
                assert([panel.diagnostic[@"optionAX"][1][@"value"] boolValue]==(state.integerValue==PFLoginOn));
        }
        assert(logins==3);panel.loginItem=PFLoginUnavailable;
        [panel simulateNodeClick:PFRailMac];
        assert(told&&!panel.expanded&&[panel.diagnostic[@"choiceRows"][0][0] isEqual:@"language"]);
        [panel simulateDisclosureClick];
        assert(panel.expanded&&!told);
        [panel simulateNodeClick:PFRailMac];[panel resetForMenuOpening];
        assert(told&&!panel.expanded); // the choice outlives closing the panel
        panel.expanded=YES;panel.toggleLogin=nil;panel.expansionChanged=nil;
        [panel setReading:d demoKey:nil];
        [panel simulateNodeClick:PFRailOther];
        NSDictionary *detail=panel.diagnostic;
        assert([detail[@"detailClipRounded"] boolValue]);
        assert([detail[@"detailScrollMax"] doubleValue]>0);
        [panel scrollDetailToEndForAudit];
        assert([panel.diagnostic[@"detailLastRowVisible"] boolValue]);
        [panel resetForMenuOpening];[panel simulateOptionsClick];
        [panel scrollDetailToEndForAudit];
        assert([panel.diagnostic[@"detailLastRowVisible"] boolValue]);
        panel.maximumPanelHeight=680;
        [panel setReading:d demoKey:nil];
        NSArray *rootRows=panel.diagnostic[@"choiceRows"];
        NSMutableArray *keys=[NSMutableArray new];
        for(NSArray *row in rootRows)[keys addObject:row[0]];
        assert(([keys isEqual:@[@"language",@"update",@"quit"]]));
        assert([panel.diagnostic[@"detailScrollMax"] doubleValue]==0);
        assert([panel.diagnostic[@"optionsExposedAX"] intValue]==3);
        NSArray *controls=panel.diagnostic[@"optionAX"];
        assert([controls[0][@"box"][1] doubleValue]<[controls[1][@"box"][1] doubleValue]);
        assert([controls[0][@"box"][0] isEqual:controls[1][@"box"][0]]);
        __block int actions=0;
        panel.updateAction=^{actions++;};
        for(PFUpdateStatus state=PFUpdateIdle;state<=PFUpdateInstallFailed;state++){
            [panel setUpdateStatus:state version:@"1.10.20" received:state==PFUpdateVerifying?987336:493668 total:987336];
            NSDictionary *info=panel.diagnostic;
            NSDictionary *update=info[@"optionAX"][1];
            if(state==PFUpdateDownloading){
                assert([update[@"downloadFraction"] doubleValue]==.5);
                assert([update[@"value"] isEqual:@"494 / 987 KB"]);
                assert([update[@"label"] containsString:@"50"]);
                [panel simulateOptionAction:@"language"];
                for(NSDictionary *row in panel.diagnostic[@"optionAX"])assert(row[@"downloadFraction"]==NSNull.null);
                [panel simulateOptionAction:@"back"];
                assert([panel.diagnostic[@"optionAX"][1][@"downloadFraction"] doubleValue]==.5);
            }else if(state==PFUpdateVerifying){
                assert([update[@"downloadFraction"] doubleValue]==1);
                assert([update[@"value"] isEqual:@"987 KB"]);
            }else{
                assert(update[@"downloadFraction"]==NSNull.null);
                assert([update[@"value"] isEqual:state==PFUpdateAvailable?@"1.10.20 · 987 KB":@"1.10.20"]);
            }
            for(NSDictionary *row in info[@"optionAX"])
                assert([row[@"prominent"] boolValue]==((state==PFUpdateAvailable||state==PFUpdateReady)&&[row[@"key"] isEqual:@"update"]));
            assert([info[@"detailAlignment"][1][@"left"][@"lines"] intValue]==1);
            if(state==PFUpdateReady){
                assert([info[@"choiceRows"][1][1] isEqual:PFL(@"安装并重启")]);
                [panel simulateOptionAction:@"update"];assert(actions==2);
            }
            if(state==PFUpdateAvailable){
                assert([info[@"choiceRows"][1][1] isEqual:PFL(@"下载新版")]);
                assert([hitBox(panel,info[@"optionsBox"]).accessibilityLabel containsString:@"1.10.20"]);
                [panel simulateOptionAction:@"language"];
                for(NSDictionary *row in panel.diagnostic[@"optionAX"])assert(![row[@"prominent"] boolValue]);
                [panel simulateOptionAction:@"back"];
                assert([panel.diagnostic[@"optionAX"][1][@"prominent"] boolValue]);
                [panel simulateOptionAction:@"update"];assert(actions==1);
            }
        }
        [panel setUpdateStatus:PFUpdateDownloading version:@"1.1.0" received:25000000 total:50000000];
        assert([panel.diagnostic[@"optionAX"][1][@"value"] isEqual:@"25.0 / 50.0 MB"]);
        assert([panel.diagnostic[@"detailAlignment"][1][@"left"][@"lines"] intValue]==1);
        [panel setUpdateStatus:PFUpdateIdle version:@"1.1.0" received:0 total:0];
        panel.updateAction=nil;
        CGFloat normalHeight=[panel.diagnostic[@"height"] doubleValue];
        for(NSDictionary *row in panel.diagnostic[@"detailAlignment"])assert([row[@"left"][@"lines"] intValue]==1);
        panel.expanded=NO;
        [panel setReading:PFDemos()[@"acOnly"] demoKey:nil];
        assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        panel.expanded=YES;
        [panel setReading:d demoKey:nil];
        [panel simulateOptionAction:@"language"];
        NSArray *rows=panel.diagnostic[@"choiceRows"];
        assert(rows.count==4&&[rows[0][0] isEqual:@"lang:system"]);
        assert([rows[1][1] isEqual:@"简体中文"]&&[rows[2][1] isEqual:@"繁體中文"]&&[rows[3][1] isEqual:@"English"]);
        NSString *to=[language isEqual:@"en"]?@"zh-Hant":@"en";
        __block int menuChanges=0;
        panel.languageChanged=^{menuChanges++;};
        [panel simulateOptionAction:[@"lang:" stringByAppendingString:to]];
        NSDictionary *after=panel.diagnostic;
        assert(menuChanges==1 && [after[@"locale"] isEqual:to] && [after[@"languageOverride"] isEqual:to]);
        assertText(after[@"ledgerText"],PFL(@"PowerSankey · 完整功率明细"));
        assert([after[@"meterAX"] isEqual:PFL(@"电池电量")]);
        assert([after[@"geometry"] isEqual:canvas]);
        assert([after[@"optionAX"][0][@"value"] isEqual:PFLanguageName(to)]);
        [panel simulateOptionAction:@"language"];
        NSUInteger selections=0;
        for(NSDictionary *a in panel.diagnostic[@"optionAX"]){
            assert([a[@"role"] isEqual:NSAccessibilityButtonRole]);
            if([a[@"selected"] boolValue]){
                selections++;
                assert([a[@"label"] isEqual:PFLanguageName(to)]&&[a[@"value"] isEqual:PFL(@"当前语言")]);
            }
        }
        assert(selections==1);
        [panel simulateOptionAction:@"lang:system"];
        assert(menuChanges==2 && [panel.diagnostic[@"locale"] isEqual:language]);
        assert(![panel.diagnostic[@"canGoBack"] boolValue]);
        [panel simulateOptionAction:@"language"];
        assert([panel.diagnostic[@"canGoBack"] boolValue]);
        [panel simulateOptionAction:@"back"];
        assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        for(NSString *removed in @[@"pause",@"copy",@"details",@"settings"]){
            [panel simulateOptionAction:removed];
            assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        }
        [panel simulateOptionAction:@"examples"]; // absent from the normal menu
        assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        [panel simulateOptionsClick];
        [panel toggleOptionsWithModifiers:NSEventModifierFlagOption];
        [panel setReading:d demoKey:nil];
        assert([panel.diagnostic[@"height"] doubleValue]>normalHeight);
        assert([panel.diagnostic[@"choiceRows"][0][0] isEqual:@"examples"]);
        [panel simulateOptionAction:@"examples"];
        assert([panel.diagnostic[@"choiceRows"] count]==PFDemoOrder().count+3);
        [panel scrollDetailToEndForAudit];
        assert([panel.diagnostic[@"detailLastRowVisible"] boolValue]);
        [panel simulateOptionAction:@"back"];
        assert([panel.diagnostic[@"detailTopTolerance"] doubleValue]==0);
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==rootRows.count+1);
        [panel simulateOptionsClick];[panel simulateOptionsClick];
        assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==rootRows.count);
        [panel simulateOptionsClick];[panel toggleOptionsWithModifiers:NSEventModifierFlagOption];
        __block NSString *chosen=nil;
        panel.chooseDemo=^(NSString *key){chosen=key;};
        [panel simulateOptionAction:@"examples"];[panel simulateOptionAction:@"demo:reference2"];
        assert([chosen isEqual:@"reference2"]);
        [panel setReading:PFDemos()[chosen] demoKey:chosen];
        [panel simulateOptionsClick];
        assert([panel.diagnostic[@"choiceRows"] count]==rootRows.count+1);
        assert([panel.diagnostic[@"choiceRows"][0][0] isEqual:@"live"]);
        [panel simulateOptionAction:@"live"];
        assert(!chosen);
        __block int quits=0;
        panel.quitApp=^{quits++;};
        [panel setReading:d demoKey:nil];[panel simulateOptionsClick];
        assert([panel.diagnostic[@"choiceRows"] isEqual:rootRows]);
        [panel simulateOptionAction:@"quit"];assert(quits==1);
        [panel simulateOptionsClick];
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==0);
        [panel simulateOptionsClick];[panel simulateOptionAction:@"language"];
        [panel resetForMenuOpening];
        assert([panel.diagnostic[@"optionsExposedAX"] unsignedIntegerValue]==0);
        assert(!panel.window); // AppKit production view, no popup or input.
      }
    }
    PFTestLocalization(root,@[@"en"],@"ar_EG@numbers=arab",@"system");
    PFPanel *arabic=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,290,420)];
    arabic.expanded=NO;
    verifyLayout(arabic,PFDemos()[@"dualAdapter"],nil);
    NSDictionary *collapsed=arabic.diagnostic[@"geometry"];
    assert(collapsed[@"nodes"][@"Mac"]&&!collapsed[@"nodes"][@"芯片"]);
    assert([arabic.diagnostic[@"percent"] isEqual:PFPercent(68,0)]);
    assert([PFWatts(27.60) isEqual:@"٢٧٫٦٠ W"]);
    assert([arabic.diagnostic[@"centerReadout"] isEqual:@"٢٨ W"]);
    puts("Localization: 3 languages × 2 widths, locale menu, stable IDs, AC-only source cue, Arabic digits, layout/scroll/AX data OK");
 }
}
