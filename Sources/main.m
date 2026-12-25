#import "StatusGlyph.h"
#import "Localization.h"
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#import <dispatch/dispatch.h>
#import "GlassPanel.h"
#import "UpdateInstaller.h"
#import "Sampler.h"

// A recent whole frame may be shown while the fresh chip counter window warms.
 // It must match a current, independently read power topology; no old chip
 // measurement is ever folded into a newly computed remainder.
static BOOL samePowerContext(NSDictionary *a,NSDictionary *b){
    for(NSString *k in @[@"present",@"plugged",@"charging"]){
        double x=PFValue(a,k),y=PFValue(b,k);
        if(!isfinite(x)||!isfinite(y)||x!=y)return NO;
    }
    if(![PFAdapterSources(a) isEqual:PFAdapterSources(b)])return NO;
    double x=PFValue(a,@"battery"),y=PFValue(b,@"battery");
    if(!isfinite(x)||!isfinite(y))return NO;
    return (x>=.12?1:x<=-.12?-1:0)==(y>=.12?1:y<=-.12?-1:0)
        && PFValue(b,@"sourceTransition")!=1;
}
static NSString *const PFCollapsedKey=@"PowerSankeyCollapsed",*const PFWelcomedKey=@"PowerSankeyWelcomed";
// A transient NSPopover attached to an NSStatusBarWindow can hold the
// menu-bar/space presentation. An explicitly non-activating panel never
// becomes key/main or asks AppKit to adopt the current full-screen space.
@interface PFStatusPanel : NSPanel
@end
@implementation PFStatusPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

