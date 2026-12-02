#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include "mautrail.h"

static const char *names[]={"Comet","Neon","Stardust","Minimal ribbon","Rainbow","Ink","Ghost","Lightning"};
static double now(void){return NSProcessInfo.processInfo.systemUptime;}
// 0: system, 1: Simplified Chinese, 2: English. Stored separately from effect settings.
static NSInteger languageChoice(void){
    NSInteger v=[NSUserDefaults.standardUserDefaults integerForKey:@"languageChoice"];
    return v>=0&&v<=2?v:0;
}
static BOOL chineseUI(void){
    NSInteger v=languageChoice();if(v!=0)return v==1;
    NSString *preferred=NSLocale.preferredLanguages.firstObject.lowercaseString;
    return [preferred hasPrefix:@"zh"];
}
static NSString *tr(NSString *en,NSString *zh){return chineseUI()?zh:en;}
static NSString *presetName(uint32_t i){
    static NSString * const zh[]={@"彗星拖尾",@"霓虹光带",@"星尘粒子",@"极简丝带",@"彩虹流光",@"墨迹拖尾",@"幽灵残影",@"能量闪电"};
    return tr([NSString stringWithUTF8String:names[MIN(i,7)]],zh[MIN(i,7)]);
}

@interface TrailApp : NSObject <NSApplicationDelegate>
@property NSStatusItem *status;
@property NSMenu *menu;
@property id globalMonitor;
@property id localMonitor;
@property NSTimer *timer;
@property NSMutableDictionary<NSNumber *,NSPanel *> *panels;
@end
@implementation TrailApp {
    MtEngine *_engine;
    MtConfig _config;
    BOOL _changingColor;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    _engine=mt_create();
    _config=mt_preset(0);
    NSData *saved=[NSUserDefaults.standardUserDefaults dataForKey:@"trailConfigV1"];
    if(saved.length==sizeof(MtConfig)){[saved getBytes:&_config length:sizeof(_config)];}
    if(_config.preset>7 || _config.trigger>2 || _config.duration<0.08 || _config.duration>1.2){_config=mt_preset(0);}
    mt_configure(_engine,_config);
    self.panels=[NSMutableDictionary dictionary];
    self.status=[[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    self.status.button.image=[NSImage imageWithSystemSymbolName:@"cursorarrow.motionlines" accessibilityDescription:@"MauTrail"];
    if(!self.status.button.image){
        NSString *path=[NSBundle.mainBundle pathForResource:@"MauTrail" ofType:@"icns"];
        NSImage *icon=path?[[NSImage alloc] initWithContentsOfFile:path]:nil;
        if(icon){icon.size=NSMakeSize(18,18);self.status.button.image=icon;}
        else self.status.button.title=@"MT";
    }
    [self rebuildMenu];
    [self syncMonitoring];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(screenChanged:) name:NSApplicationDidChangeScreenParametersNotification object:nil];
}
- (void)screenChanged:(NSNotification *)note {
    mt_clear(_engine);[self stopRendering];for(NSPanel *panel in self.panels.allValues){[panel close];} [self.panels removeAllObjects];
}
- (NSMenuItem *)item:(NSString *)title action:(SEL)action tag:(NSInteger)tag checked:(BOOL)checked {
    NSMenuItem *i=[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    i.target=self;i.tag=tag;i.state=checked?NSControlStateValueOn:NSControlStateValueOff;return i;
}
- (void)addChoices:(NSString *)title options:(NSArray<NSString *> *)options selected:(NSInteger)selected base:(NSInteger)base to:(NSMenu *)menu {
    NSMenuItem *parent=[[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    NSMenu *sub=[[NSMenu alloc] initWithTitle:title];sub.autoenablesItems=NO;
    for(NSInteger i=0;i<(NSInteger)options.count;i++)[sub addItem:[self item:options[i] action:@selector(choice:) tag:base+i checked:i==selected]];
    parent.submenu=sub;[menu addItem:parent];
}
- (void)rebuildMenu {
    NSMenu *m=[[NSMenu alloc] initWithTitle:@"MauTrail"];m.autoenablesItems=NO;
    [m addItem:[self item:tr(@"Enable MauTrail",@"启用 MauTrail") action:@selector(toggle:) tag:0 checked:_config.enabled!=0]];
    [m addItem:NSMenuItem.separatorItem];
    NSMutableArray *presets=[NSMutableArray array];for(uint32_t i=0;i<8;i++)[presets addObject:presetName(i)];
    [self addChoices:tr(@"Effect",@"拖尾效果") options:presets selected:_config.preset base:100 to:m];
    [self addChoices:tr(@"Trigger",@"触发方式") options:@[tr(@"Always while moving",@"移动时始终显示"),tr(@"Fast motion",@"快速移动"),tr(@"Shake / turn",@"摇晃／转向")] selected:_config.trigger base:200 to:m];
    [self addChoices:[NSString stringWithFormat:tr(@"Length · %.0f ms",@"拖尾时长 · %.0f 毫秒"),_config.duration*1000] options:@[tr(@"120 ms",@"120 毫秒"),tr(@"180 ms",@"180 毫秒"),tr(@"270 ms",@"270 毫秒"),tr(@"450 ms",@"450 毫秒"),tr(@"700 ms",@"700 毫秒"),tr(@"1000 ms",@"1000 毫秒")] selected:-1 base:300 to:m];
    [self addChoices:[NSString stringWithFormat:tr(@"Width · %.0f",@"拖尾粗细 · %.0f"),_config.width] options:@[@"2",@"3",@"5",@"8",@"12",@"18",@"24"] selected:-1 base:400 to:m];
    [self addChoices:[NSString stringWithFormat:tr(@"Opacity · %.0f%%",@"不透明度 · %.0f%%"),_config.opacity*100] options:@[@"25%",@"50%",@"75%",@"90%",@"100%"] selected:-1 base:500 to:m];
    [self addChoices:tr(@"Glow",@"发光强度") options:@[tr(@"Off",@"关闭"),tr(@"Subtle",@"轻微"),tr(@"Medium",@"中等"),tr(@"Strong",@"强烈")] selected:-1 base:600 to:m];
    [self addChoices:tr(@"Particle rate",@"粒子发射速率") options:@[tr(@"10 / sec",@"10 个／秒"),tr(@"30 / sec",@"30 个／秒"),tr(@"60 / sec",@"60 个／秒"),tr(@"90 / sec",@"90 个／秒")] selected:-1 base:700 to:m];
    [m addItem:[self item:tr(@"Particles",@"启用粒子") action:@selector(toggleParticles:) tag:0 checked:_config.particles!=0]];
    [m addItem:[self item:tr(@"Choose color…",@"自定义颜色…") action:@selector(chooseColor:) tag:0 checked:NO]];
    [m addItem:[self item:tr(@"Reset current effect",@"重置当前效果") action:@selector(reset:) tag:0 checked:NO]];
    [m addItem:NSMenuItem.separatorItem];
    [self addChoices:tr(@"Language",@"语言") options:@[tr(@"Follow system",@"跟随系统"),@"简体中文",@"English"] selected:languageChoice() base:800 to:m];
    [m addItem:[self item:tr(@"Quit MauTrail",@"退出 MauTrail") action:@selector(quit:) tag:0 checked:NO]];
    self.menu=m;self.status.menu=m;
}
- (void)applyConfig {
    mt_configure(_engine,_config);[self stopRendering];
    [NSUserDefaults.standardUserDefaults setObject:[NSData dataWithBytes:&_config length:sizeof(_config)] forKey:@"trailConfigV1"];
    [self rebuildMenu];[self syncMonitoring];
}
- (void)toggle:(id)sender{_config.enabled=!_config.enabled;[self applyConfig];}
- (void)toggleParticles:(id)sender{_config.particles=!_config.particles;if(_config.emission==0)_config.emission=30;[self applyConfig];}
- (void)reset:(id)sender{uint32_t enabled=_config.enabled,trigger=_config.trigger;_config=mt_preset(_config.preset);_config.enabled=enabled;_config.trigger=trigger;[self applyConfig];}
- (void)choice:(NSMenuItem *)sender {
    NSInteger t=sender.tag;
    if(t>=800&&t<803){[NSUserDefaults.standardUserDefaults setInteger:t-800 forKey:@"languageChoice"];[self rebuildMenu];return;}
    if(t>=100&&t<108){uint32_t e=_config.enabled,g=_config.trigger;_config=mt_preset((uint32_t)(t-100));_config.enabled=e;_config.trigger=g;}
    else if(t>=200&&t<203)_config.trigger=(uint32_t)(t-200);
    else if(t>=300&&t<306){float a[]={.12,.18,.27,.45,.7,1.0};_config.duration=a[t-300];}
    else if(t>=400&&t<407){float a[]={2,3,5,8,12,18,24};_config.width=a[t-400];}
    else if(t>=500&&t<505){float a[]={.25,.5,.75,.9,1.};_config.opacity=a[t-500];}
    else if(t>=600&&t<604){float a[]={0,.2,.5,.85};_config.glow=a[t-600];}
    else if(t>=700&&t<704){float a[]={10,30,60,90};_config.emission=a[t-700];_config.particles=1;}
    [self applyConfig];
}
- (void)chooseColor:(id)sender {
    NSColorPanel *p=NSColorPanel.sharedColorPanel; _changingColor=YES;
    p.color=[NSColor colorWithSRGBRed:((_config.rgb>>16)&255)/255. green:((_config.rgb>>8)&255)/255. blue:(_config.rgb&255)/255. alpha:1];
    p.showsAlpha=NO;p.target=self;p.action=@selector(colorChanged:);_changingColor=NO;
    [NSApp activateIgnoringOtherApps:YES];[p orderFront:nil];
}
- (void)colorChanged:(NSColorPanel *)sender {
    if(_changingColor)return;NSColor *c=[sender.color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];if(!c)return;
    _config.rgb=((uint32_t)(c.redComponent*255+0.5)<<16)|((uint32_t)(c.greenComponent*255+0.5)<<8)|(uint32_t)(c.blueComponent*255+0.5);
    [self applyConfig];
}
- (void)syncMonitoring {
    if(!_config.enabled){
        if(self.globalMonitor){[NSEvent removeMonitor:self.globalMonitor];self.globalMonitor=nil;}
        if(self.localMonitor){[NSEvent removeMonitor:self.localMonitor];self.localMonitor=nil;}
        return;
    }
    if(self.globalMonitor||self.localMonitor)return;
    NSEventMask mask=NSEventMaskMouseMoved|NSEventMaskLeftMouseDragged|NSEventMaskRightMouseDragged|NSEventMaskOtherMouseDragged;
    __weak TrailApp *weakSelf=self;
    self.globalMonitor=[NSEvent addGlobalMonitorForEventsMatchingMask:mask handler:^(NSEvent *e){[weakSelf motion];}];
    self.localMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent *(NSEvent *e){[weakSelf motion];return e;}];
}
- (void)motion {
    if(!_config.enabled)return;
    NSArray<NSScreen *> *screens=NSScreen.screens;if(!screens.count)return;
    NSPoint p=NSEvent.mouseLocation;double t=now();
    mt_move(_engine,t,(float)p.x,(float)(NSMaxY(screens[0].frame)-p.y));
    if(mt_alive(_engine,t)&&!self.timer){
        self.timer=[NSTimer timerWithTimeInterval:1.0/60.0 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}
- (NSPanel *)panelFor:(NSScreen *)screen {
    NSNumber *key=screen.deviceDescription[@"NSScreenNumber"];NSPanel *p=self.panels[key];
    if(!p){
        p=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,1,1) styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO screen:screen];
        p.releasedWhenClosed=NO;p.opaque=NO;p.backgroundColor=NSColor.clearColor;p.hasShadow=NO;
        // A transient high-level window is hidden by Mission Control by default.
        // Keep the passive overlay independent of desktop overview animations.
        p.ignoresMouseEvents=YES;
        p.hidesOnDeactivate=NO;
        p.becomesKeyOnlyIfNeeded=YES;
        p.excludedFromWindowsMenu=YES;
        p.level=NSScreenSaverWindowLevel;
        p.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces
            |NSWindowCollectionBehaviorFullScreenAuxiliary
            |NSWindowCollectionBehaviorStationary
            |NSWindowCollectionBehaviorIgnoresCycle;
        p.animationBehavior=NSWindowAnimationBehaviorNone;
        p.contentView.wantsLayer=YES;p.contentView.layer.contentsGravity=kCAGravityResize;p.contentView.layer.magnificationFilter=kCAFilterLinear;
        self.panels[key]=p;
    }return p;
}
- (void)hidePanels {
    for(NSPanel *p in self.panels.allValues){[p orderOut:nil];p.contentView.layer.contents=nil;}
}
- (void)stopRendering {
    [self.timer invalidate];self.timer=nil;[self hidePanels];
}
- (void)tick:(NSTimer *)timer {
    @autoreleasepool {
        double t=now();MtFrame f={0};
        if(!mt_render(_engine,t,&f)){
            [self hidePanels];if(!mt_alive(_engine,t))[self stopRendering];return;
        }
        NSArray<NSScreen *> *screens=NSScreen.screens;if(!screens.count){[self stopRendering];return;}
        NSRect desktop=NSMakeRect(f.x,NSMaxY(screens[0].frame)-f.y-f.height,f.width,f.height);
        CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
        CFDataRef data=CFDataCreate(kCFAllocatorDefault,f.pixels,(CFIndex)f.width*f.height*4);
        CGDataProviderRef provider=CGDataProviderCreateWithCFData(data);
        CGImageRef image=CGImageCreate(f.width,f.height,8,32,f.width*4,cs,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst,provider,NULL,true,kCGRenderingIntentDefault);
        NSMutableSet *visible=[NSMutableSet set];
        if(image)for(NSScreen *screen in screens){
            NSRect clip=NSIntersectionRect(desktop,screen.frame);if(NSIsEmptyRect(clip))continue;
            CGRect crop=CGRectMake(clip.origin.x-desktop.origin.x,NSMaxY(desktop)-NSMaxY(clip),clip.size.width,clip.size.height);
            CGImageRef part=CGImageCreateWithImageInRect(image,crop);if(!part)continue;
            NSPanel *p=[self panelFor:screen];[visible addObject:p];
            [CATransaction begin];[CATransaction setDisableActions:YES];
            [p setFrame:clip display:NO];p.contentView.layer.contents=(__bridge id)part;
            [CATransaction commit];if(!p.visible)[p orderFrontRegardless];CGImageRelease(part);
        }
        for(NSPanel *p in self.panels.allValues)if(![visible containsObject:p]){[p orderOut:nil];p.contentView.layer.contents=nil;}
        if(image)CGImageRelease(image);CGDataProviderRelease(provider);CFRelease(data);CGColorSpaceRelease(cs);
    }
}
- (void)quit:(id)sender{[NSApp terminate:nil];}
- (void)applicationWillTerminate:(NSNotification *)note {
    _config.enabled=0;[self syncMonitoring];[self stopRendering];mt_destroy(_engine);_engine=NULL;
}
@end
int main(int argc,const char *argv[]){
    @autoreleasepool {
        NSApplication *app=NSApplication.sharedApplication;[app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        TrailApp *delegate=[TrailApp new];app.delegate=delegate;[app run];
    }return 0;
}