static const NSEventMask PFOutsideMouseMask=NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskOtherMouseDown;
static OSStatus PFEscape(EventHandlerCallRef call,EventRef event,void *owner){
    (void)call;
    EventHotKeyID k={0}; if(GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof k,NULL,&k)!=noErr
        || k.signature!='PFES' || k.id!=1) return eventNotHandledErr;
    id app=(__bridge id)owner;
    [app performSelectorOnMainThread:@selector(dismissEscape:) withObject:nil waitUntilDone:NO];
    return noErr;
}
@interface PFApp : NSObject <NSApplicationDelegate>
@end
@implementation PFApp {
    NSStatusItem *_status;
    PFStatusPanel *_popup;
    NSVisualEffectView *_backdrop;
    id _localMonitor,_globalMonitor;
    BOOL _observingVisibility;
    pid_t _foregroundAtOpen;
    EventHotKeyRef _escapeKey;
    EventHandlerRef _escapeHandler;
    PFPanel *_panel;
    PFUpdateChecker *_updates;
    dispatch_queue_t _worker;
    PFSampler *_sampler;
    NSDictionary *_last,*_lastComplete;
    double _startedAt;
    BOOL _waitingFirst,_warmQueued,_warmNeeded,_alignmentQueued;
    NSTimer *_timer;
    dispatch_source_t _trace;
    NSString *_demo;
    NSUInteger _generation;
    BOOL _inFlight;
    CGFloat _panelWidth;
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    _worker=dispatch_queue_create("local.powersankey.sensors",DISPATCH_QUEUE_SERIAL);
    _last=@{};
    _status=[NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSStatusBarButton *button=_status.button;
    [self refreshStatusCopy];
    button.target=self; button.action=@selector(statusClick:);
    [button sendActionOn:NSEventMaskLeftMouseUp];
    _panelWidth=PFPanelWidth;
    _panel=[[PFPanel alloc] initWithFrame:NSMakeRect(0,0,_panelWidth,PFPanelHeight)];
    __weak typeof(self) weakSelf=self;
    _panel.chooseDemo=^(NSString *key) { [weakSelf choose:key]; };
    _panel.quitApp=^{ [NSApp terminate:nil]; };
    _panel.languageChanged=^{ [weakSelf refreshStatusCopy]; };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(localeChanged:) name:NSCurrentLocaleDidChangeNotification object:nil];
    NSRect box=NSMakeRect(0,0,_panelWidth,NSHeight(_panel.frame));
    _popup=[[PFStatusPanel alloc] initWithContentRect:box styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
                     backing:NSBackingStoreBuffered defer:NO];
    _popup.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary|
                              NSWindowCollectionBehaviorTransient|NSWindowCollectionBehaviorIgnoresCycle;
    _popup.level=NSStatusWindowLevel;
    _popup.becomesKeyOnlyIfNeeded=YES;_popup.hidesOnDeactivate=NO;
    _popup.opaque=NO;_popup.backgroundColor=NSColor.clearColor;_popup.hasShadow=YES;_popup.releasedWhenClosed=NO;
    _popup.title=@"PowerSankey";
    _backdrop=[[NSVisualEffectView alloc] initWithFrame:box];
    _backdrop.material=NSVisualEffectMaterialPopover;
    _backdrop.blendingMode=NSVisualEffectBlendingModeBehindWindow;
    _backdrop.state=NSVisualEffectStateActive;
    _backdrop.wantsLayer=YES;_backdrop.layer.cornerRadius=17;_backdrop.layer.masksToBounds=YES;
    _popup.contentView=_backdrop;
    _panel.frame=_backdrop.bounds;
    _panel.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [_backdrop addSubview:_panel];
    _panel.heightChanged=^(CGFloat height){[weakSelf resizePanel:height];};
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(woke:) name:NSWorkspaceDidWakeNotification object:nil];
    _panel.expanded=![NSUserDefaults.standardUserDefaults boolForKey:PFCollapsedKey];
    _panel.expansionChanged=^(BOOL expanded){[NSUserDefaults.standardUserDefaults setBool:!expanded forKey:PFCollapsedKey];};
    _panel.toggleLogin=^{[weakSelf toggleLogin];};
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"PFReleaseVersion"];
    _updates=[[PFUpdateChecker alloc] initWithVersion:version defaults:NSUserDefaults.standardUserDefaults];
    __weak PFPanel *panel=_panel;
    _updates.changed=^(PFUpdateStatus status,NSString *number,int64_t received,int64_t total){
        [panel setUpdateStatus:status version:number received:received total:total];
    };
    _updates.quitForUpdate=^{[NSApp terminate:nil];};
    __weak PFUpdateChecker *updates=_updates;
    _panel.updateAction=^{[updates performAction];};
    [_panel setUpdateStatus:PFUpdateIdle version:version received:0 total:0];
    [_updates checkIfNeeded];
    [self render];
    if(![NSUserDefaults.standardUserDefaults boolForKey:PFWelcomedKey])
        // Let the status item settle first, so the panel opens beneath it.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf welcome];});
}
// A menu-bar app has no window of its own: show a new user, once, where it lives.
- (void)welcome {
    if(_popup.isVisible)return;
    _panel.welcome=PFL(@"PowerSankey 在菜单栏运行，点这个图标随时打开。");
    [self openPanel:nil];
    if(_popup.isVisible)[NSUserDefaults.standardUserDefaults setBool:YES forKey:PFWelcomedKey];
    else _panel.welcome=nil;
}
- (void)refreshLoginItem {
    if(@available(macOS 13.0,*)){
        __weak typeof(self) weakSelf=self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            SMAppServiceStatus status=SMAppService.mainAppService.status;
            dispatch_async(dispatch_get_main_queue(),^{
                PFApp *app=weakSelf;if(!app)return;
                app->_panel.loginItem=status==SMAppServiceStatusEnabled?PFLoginOn:
                    status==SMAppServiceStatusRequiresApproval?PFLoginNeedsApproval:PFLoginOff;
            });
        });
    }
}
- (void)toggleLogin {
    if(@available(macOS 13.0,*)){
        SMAppService *service=SMAppService.mainAppService;
        // Only the user can lift a block set in System Settings.
        if(service.status==SMAppServiceStatusRequiresApproval){[SMAppService openSystemSettingsLoginItems];return;}
        NSError *error=nil;
        BOOL done=service.status==SMAppServiceStatusEnabled?[service unregisterAndReturnError:&error]:[service registerAndReturnError:&error];
        if(!done&&service.status!=SMAppServiceStatusRequiresApproval)[_panel flash:PFL(@"登录项设置失败")];
        [self refreshLoginItem];
    }
}
- (void)refreshStatusCopy {
    NSStatusBarButton *button=_status.button;
    button.image=PFStatusBarGlyph();
    button.image.accessibilityDescription=PFL(@"功率流");
    button.toolTip=PFL(@"功率流 · 查看 Mac 功率分配");
    [button setAccessibilityLabel:PFL(@"功率流 · 查看 Mac 功率分配")];
}
- (void)localeChanged:(NSNotification *)notification {
    (void)notification;
    dispatch_async(dispatch_get_main_queue(),^{
        PFRefreshLocalization();
        [self refreshStatusCopy];
        [self render];
    });
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    (void)sender; (void)visible;
    [self openPanel:nil]; return YES;
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [self dismissPanel:@"termination"];
    [self stopSampling];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSCurrentLocaleDidChangeNotification object:nil];
}
- (NSRect)anchorFrame {
    NSStatusBarButton *b=_status.button;
    return b.window?[b.window convertRectToScreen:[b convertRect:b.bounds toView:nil]]:NSZeroRect;
}
- (void)statusClick:(id)sender {
    (void)sender;
    if(_popup.isVisible)[self dismissPanel:@"status-toggle"];
    else [self openPanel:nil];
}
- (void)positionPanelWithHeight:(CGFloat)height {
    NSRect anchor=[self anchorFrame];
    NSScreen *screen=_status.button.window.screen ?: NSScreen.mainScreen;
    if(!screen)return;
    NSRect s=screen.frame;
    CGFloat w=_panelWidth;
    CGFloat x=NSMidX(anchor)-w*.5;
    x=MAX(NSMinX(s)+8,MIN(x,NSMaxX(s)-w-8));
    CGFloat top=NSMinY(anchor)-6; // leave the menu-bar activation strip behind us
    if(NSIsEmptyRect(anchor))top=NSMaxY(s)-33;
    CGFloat y=MAX(NSMinY(s)+8,top-height);
    [_popup setFrame:NSMakeRect(round(x),round(y),w,height) display:_popup.isVisible];
}
- (void)updateDetailHeightLimit {
    NSRect anchor=[self anchorFrame];
    NSScreen *screen=_status.button.window.screen ?: NSScreen.mainScreen;
    if(!screen)return;
    CGFloat top=NSIsEmptyRect(anchor)?NSMaxY(screen.frame)-33:NSMinY(anchor)-6;
    CGFloat usable=MAX(0,MIN(NSMaxY(screen.frame),top)-NSMinY(screen.visibleFrame)-8);
    _panel.maximumPanelHeight=usable;
}
- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    (void)notification;
    if(!_popup.isVisible)return;
    [self realign];
    // The menu bar re-lays out its items shortly after the display change.
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weakSelf realign];});
}
- (void)realign {
    if(!_popup.isVisible)return;
    [self updateDetailHeightLimit];
    [self render];
    [self positionPanelWithHeight:NSHeight(_panel.frame)];
}
- (void)resizePanel:(CGFloat)height {
    [self positionPanelWithHeight:height];
    [_panel setFrameSize:NSMakeSize(_panelWidth,height)];
}
- (void)outsideMouse:(NSEvent *)e isLocal:(BOOL)local {
    if(!_popup.isVisible)return;
    NSWindow *owner=local?e.window:nil;
    if(owner==_popup)return;
    NSPoint p=owner?[owner convertPointToScreen:e.locationInWindow]:NSEvent.mouseLocation;
    // The system forwards a real status-button mouse-down to the global
    // monitor before AppKit sends our local mouse-up action. Let the entire
    // left-click reach statusClick: to toggle once; closing on down would
    // make the up action immediately reopen the panel.
    if(e.type==NSEventTypeLeftMouseDown && (!local || owner==_status.button.window) &&
       NSPointInRect(p,[self anchorFrame]))return;
    if(!owner&&NSPointInRect(p,_popup.frame))return;
    [self dismissPanel:local?@"outside-local":@"outside-global"];
}
- (void)installVisibilityGuards {
    if(_observingVisibility)return;
    _observingVisibility=YES;
    _foregroundAtOpen=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    __weak typeof(self) weakSelf=self;
    _localMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:PFOutsideMouseMask|NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event){
        if(event.type==NSEventTypeKeyDown){
            if(event.keyCode==kVK_Escape){[weakSelf dismissPanel:@"escape-local"];return nil;}
        }else [weakSelf outsideMouse:event isLocal:YES];
        return event; // the outside click still reaches the target app/window
    }];
    // Only mouse downs, and only while the panel exists. Global keyboard
    // monitoring / Input Monitoring permission are not used.
    _globalMonitor=[NSEvent addGlobalMonitorForEventsMatchingMask:PFOutsideMouseMask handler:^(NSEvent *event){
        [weakSelf outsideMouse:event isLocal:NO];
    }];
    NSNotificationCenter *nc=NSWorkspace.sharedWorkspace.notificationCenter;
    [nc addObserver:self selector:@selector(frontChanged:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [nc addObserver:self selector:@selector(spaceChanged:) name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    // An exact, temporary Escape hot key, not a keyboard event monitor or tap.
    // It gives a non-key window its standard cancel action without taking focus.
    EventTypeSpec spec={kEventClassKeyboard,kEventHotKeyPressed};
    if(InstallEventHandler(GetApplicationEventTarget(),PFEscape,1,&spec,(__bridge void *)self,&_escapeHandler)==noErr){
        EventHotKeyID token={'PFES',1};
        if(RegisterEventHotKey(kVK_Escape,0,token,GetApplicationEventTarget(),0,&_escapeKey)!=noErr){
            RemoveEventHandler(_escapeHandler);_escapeHandler=NULL;_escapeKey=NULL;
        }
    }
}
- (void)removeVisibilityGuards {
    if(_localMonitor){[NSEvent removeMonitor:_localMonitor];_localMonitor=nil;}
    if(_globalMonitor){[NSEvent removeMonitor:_globalMonitor];_globalMonitor=nil;}
    if(_escapeKey){UnregisterEventHotKey(_escapeKey);_escapeKey=NULL;}
    if(_escapeHandler){RemoveEventHandler(_escapeHandler);_escapeHandler=NULL;}
    NSNotificationCenter *nc=NSWorkspace.sharedWorkspace.notificationCenter;
    [nc removeObserver:self name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [nc removeObserver:self name:NSWorkspaceActiveSpaceDidChangeNotification object:nil];
    _observingVisibility=NO;
}
- (void)frontChanged:(NSNotification *)n {
    NSRunningApplication *app=n.userInfo[NSWorkspaceApplicationKey];
    if(app&&app.processIdentifier!=_foregroundAtOpen)[self dismissPanel:@"app-switch"];
}
- (void)spaceChanged:(NSNotification *)n {(void)n;[self dismissPanel:@"space-switch"];}
- (void)dismissEscape:(id)sender {(void)sender;[self dismissPanel:@"escape-hotkey"];}
- (void)dismissPanel:(NSString *)why {
    if(!_popup.isVisible&&!_observingVisibility)return;
    (void)why;
    [self removeVisibilityGuards];
    [_panel setPulseDisplayed:NO];
    [_popup orderOut:nil];
    [self stopSampling];_demo=nil;
    _last=@{};
    _panel.welcome=nil;
    [_panel resetForMenuOpening];
}
- (void)openPanel:(id)sender {
    (void)sender;
    if(_popup.isVisible || !_status.button.window) return;
    _waitingFirst=YES;_warmQueued=NO;_warmNeeded=NO;_alignmentQueued=NO;
    if(!_demo)_last=[self previousFrame];
    [self refreshLoginItem];
    [_updates checkIfNeeded];
    [self updateDetailHeightLimit];
    [self render];
    [self positionPanelWithHeight:NSHeight(_panel.frame)];
    [_popup orderFrontRegardless];
    if(!_popup.isVisible)return;
    [_panel setPulseDisplayed:YES];
    [self installVisibilityGuards];
    [self beginSampling];
}
// Until the first new sample arrives, a labelled last reading is steadier than an empty chart.
- (NSDictionary *)previousFrame {
    if(!_lastComplete)return @{};
    NSMutableDictionary *frame=[_lastComplete mutableCopy];
    frame[@"cachedFrame"]=@YES;
    return frame;
}
- (NSDictionary *)displayed { return _demo?PFDemos()[_demo]:_last; }
- (void)render { [_panel setReading:[self displayed] demoKey:_demo]; }
- (void)choose:(NSString *)key {
    if(key&&!PFDemos()[key])return;
    [self stopSampling];
    _demo=[key copy];
    if(!key) { _last=[self previousFrame]; _waitingFirst=YES;_warmQueued=NO;_warmNeeded=NO;_alignmentQueued=NO; }
    [self render];
    [self beginSampling];
}
- (void)woke:(NSNotification *)note {
    (void)note;[self dismissPanel:@"wake"];_lastComplete=nil;
    _waitingFirst=YES;_warmQueued=NO;_warmNeeded=NO;_alignmentQueued=NO;
}
- (void)stopSampling {
    [_timer invalidate]; _timer=nil; _generation++;
    if(_trace){dispatch_source_cancel(_trace);_trace=nil;}
    if(_worker)dispatch_async(_worker,^{[self->_sampler resetWindow];});
}
- (void)beginSampling {
    if(_timer||_demo||!_popup.isVisible)return;
    _startedAt=NSProcessInfo.processInfo.systemUptime;
    _timer=[NSTimer timerWithTimeInterval:1.5 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    _timer.tolerance=.12;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    // Half-second readings between frames, only while the panel is open.
    _trace=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,_worker);
    dispatch_source_set_timer(_trace,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),NSEC_PER_SEC/2,NSEC_PER_SEC/20);
    __weak typeof(self) weakSelf=self;
    dispatch_source_set_event_handler(_trace,^{@autoreleasepool{PFApp *app=weakSelf;if(app)[app->_sampler trace];}});
    dispatch_resume(_trace);
    [self tick:_timer];
}
- (void)tick:(NSTimer *)timer {
    (void)timer;
    if(_inFlight||_demo||!_popup.isVisible)return;
    _inFlight=YES; NSUInteger token=_generation;
    dispatch_async(_worker,^{
        @autoreleasepool {
            if(!self->_sampler)self->_sampler=[PFSampler new];
            NSDictionary *r=[self->_sampler sample];
            dispatch_async(dispatch_get_main_queue(),^{
                self->_inFlight=NO;
                if(token!=self->_generation||self->_demo||!self->_popup.isVisible)return;
                [self acceptSample:r token:token];
            });
        }
    });
}
- (void)acceptSample:(NSDictionary *)r token:(NSUInteger)token {
    BOOL first=_waitingFirst;_waitingFirst=NO;
    PFFlow f=PFCompute(r);
    double now=NSProcessInfo.processInfo.systemUptime;
    if(f.chipComplete&&isfinite(f.other)){
        _lastComplete=r;
    }
    _last=r;
    if(first&&!f.chipComplete){
        NSMutableDictionary *display;
        if(_lastComplete&&samePowerContext(_lastComplete,r)){
            display=[_lastComplete mutableCopy];
            display[@"cachedFrame"]=@YES;
        }else display=[r mutableCopy];
        display[@"warmingChip"]=@YES;
        _last=display;
        if(!_warmQueued){
            _warmQueued=YES;_warmNeeded=YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.38*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if(token==self->_generation&&self->_timer&&self->_warmNeeded)[self tick:self->_timer];
            });
        }
    }else{
        _warmNeeded=NO;
        // For the first seconds the chip window is newer than the lagging system rail, so a
        // rising load can briefly exceed it. Hold the last complete frame until they line up.
        if(f.chipComplete&&isfinite(f.system)&&!isfinite(f.other)&&now-_startedAt<3.5
           &&_lastComplete&&samePowerContext(_lastComplete,r))_last=[self previousFrame];
    }
    // If opening overhead makes the first short trend window disagree with the instantaneous load,
    // retain both raw readings but never turn the disagreement into residual watts.
    // One more foreground-only sample can reconcile the two sooner than the timer.
    if(!first && _warmQueued && !_alignmentQueued && f.chipComplete && isfinite(f.system)
          && !isfinite(f.other) && now-_startedAt<.95 && f.measuredTotal>f.system+.01){
        _alignmentQueued=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.38*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if(token==self->_generation&&self->_timer&&!isfinite(PFCompute(r).other))[self tick:self->_timer];
        });
    }
    [self render];
}
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if(argc==4&&!strcmp(argv[1],"--install-update"))
            return PFRunInstaller(@(argv[2]),@(argv[3]));
        NSApplication *app=NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        PFApp *delegate=[PFApp new]; app.delegate=delegate;
        [app run];
        return 0;
    }
}
