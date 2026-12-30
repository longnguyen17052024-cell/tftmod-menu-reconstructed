//
//  TFTModUI_reconstructed.mm
//  Best-effort partial reconstruction from tftmod.dylib (static RE)
//  NOT original source. NOT complete. NOT guaranteed to compile.
//
//  Evidence (from strings/symbols/disassembly of tftmod.dylib):
//  - Classes: TFTModUI, TFTModOverlayController, TFTModPassthroughWindow, TFTModPassthroughView
//             TFTModMetaFetch, TFTModDDragon, TFTModPortraits
//  - UI selectors seen: buildPanelIn:, buildFloatBarIn:, buildIconIn:,
//      buildAutoView, buildManualView, buildCompView, buildSkinView,
//      buildMediaView, buildSettingsView, layoutFloatBar, syncFloatBar,
//      togglePanel, onTab, onModeChanged, onFloatToggleAuto,
//      onAssist:, loadAssist, renderManual, renderAuto,
//      ensureMediaWebView, layoutMediaControls, onMedia*/manual/skin/comp handlers...
//  - NSUserDefaults keys seen:
//      tftmod.assistItems, tftmod.assistSell, tftmod.assistBoard, tftmod.assistLoot
//      tftmod.manualFloor2, tftmod.manualStarUp, tftmod.manualLevel, tftmod.manualGoals
//      tftmod.v3.mediaLastUrl, tftmod.auto.targets, tftmod.v3.floatCompact
//
//  Requested modification reflected here:
//  - Removed Media tab + all media feature.
//  - Removed Auto tab + all auto feature.
//  - Removed Settings tab.
//  - Kept only Assist mode and Manual mode.
//  - Moved Assist settings (from Settings) into Manual page.
//

#import "TFTModUI_reconstructed.h"
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAEAGLLayer.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "imgui_impl_ios.h"
#import "imgui_impl_opengles2.h"
#import "menu.h"
#import "alune/alune_ios_backend.hpp"
#import "alune/manual_bridge.hpp"
#import "alune/mod_features.hpp"
#import "alune/cosmetics.hpp"
// #import <WebKit/WebKit.h> // REMOVED: media feature removed

#pragma mark - Passthrough views (names seen in binary)

@implementation TFTModPassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit; // passthrough except subviews
}
@end

@implementation TFTModPassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    // When the root passthrough view returns nil on empty areas, UIView's
    // hitTest falls back to returning the window itself. Returning nil here
    // lets UIApplication deliver the touch to the game window underneath.
    if (hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}
@end


#pragma mark - Weave palette (matches weave_menu::initialize)

static UIColor *TFTWeaveWindowBg(void) { return [UIColor colorWithRed:0.07f green:0.07f blue:0.10f alpha:0.97f]; }
static UIColor *TFTWeaveChildBg(void)  { return [UIColor colorWithRed:0.10f green:0.10f blue:0.15f alpha:1.00f]; }
static UIColor *TFTWeaveHeader(void)   { return [UIColor colorWithRed:0.14f green:0.14f blue:0.20f alpha:1.00f]; }
static UIColor *TFTWeaveFrameBg(void)  { return [UIColor colorWithRed:0.13f green:0.13f blue:0.19f alpha:1.00f]; }
static UIColor *TFTWeaveBorder(void)   { return [UIColor colorWithRed:0.16f green:0.16f blue:0.22f alpha:1.00f]; }
static UIColor *TFTWeaveText(void)     { return [UIColor colorWithRed:0.95f green:0.95f blue:0.95f alpha:1.00f]; }
static UIColor *TFTWeaveScheme(void)   { return [UIColor colorWithRed:215.f/255.f green:96.f/255.f blue:20.f/255.f alpha:1.00f]; }

static void TFTWeaveStyleView(UIView *view, CGFloat radius) {
    view.layer.cornerRadius = radius;
    view.layer.borderWidth = 1.f;
    view.layer.borderColor = TFTWeaveBorder().CGColor;
    // 2px orange accent along the bottom, matching the weave header underline
    UIView *accent = [[UIView alloc] initWithFrame:CGRectMake(0, CGRectGetHeight(view.bounds) - 2, CGRectGetWidth(view.bounds), 2)];
    accent.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    accent.backgroundColor = TFTWeaveScheme();
    accent.tag = 0x57454156; // 'WEAV'
    [view addSubview:accent];
}

static CGPoint TFTWeaveSavedCenter(NSString *key, CGPoint fallback) {
    // Current keys are tftmod.v3.iconX/iconY and tftmod.v3.floatX/floatY
    // (seen in the dylib); the old combined-point keys are still honoured so
    // users upgrading from earlier reconstructions keep their layout.
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if ([key isEqualToString:@"tftmod.iconCenter"] || [key isEqualToString:@"tftmod.floatBarCenter"]) {
        NSString *xKey = [key isEqualToString:@"tftmod.iconCenter"] ? @"tftmod.v3.iconX" : @"tftmod.v3.floatX";
        NSString *yKey = [key isEqualToString:@"tftmod.iconCenter"] ? @"tftmod.v3.iconY" : @"tftmod.v3.floatY";
        id vx = [ud objectForKey:xKey], vy = [ud objectForKey:yKey];
        if (vx && vy) return CGPointMake([vx floatValue], [vy floatValue]);
    }
    NSString *saved = [ud stringForKey:key];
    if (saved.length) {
        CGPoint c = CGPointFromString(saved);
        if (isfinite(c.x) && isfinite(c.y) && c.x > 0 && c.y > 0) return c;
    }
    return fallback;
}

static void TFTWeaveSaveCenter(NSString *key, CGPoint c) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if ([key isEqualToString:@"tftmod.iconCenter"]) {
        [ud setFloat:(float)c.x forKey:@"tftmod.v3.iconX"];
        [ud setFloat:(float)c.y forKey:@"tftmod.v3.iconY"];
    } else if ([key isEqualToString:@"tftmod.floatBarCenter"]) {
        [ud setFloat:(float)c.x forKey:@"tftmod.v3.floatX"];
        [ud setFloat:(float)c.y forKey:@"tftmod.v3.floatY"];
    }
    // autosync
}

#pragma mark - ImGui OpenGL ES surface (CAEAGLLayer)

// Resolve EAGLContext at runtime via objc_getClass so the dylib does not carry a
// two-level _OBJC_CLASS_$_EAGLContext bind (the 13.3 SDK TBD causes ld64.lld to
// bind that symbol to UIKit, which does not export it on iOS 27).
static Class TFTModEAGLContextClass(void) {
    static Class cls = Nil;
    if (!cls) cls = objc_getClass("EAGLContext");
    return cls;
}

static id TFTModEAGLContextCreate(void) {
    Class cls = TFTModEAGLContextClass();
    if (!cls) return nil;
    id ctx = [cls alloc];
    return ((id (*)(id, SEL, NSUInteger))objc_msgSend)(ctx, @selector(initWithAPI:), (NSUInteger)kEAGLRenderingAPIOpenGLES2);
}

static id TFTModEAGLCurrent(void) {
    Class cls = TFTModEAGLContextClass();
    if (!cls) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(cls, @selector(currentContext));
}

static id TFTModEAGLSetCurrent(id ctx) {
    Class cls = TFTModEAGLContextClass();
    if (!cls) return nil;
    id prev = TFTModEAGLCurrent();
    if (ctx) ((void (*)(id, SEL, id))objc_msgSend)(cls, @selector(setCurrentContext:), ctx);
    return prev;
}

static BOOL TFTModEAGLRenderbufferStorage(id ctx, GLenum target, id layer) {
    if (!ctx || !layer) return NO;
    return ((BOOL (*)(id, SEL, GLenum, id))objc_msgSend)(ctx, @selector(renderbufferStorage:fromDrawable:), target, layer);
}

static BOOL TFTModEAGLPresentRenderbuffer(id ctx, GLenum target) {
    if (!ctx) return NO;
    return ((BOOL (*)(id, SEL, GLenum))objc_msgSend)(ctx, @selector(presentRenderbuffer:), target);
}

@interface TFTModImGuiEAGLView : UIView
@property (nonatomic, readonly) id context;
@property (nonatomic, readonly) GLuint pixelWidth;
@property (nonatomic, readonly) GLuint pixelHeight;
- (void)makeCurrent;
- (void)present;
- (void)clearSurface;
- (void)restorePreviousContext;
- (BOOL)consumePendingRelease;
@end

@implementation TFTModImGuiEAGLView {
    id _context;
    id _savedPrevContext;
    BOOL _hasSavedPrev;
    BOOL _pendingRelease;
    GLuint _framebuffer;
    GLuint _renderbuffer;
    GLuint _pixelWidth;
    GLuint _pixelHeight;
    CGSize _lastLayerSize;
}

+ (Class)layerClass { return [CAEAGLLayer class]; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.contentScaleFactor = [UIScreen mainScreen].scale;
        self.backgroundColor = UIColor.clearColor;
        CAEAGLLayer *layer = (CAEAGLLayer *)self.layer;
        layer.opaque = NO;
        layer.drawableProperties = @{
            kEAGLDrawablePropertyRetainedBacking : @NO,
            kEAGLDrawablePropertyColorFormat : kEAGLColorFormatRGBA8
        };
        _context = TFTModEAGLContextCreate();
        if (_context) {
            _savedPrevContext = TFTModEAGLSetCurrent(_context);
            _hasSavedPrev = YES;
            glGenFramebuffers(1, &_framebuffer);
            glGenRenderbuffers(1, &_renderbuffer);
            [self resize];
            [self clearSurface];
        } else {
            NSLog(@"[TFTMod] EAGLContext init failed");
        }
    }
    return self;
}

- (void)resize {
    if (!_context) return;
    TFTModEAGLSetCurrent(_context);
    CGSize sz = self.bounds.size;
    if (sz.width <= 0 || sz.height <= 0) return;
    if (sz.width == _lastLayerSize.width && sz.height == _lastLayerSize.height) return;
    _lastLayerSize = sz;
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    TFTModEAGLRenderbufferStorage(_context, GL_RENDERBUFFER, self.layer);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_WIDTH, (GLint *)&_pixelWidth);
    glGetRenderbufferParameteriv(GL_RENDERBUFFER, GL_RENDERBUFFER_HEIGHT, (GLint *)&_pixelHeight);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, _renderbuffer);
}

- (void)makeCurrent {
    if (!_context) return;
    if (!_hasSavedPrev) {
        _savedPrevContext = TFTModEAGLSetCurrent(_context);
        _hasSavedPrev = YES;
    } else {
        TFTModEAGLSetCurrent(_context);
    }
    [self resize];
}

- (void)present {
    if (!_context) return;
    glBindRenderbuffer(GL_RENDERBUFFER, _renderbuffer);
    TFTModEAGLPresentRenderbuffer(_context, GL_RENDERBUFFER);
    [self restorePreviousContext];
}

- (void)restorePreviousContext {
    if (!_hasSavedPrev) return;
    _hasSavedPrev = NO;
    if (_savedPrevContext) TFTModEAGLSetCurrent(_savedPrevContext);
    _savedPrevContext = nil;
}

- (void)clearSurface {
    if (!_context) return;
    [self makeCurrent];
    glBindFramebuffer(GL_FRAMEBUFFER, _framebuffer);
    glViewport(0, 0, (GLsizei)_pixelWidth, (GLsizei)_pixelHeight);
    glClearColor(0.f, 0.f, 0.f, 0.f);
    glClear(GL_COLOR_BUFFER_BIT);
    [self present];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    // Only consume touches inside the ImGui weave window; game gets everything else.
    if (self.hidden || !weave_menu::is_point_in_window((float)point.x, (float)point.y)) return nil;
    return self;
}

- (BOOL)consumePendingRelease {
    if (!_pendingRelease) return NO;
    _pendingRelease = NO;
    ImGui::GetIO().MouseDown[0] = true;
    return YES;
}

- (void)updateMouse:(NSSet<UITouch *> *)touches down:(BOOL)down {
    UITouch *t = [touches anyObject];
    if (!t) return;
    CGPoint p = [t locationInView:self];
    ImGuiIO &io = ImGui::GetIO();
    io.MousePos = ImVec2((float)p.x, (float)p.y);
    if (down) {
        io.MouseDown[0] = true;
        _pendingRelease = NO;
    } else {
        // Short taps can start and end between two render frames. Latch one
        // MouseDown frame so ImGui still registers the click.
        if (!io.MouseDown[0]) _pendingRelease = YES;
        else io.MouseDown[0] = false;
    }
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = [touches anyObject];
    if (t) {
        CGPoint p = [t locationInView:self];
        weave_menu::touch_scroll_begin((float)p.x, (float)p.y);
    }
    [self updateMouse:touches down:YES];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = [touches anyObject];
    if (t) {
        CGPoint p = [t locationInView:self];
        // Drag-scroll consumes the move so widgets/sliders don't react.
        if (weave_menu::touch_scroll_move((float)p.x, (float)p.y)) return;
    }
    [self updateMouse:touches down:YES];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (weave_menu::touch_scroll_end()) {
        ImGui::GetIO().MouseDown[0] = false;
        _pendingRelease = NO; // suppress click after a drag-scroll
        return;
    }
    [self updateMouse:touches down:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (weave_menu::touch_scroll_end()) {
        ImGui::GetIO().MouseDown[0] = false;
        _pendingRelease = NO;
        return;
    }
    [self updateMouse:touches down:NO];
}

@end

#pragma mark - Stub model/fetch classes (names seen in binary)

@interface TFTModMetaFetch : NSObject
// Observed strings: "MetaTFT", "comps_data", "unit_items_processed", "comp_augment_tiers",
// endpoints: https://api-hc.metatft.com, https://ddragon.leagueoflegends.com
- (void)fetchNow;
@end
@implementation TFTModMetaFetch
- (void)fetchNow { /* stub: original fetches MetaTFT/comp data */ }
@end

@interface TFTModDDragon : NSObject
// Observed: TFTModDDragonReady notification/name references
- (void)load;
@end
@implementation TFTModDDragon
- (void)load { /* stub */ }
@end

@interface TFTModPortraits : NSObject
// Observed: TFTModPortraitsUpdated, portraits, arena/boom/tactician assets
- (void)loadForKind:(NSString *)kind;
@end
@implementation TFTModPortraits
- (void)loadForKind:(NSString *)kind { /* stub */ }
@end

#pragma mark - Main UI

@interface TFTModRootViewController : UIViewController
@end
@implementation TFTModRootViewController
- (void)loadView {
    self.view = [[TFTModPassthroughView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.view.backgroundColor = UIColor.clearColor;
}
@end

@implementation TFTModUI

#pragma mark - Lifecycle / install

+ (instancetype)shared {
    static TFTModUI *ui;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ ui = [TFTModUI new]; });
    return ui;
}

- (instancetype)init {
    if ((self = [super init])) {
        _log = [NSMutableArray array];
        _customComp = [NSMutableDictionary dictionary];
        _skinRows = [NSArray array];
        _skinChosen = @"";
    }
    return self;
}

- (void)installOverlay {
    // Original: hooks app window/scene and creates passthrough overlay window.
    // Evidence: TFTModOverlayController + TFTModPassthroughWindow classes exist.
    CGRect bounds = [UIScreen mainScreen].bounds;
    UIWindowScene *scene = nil;
    if (@available(iOS 13.0, *)) {
        scene = UIApplication.sharedApplication.keyWindow.windowScene;
        self.window = scene ? [[TFTModPassthroughWindow alloc] initWithWindowScene:scene]
                            : [[TFTModPassthroughWindow alloc] initWithFrame:bounds];
    } else {
        self.window = [[TFTModPassthroughWindow alloc] initWithFrame:bounds];
    }
    self.window.frame = bounds;
    self.window.windowLevel = UIWindowLevelAlert + 1;
    self.window.backgroundColor = UIColor.clearColor;
    self.window.hidden = NO;

    TFTModRootViewController *vc = [TFTModRootViewController new];
    self.root = vc.view;
    self.window.rootViewController = vc;

    self.floatCompact = [NSUserDefaults.standardUserDefaults boolForKey:@"tftmod.v3.floatCompact"];
    [self buildIconIn:self.root at:CGPointMake(28, 90)];
    [self buildFloatBarIn:self.root];
    [self buildPanelIn:self.root];
    [self layoutFloatBar];
    [self syncFloatBar];
    [self loadAssist];
    [self renderManual];

    // Initialize ImGui for the menu
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2(bounds.size.width, bounds.size.height);
    io.DisplayFramebufferScale = ImVec2(1.0f, 1.0f);
    io.IniFilename = nullptr;

    // weave-style menu fonts/style
    weave_menu::initialize();

    // Build the font atlas explicitly (must succeed even if GL init fails)
    if (!io.Fonts->IsBuilt()) {
        unsigned char* px = NULL; int w = 0, h = 0, bpp = 0;
        io.Fonts->GetTexDataAsRGBA32(&px, &w, &h, &bpp);
        io.Fonts->SetTexID((ImTextureID)(intptr_t)1);
    }

    // EAGL render surface inside our overlay root
    TFTModImGuiEAGLView *glView = [[TFTModImGuiEAGLView alloc] initWithFrame:bounds];
    glView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glView.hidden = YES; // no stale/black EAGL layer until the menu is opened
    [self.root insertSubview:glView atIndex:0];
    self.glView = glView;

    // Initialize ImGui iOS platform backend with the EAGL view
    ImGui_ImplIOS_Init(self.window);
    ImGui_ImplIOS_SetNativeView(glView);

    // Initialize GLES2 renderer with a valid EAGL context
    [glView makeCurrent];
    self.glReady = ImGui_ImplOpenGLES2_Init();

    // register weave pages (TFTMod settings)
    weave_menu::register_pages();

    // Hide old UIKit panel; use it only as visibility flag for weave ImGui menu.
    self.panel.alpha = 0.0;
    self.panel.userInteractionEnabled = NO;
    self.panel.hidden = YES;
    weave_menu::set_visible(false);

    // Drive ImGui/weave rendering (paused while hidden to avoid CPU kill)
    // Use NSTimer (Foundation) instead of CADisplayLink to avoid dyld symbol issues.
    self.imguiTimer = [NSTimer scheduledTimerWithTimeInterval:(1.0 / 30.0)
                                                       target:self
                                                     selector:@selector(tickImGui:)
                                                     userInfo:nil
                                                      repeats:YES];
    self.imguiTimer.fireDate = [NSDate distantFuture]; // paused until menu shown

    // Alune Auto decision loop: lightweight 2s timer, active even while the
    // ImGui menu is hidden (no render work when disabled).
    alune::auto_engine(); // load persisted config once
    alune::Cosmetics::shared().load_persisted();
    self.aluneTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                      target:self
                                                    selector:@selector(aluneTick:)
                                                    userInfo:nil
                                                     repeats:YES];

    [self setStatus:@"San sang - Mode: Assist" ok:YES];
}

- (void)aluneTick:(NSTimer *)timer {
    (void)timer;
    // PERF: everything below (UE5 object-array scans, property-chain walks,
    // disk I/O for state/diag) used to run ON the main thread every 2 s —
    // that was the visible "smooth 1.5 s, freeze 2 s" cycle while the menu
    // was open: main-thread render stalls of hundreds of ms per tick.
    // Now the timer body hops to a serial background queue; UIKit touches
    // (idleTimerDisabled) stay on the main thread below.
    static dispatch_queue_t s_tickQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s_tickQueue = dispatch_queue_create("tftmod.alune.tick", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(s_tickQueue, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    });
    static NSDate *lastTickDate = nil;
    static dispatch_semaphore_t s_inflight = NULL;
    if (!s_inflight) s_inflight = dispatch_semaphore_create(1);
    dispatch_async(s_tickQueue, ^{
        // Skip the tick entirely if the previous one still runs (a stalled
        // UE5 scan must never queue up behind itself).
        if (dispatch_semaphore_wait(s_inflight, DISPATCH_TIME_NOW) != 0) return;
        @autoreleasepool {
            NSDate *nowDate = [NSDate date];
            if (lastTickDate && [nowDate timeIntervalSinceDate:lastTickDate] > 60.0) {
                alune::ModFeatures::shared().report_tick_stall([nowDate timeIntervalSinceDate:lastTickDate]);
            }
            lastTickDate = nowDate;

            alune::Engine &eng = alune::auto_engine();
            eng.tick();
            if (eng.stopped_by_limit()) {
                alune::save_config(eng.config());
                eng.reset();
            }
            // Cosmetics re-apply (tactician/arena reappear between stages/scenes).
            alune::Cosmetics::shared().tick();
            // Periodic on-disk diagnostics (Documents/tft-mod/state.txt + diag.txt)
            static int diagCounter = 0;
            if (++diagCounter >= 15) {
                diagCounter = 0;
                auto &mf = alune::ModFeatures::shared();
                char buf[512];
                snprintf(buf, sizeof(buf),
                         "auto=%d paused=%d games=%d enabled=%s board=%d thermal=%d\n"
                         "meta=%s\ncofi=%s\nddragon=%s\nportraits=%s\n"
                         "last=%s | %s\n",
                         eng.config().enabled ? 1 : 0, eng.config().paused ? 1 : 0,
                         eng.games_played(), [[AluneIOSBridge shared] ue5Ready] ? "YES" : "NO",
                         [[AluneIOSBridge shared] inGameDetected] ? 1 : 0,
                         mf.thermal_state(),
                         mf.meta_status().c_str(), mf.cofi_status().c_str(),
                         mf.ddragon_status().c_str(), mf.portraits_status().c_str(),
                         mf.last_command().c_str(), alune::ManualBridge::last_result().c_str());
                mf.write_state(buf);
                mf.write_diag(buf);
            }
        }
        dispatch_semaphore_signal(s_inflight);
    });
    // Keep the device awake while auto is running or keepAwake is explicitly set.
    // (UIKit call must stay on the main thread — kept out of the async block.)
    @autoreleasepool {
        alune::Engine &eng = alune::auto_engine();
        [UIApplication sharedApplication].idleTimerDisabled =
            (eng.config().enabled || alune::ModFeatures::shared().keep_awake()) ? YES : NO;
    }
}

#pragma mark - Icon / panel visibility (seen: buildIconIn:at:, togglePanel)

- (void)buildIconIn:(UIView *)parent at:(CGPoint)origin {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = (CGRect){origin, {58, 58}};
    b.center = TFTWeaveSavedCenter(@"tftmod.iconCenter", CGPointMake(origin.x + 29, origin.y + 29));
    b.clipsToBounds = YES;
    b.backgroundColor = TFTWeaveChildBg();
    TFTWeaveStyleView(b, 12.f);
    [b setTitle:@"TFT\nMOD" forState:UIControlStateNormal];
    [b setTitleColor:TFTWeaveText() forState:UIControlStateNormal];
    [b setTitleColor:TFTWeaveScheme() forState:UIControlStateHighlighted];
    b.titleLabel.numberOfLines = 2;
    b.titleLabel.textAlignment = NSTextAlignmentCenter;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [b addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onIconPan:)];
    [b addGestureRecognizer:pan];
    [parent addSubview:b];
    self.icon = b;
}

- (void)onIconPan:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v || !self.root) return;
    CGPoint tr = [pan translationInView:self.root];
    CGPoint c = v.center;
    c.x += tr.x; c.y += tr.y;
    CGFloat padX = 29.f, padTop = 59.f, padBot = 20.f;
    c.x = MIN(MAX(c.x, padX), CGRectGetWidth(self.root.bounds) - padX);
    c.y = MIN(MAX(c.y, padTop), CGRectGetHeight(self.root.bounds) - padBot);
    v.center = c;
    [pan setTranslation:CGPointZero inView:self.root];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        TFTWeaveSaveCenter(@"tftmod.iconCenter", c);
    }
}

- (void)togglePanel {
    BOOL show = self.panel.hidden;
    ImGuiIO &io = ImGui::GetIO();
    io.MouseDown[0] = false;
    if (show) {
        // placePanelNearIcon (seen)
        self.panel.hidden = NO;
        self.icon.hidden = NO;
        self.glView.hidden = NO;
        weave_menu::set_visible(true);
        self.imguiTimer.fireDate = [NSDate date];
    } else {
        // Clear and hide the EAGL overlay before pausing the timer; otherwise the
        // last presented CAEAGLLayer frame stays on screen and looks like a freeze.
        [(TFTModImGuiEAGLView *)self.glView clearSurface];
        self.glView.hidden = YES;
        self.panel.hidden = YES;
        self.icon.hidden = NO;
        weave_menu::set_visible(false);
        self.imguiTimer.fireDate = [NSDate distantFuture];
    }
    // Original had special case for Media tab (index 4 pre-removal) to ensure WKWebView.
    // Media removed => no special case.
}

#pragma mark - Float bar (seen: buildFloatBarIn:, layoutFloatBar, syncFloatBar, onFloatFold)

- (void)buildFloatBarIn:(UIView *)parent {
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(96, 92, 320, 44)];
    bar.backgroundColor = TFTWeaveWindowBg();
    TFTWeaveStyleView(bar, 12.f);
    [parent addSubview:bar];
    self.floatBar = bar;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(10, 17, 9, 9)];
    dot.layer.cornerRadius = 4.5;
    dot.backgroundColor = TFTWeaveScheme();
    [bar addSubview:dot];
    self.floatDot = dot;

    self.floatAssistBtn  = [self floatButton:@"Assist"  action:@selector(onFloatAssist)];
    self.floatSuggestBtn = [self floatButton:@"Suggest" action:@selector(onFloatSuggest)];
    self.floatRollBtn    = [self floatButton:@"Roll"    action:@selector(onFloatRoll)];
    self.floatLvlBtn     = [self floatButton:@"Lvl"     action:@selector(onFloatLevel)];
    self.floatMenuBtn    = [self floatButton:@"Menu"    action:@selector(togglePanel)];
    self.floatFoldBtn    = [self floatButton:@">"       action:@selector(onFloatFold)];
    // REMOVED: floatAutoBtn / onFloatToggleAuto (auto feature removed)

    for (UIButton *b in @[self.floatAssistBtn, self.floatSuggestBtn, self.floatRollBtn, self.floatLvlBtn, self.floatMenuBtn, self.floatFoldBtn]) {
        [bar addSubview:b];
    }

    // Float hint bubble next to the Menu button ("Gợi ý nổi cạnh nút Menu",
    // key tftmod.floatHintEnabled). Shows the last status line so the user
    // sees what the mod did without opening the panel.
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"tftmod.floatHintEnabled"]) {
        UIView *bubble = [[UIView alloc] initWithFrame:CGRectZero];
        bubble.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
        bubble.layer.cornerRadius = 8;
        bubble.layer.borderWidth = 1;
        bubble.layer.borderColor = TFTWeaveBorder().CGColor;
        bubble.userInteractionEnabled = NO;
        bubble.tag = 0x48494E54; // 'HINT'
        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectZero];
        lbl.tag = 1;
        lbl.font = [UIFont systemFontOfSize:10];
        lbl.textColor = TFTWeaveText();
        lbl.numberOfLines = 2;
        [bubble addSubview:lbl];
        [parent addSubview:bubble];
        self.floatHintBubble = bubble;
    }
    [self layoutFloatBar];
    CGPoint defCenter = CGPointMake(CGRectGetMidX(bar.frame), CGRectGetMidY(bar.frame));
    bar.center = TFTWeaveSavedCenter(@"tftmod.floatBarCenter", defCenter);
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onFloatBarPan:)];
    [bar addGestureRecognizer:pan];
}

- (UIButton *)floatButton:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:TFTWeaveText() forState:UIControlStateNormal];
    [b setTitleColor:TFTWeaveScheme() forState:UIControlStateHighlighted];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    b.backgroundColor = TFTWeaveFrameBg();
    b.layer.cornerRadius = 6.f;
    b.layer.borderWidth = 1.f;
    b.layer.borderColor = TFTWeaveBorder().CGColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b sizeToFit];
    CGRect f = b.frame;
    f.size.width += 16.f;
    f.size.height = 28.f;
    b.frame = f;
    return b;
}

- (void)onFloatBarPan:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (!v || !self.root) return;
    CGPoint tr = [pan translationInView:self.root];
    CGPoint c = v.center;
    c.x += tr.x; c.y += tr.y;
    CGFloat halfW = CGRectGetWidth(v.bounds) / 2.f;
    c.x = MIN(MAX(c.x, halfW + 6.f), CGRectGetWidth(self.root.bounds) - halfW - 6.f);
    c.y = MIN(MAX(c.y, 22.f), CGRectGetHeight(self.root.bounds) - 30.f);
    v.center = c;
    [pan setTranslation:CGPointZero inView:self.root];
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        TFTWeaveSaveCenter(@"tftmod.floatBarCenter", c);
    }
}

- (void)layoutFloatBar {
    BOOL compact = self.floatCompact;
    self.floatDot.hidden = compact;
    self.floatSuggestBtn.hidden = compact;
    self.floatRollBtn.hidden = compact;
    self.floatLvlBtn.hidden = compact;
    self.floatMenuBtn.hidden = compact;
    self.floatFoldBtn.hidden = compact;
    [self.floatFoldBtn setTitle:@">" forState:UIControlStateNormal];

    CGFloat x = compact ? 8.f : 24.f;
    NSArray<UIButton *> *visible = compact
        ? @[self.floatAssistBtn]
        : @[self.floatAssistBtn, self.floatSuggestBtn, self.floatRollBtn, self.floatLvlBtn, self.floatMenuBtn, self.floatFoldBtn];
    for (UIButton *b in visible) {
        [b sizeToFit];
        b.frame = CGRectMake(x, 8, b.bounds.size.width + 16.f, 28);
        x = CGRectGetMaxX(b.frame) + 6.f;
    }
    CGRect f = self.floatBar.frame;
    // Keep the bar anchored on the left edge so collapsing doesn't shift its origin
    f.size.width = x - 6.f + (compact ? 8.f : 2.f);
    f.size.height = 44;
    self.floatBar.frame = f;

    // Float hint bubble sits right of the bar, vertically centered.
    if (self.floatHintBubble) {
        UIView *lbl = [self.floatHintBubble viewWithTag:1];
        NSString *text = self.statusLabel.text ?: @"";
        if (text.length) {
            UIFont *font = [UIFont systemFontOfSize:10];
            CGFloat maxW = 180.f;
            CGRect r = [text boundingRectWithSize:CGSizeMake(maxW, CGFLOAT_MAX)
                                          options:NSStringDrawingUsesLineFragmentOrigin
                                       attributes:@{NSFontAttributeName: font}
                                          context:nil];
            CGSize sz = CGSizeMake(ceil(r.size.width) + 16.f, ceil(r.size.height) + 10.f);
            CGFloat bx = CGRectGetMaxX(f) + 6.f;
            CGFloat by = CGRectGetMidY(f) - sz.height / 2.f;
            self.floatHintBubble.frame = CGRectMake(bx, by, sz.width, sz.height);
            lbl.frame = CGRectMake(8, 4, sz.width - 16, sz.height - 8);
            ((UILabel *)lbl).text = text;
            self.floatHintBubble.hidden = NO;
        } else {
            self.floatHintBubble.hidden = YES;
        }
    }
}

- (void)syncFloatBar { [self layoutFloatBar]; }

- (void)onFloatFold {
    self.floatCompact = YES;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"tftmod.v3.floatCompact"];
    // autosync: UserDefaults syncs on its own cadence; per-change synchronize caused main-thread disk I/O hitches
    [self layoutFloatBar];
}

- (void)onFloatAssist {
    if (self.floatCompact) {
        self.floatCompact = NO;
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"tftmod.v3.floatCompact"];
        // autosync: UserDefaults syncs on its own cadence; per-change synchronize caused main-thread disk I/O hitches
        [self layoutFloatBar];
    }
    if (self.panel.hidden) [self togglePanel];
    weave_menu::select_tab(0);
}
- (void)onFloatSuggest { [self setStatus:@"Suggest / hint refreshed" ok:YES]; /* renderHint */ }
- (void)onFloatRoll { [self manualReq:@"roll"]; }
- (void)onFloatLevel { [self manualReq:@"level"]; }

#pragma mark - Panel / tabs (seen: buildPanelIn:, onTab)

- (void)buildPanelIn:(UIView *)parent {
    // Compact panel - will be used as a container or replaced by ImGui menu
    // Original size was MIN(820, parent.bounds.size.width - 40), 560 which was too large for iPhone
    // Using a smaller default size; ImGui renderImGui provides the primary menu interface
    CGFloat panelWidth = MIN(300, parent.bounds.size.width - 40);
    CGFloat panelHeight = 400;
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((parent.bounds.size.width - panelWidth) / 2, 100, panelWidth, panelHeight)];
    panel.backgroundColor = TFTWeaveWindowBg();
    TFTWeaveStyleView(panel, 12.f);
    panel.hidden = YES; // start with icon visible; tap icon to open panel
    [parent addSubview:panel];
    self.panel = panel;

    // Status label
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, panelWidth - 24, 20)];
    self.statusLabel.font = [UIFont systemFontOfSize:11];
    self.statusLabel.textColor = UIColor.systemGreenColor;
    [panel addSubview:self.statusLabel];

    // Close button
    UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.frame = CGRectMake(panelWidth - 36, 8, 32, 30);
    close.backgroundColor = TFTWeaveFrameBg();
    close.layer.cornerRadius = 6.f;
    [close setTitle:@"X" forState:UIControlStateNormal];
    [close setTitleColor:TFTWeaveText() forState:UIControlStateNormal];
    [close setTitleColor:TFTWeaveScheme() forState:UIControlStateHighlighted];
    [close addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [panel addSubview:close];
    self.panelCloseBtn = close;

    // Mode segmented control (only Assist/Manual)
    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Assist", @"Manual"]];
    self.modeSeg.frame = CGRectMake(12, 40, panelWidth - 24, 30);
    self.modeSeg.selectedSegmentIndex = 0;
    [self.modeSeg addTarget:self action:@selector(onModeChanged:) forControlEvents:UIControlEventValueChanged];
    [panel addSubview:self.modeSeg];

    // Assist switches (moved from Settings) - using existing helper methods
    UILabel *assistHdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 78, panelWidth - 24, 20)];
    assistHdr.text = @"Assist (from Settings)";
    assistHdr.textColor = UIColor.whiteColor;
    assistHdr.font = [UIFont boldSystemFontOfSize:12];
    [panel addSubview:assistHdr];
    
    // Assist items switch
    _assistItemsSwitch = [UISwitch new];
    _assistItemsSwitch.on = YES;
    _assistItemsSwitch.frame = CGRectMake(12, 100, 0, 0); // frame set by layout
    [panel addSubview:_assistItemsSwitch];
    
    // Assist sell switch
    _assistSellSwitch = [UISwitch new];
    _assistSellSwitch.on = NO;
    _assistSellSwitch.frame = CGRectMake(12 + 100, 100, 0, 0); // frame set by layout
    [panel addSubview:_assistSellSwitch];
    
    // Assist board switch
    _assistBoardSwitch = [UISwitch new];
    _assistBoardSwitch.on = NO;
    _assistBoardSwitch.frame = CGRectMake(12 + 200, 100, 0, 0); // frame set by layout
    [panel addSubview:_assistBoardSwitch];
    
    // Assist loot switch
    _assistLootSwitch = [UISwitch new];
    _assistLootSwitch.on = NO;
    _assistLootSwitch.frame = CGRectMake(12 + 300, 100, 0, 0); // frame set by layout
    [panel addSubview:_assistLootSwitch];
    
    // Layout assist switches properly
    CGFloat switchY = 100;
    _assistItemsSwitch.frame = CGRectMake(12, switchY, 140, 30);
    _assistSellSwitch.frame = CGRectMake(12 + 150, switchY, 120, 30);
    _assistBoardSwitch.frame = CGRectMake(12 + 270, switchY, 120, 30);
    _assistLootSwitch.frame = CGRectMake(12 + 390, switchY, 120, 30);
    
    // 4 assist toggle buttons - tags 0..3 correspond to assistItems/assistSell/assistBoard/assistLoot
    NSArray *titles = @[@"G", @"B", @"X", @"N"];
    CGFloat bx = 12;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(bx, switchY + 40, 44, 28);
        b.tag = i; // 0..3
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(onAssist:) forControlEvents:UIControlEventTouchUpInside];
        [panel addSubview:b];
        bx += 54;
    }
}

- (void)onTab:(UISegmentedControl *)seg {
    NSInteger idx = seg ? seg.selectedSegmentIndex : 0;
    for (NSInteger i = 0; i < (NSInteger)self.pages.count; i++) {
        self.pages[i].hidden = (i != idx);
    }
}

#pragma mark - Manual page (kept) + Assist settings moved here

- (UIView *)buildManualView:(CGRect)frame {
    UIScrollView *v = [[UIScrollView alloc] initWithFrame:frame];
    v.alwaysBounceVertical = YES;

    CGFloat y = 10;
    UILabel *modeLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 260, 20)];
    modeLbl.text = @"Mode (Assist / Manual only)";
    modeLbl.textColor = UIColor.lightGrayColor;
    modeLbl.font = [UIFont systemFontOfSize:12];
    [v addSubview:modeLbl];
    y += 24;

    // ONLY Assist / Manual (Auto removed)
    self.modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Assist", @"Manual"]];
    self.modeSeg.frame = CGRectMake(12, y, 220, 30);
    self.modeSeg.selectedSegmentIndex = 0;
    [self.modeSeg addTarget:self action:@selector(onModeChanged:) forControlEvents:UIControlEventValueChanged];
    [v addSubview:self.modeSeg];
    y += 42;

    self.manualEcon = [[UILabel alloc] initWithFrame:CGRectMake(12, y, frame.size.width-24, 20)];
    self.manualEcon.textColor = UIColor.whiteColor;
    self.manualEcon.font = [UIFont systemFontOfSize:12];
    self.manualEcon.text = @"Manual Econ/Hunt/Status";
    [v addSubview:self.manualEcon];
    y += 28;

    // Floor (tftmod.manualFloor2) - values seen: 0,10,20,30,40,50
    y = [self addSegmentRowTo:v y:y label:@"Floor" items:@[@"0",@"10",@"20",@"30",@"40",@"50"] selected:3 action:@selector(onManualOpt:) out:&_floorSeg] ;
    // Style/star up (tftmod.manualStarUp) - seen: C, +
    y = [self addSegmentRowTo:v y:y label:@"Style" items:@[@"C",@"+"] selected:0 action:@selector(onManualStarUpChanged:) out:&_styleSeg];
    // Level (tftmod.manualLevel) - seen 5..11
    y = [self addSegmentRowTo:v y:y label:@"Level" items:@[@"5",@"6",@"7",@"8",@"9",@"10",@"11"] selected:3 action:@selector(onManualLevelSegChanged:) out:&_levelSeg];

    // Action buttons (seen: onManualPick, onManualHunt, onManualSellJunk, onManualStop, onManualLevel)
    self.btnPick = [self smallButton:@"Pick" frame:CGRectMake(12,y,60,30) action:@selector(onManualPick)];
    self.btnHunt = [self smallButton:@"Hunt" frame:CGRectMake(78,y,60,30) action:@selector(onManualHunt)];
    self.btnSellJunk = [self smallButton:@"Sell" frame:CGRectMake(144,y,60,30) action:@selector(onManualSellJunk)];
    self.btnStop = [self smallButton:@"Stop" frame:CGRectMake(210,y,60,30) action:@selector(onManualStop)];
    self.btnLevel = [self smallButton:@"LevelUp" frame:CGRectMake(276,y,72,30) action:@selector(onManualLevel)];
    for (UIButton *b in @[self.btnPick,self.btnHunt,self.btnSellJunk,self.btnStop,self.btnLevel]) [v addSubview:b];
    y += 44;

    // --- Assist settings moved from Settings into Manual ---
    UILabel *assistHdr = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 320, 20)];
    assistHdr.text = @"Assist (moved from Settings)";
    assistHdr.textColor = UIColor.whiteColor;
    assistHdr.font = [UIFont boldSystemFontOfSize:13];
    [v addSubview:assistHdr];
    y += 26;

    // Switches for tftmod.assistItems/Sell/Board/Loot (names seen in binary)
    y = [self addSwitchRowTo:v y:y label:@"Assist items (tftmod.assistItems)" key:@"tftmod.assistItems" out:&_assistItemsSwitch action:@selector(onAssistSwitchChanged:)];
    y = [self addSwitchRowTo:v y:y label:@"Assist sell (tftmod.assistSell)"   key:@"tftmod.assistSell"  out:&_assistSellSwitch  action:@selector(onAssistSwitchChanged:)];
    y = [self addSwitchRowTo:v y:y label:@"Assist board (tftmod.assistBoard)" key:@"tftmod.assistBoard" out:&_assistBoardSwitch action:@selector(onAssistSwitchChanged:)];
    y = [self addSwitchRowTo:v y:y label:@"Assist loot (tftmod.assistLoot)"   key:@"tftmod.assistLoot"  out:&_assistLootSwitch  action:@selector(onAssistSwitchChanged:)];
    y += 6;

    // 4 assist toggle buttons (seen in buildManualView/loadAssist/onAssist:)
    // Real binary creates 4 buttons with labels G,B,X,N (icon-font glyph slots) and tags 0..3.
    UILabel *assistBtnsLbl = [[UILabel alloc] initWithFrame:CGRectMake(12,y,frame.size.width-24,18)];
    assistBtnsLbl.text = @"Assist buttons (binary glyphs: G,B,X,N -> tags 0..3)";
    assistBtnsLbl.textColor = UIColor.lightGrayColor;
    assistBtnsLbl.font = [UIFont systemFontOfSize:11];
    [v addSubview:assistBtnsLbl];
    y += 22;

    NSArray *titles = @[@"G", @"B", @"X", @"N"]; // glyph slots as seen in disassembly
    NSMutableArray *btns = [NSMutableArray array];
    CGFloat bx = 12;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(bx, y, 44, 30);
        b.tag = i; // 0..3
        [b setTitle:titles[i] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(onAssist:) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:b];
        [btns addObject:b];
        bx += 50;
    }
    self.assistBtns = btns;
    y += 40;

    // helper note
    UILabel *map = [[UILabel alloc] initWithFrame:CGRectMake(12,y,frame.size.width-24,36)];
    map.numberOfLines = 2;
    map.textColor = UIColor.grayColor;
    map.font = [UIFont systemFontOfSize:10];
    map.text = @"tag0=assistItems, tag1=assistSell, tag2=assistBoard, tag3=assistLoot (from loadAssist/onAssist)";
    [v addSubview:map];
    y += 44;

    self.manualStatus = [[UILabel alloc] initWithFrame:CGRectMake(12,y,frame.size.width-24,20)];
    self.manualStatus.textColor = UIColor.lightGrayColor;
    self.manualStatus.font = [UIFont systemFontOfSize:12];
    self.manualStatus.text = @"Status: ready";
    [v addSubview:self.manualStatus];
    y += 30;

    v.contentSize = CGSizeMake(frame.size.width, y + 20);
    return v;
}

- (CGFloat)addSegmentRowTo:(UIView *)v y:(CGFloat)y label:(NSString *)label items:(NSArray<NSString *> *)items selected:(NSInteger)sel action:(SEL)action out:(UISegmentedControl * __strong *)out {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(12, y, 320, 18)];
    l.text = label;
    l.textColor = UIColor.lightGrayColor;
    l.font = [UIFont systemFontOfSize:11];
    [v addSubview:l];
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:items];
    seg.frame = CGRectMake(12, y+20, MIN(520, v.bounds.size.width-24), 28);
    seg.selectedSegmentIndex = sel;
    [seg addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [v addSubview:seg];
    if (out) *out = seg;
    return y + 56;
}

- (CGFloat)addSwitchRowTo:(UIView *)v y:(CGFloat)y label:(NSString *)label key:(NSString *)key out:(UISwitch * __strong *)out action:(SEL)action {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(12, y+4, v.bounds.size.width-90, 20)];
    l.text = label;
    l.textColor = UIColor.whiteColor;
    l.font = [UIFont systemFontOfSize:12];
    [v addSubview:l];
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(v.bounds.size.width-70, y, 51, 31)];
    sw.on = [[NSUserDefaults standardUserDefaults] boolForKey:key];
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [v addSubview:sw];
    if (out) *out = sw;
    return y + 36;
}

- (UIButton *)smallButton:(NSString *)title frame:(CGRect)frame action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = frame;
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    b.layer.cornerRadius = 8;
    return b;
}

#pragma mark - Mode / manual actions (reconstructed)

- (void)onModeChanged:(UISegmentedControl *)seg {
    // Original supported Auto/Assist/Manual. Requested: keep only Assist and Manual.
    NSString *mode = (seg.selectedSegmentIndex == 0) ? @"Assist" : @"Manual";
    [self setStatus:[NSString stringWithFormat:@"San sang - Mode: %@", mode] ok:YES];
    [self saveManualGoals];
    [self renderManual];
}

- (void)onManualOpt:(UISegmentedControl *)seg { [self saveManualGoals]; [self renderManual]; }
- (void)onManualStarUpChanged:(UISegmentedControl *)seg { [self saveManualGoals]; [self renderManual]; }
- (void)onManualLevelSegChanged:(UISegmentedControl *)seg { [self saveManualGoals]; [self renderManual]; }

- (void)onManualPick { [self manualReq:@"pick"]; /* renderPicker */ }
- (void)onManualHunt { [self manualReq:@"hunt"]; }
- (void)onManualSellJunk { [self manualReq:@"sell_junk"]; }
- (void)onManualStop { [self manualReq:@"stop"]; }
- (void)onManualLevel { [self manualReq:@"level"]; }

- (void)manualReq:(NSString *)cmd {
    // Dispatches through the shared manual bridge (ModFeatures -> UE5 bridge / Alune).
    alune::ManualBridge::post(cmd.UTF8String);
    [self addLog:[NSString stringWithFormat:@"[manual] %@", cmd] color:UIColor.whiteColor];
}

- (void)saveManualGoals {
    // Keys evidenced: tftmod.manualFloor2, tftmod.manualStarUp, tftmod.manualLevel, tftmod.manualGoals
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray *floors = @[@"0",@"10",@"20",@"30",@"40",@"50"];
    NSArray *styles = @[@"C",@"+"];
    NSArray *levels = @[@"5",@"6",@"7",@"8",@"9",@"10",@"11"];
    if (self.floorSeg) [ud setObject:floors[self.floorSeg.selectedSegmentIndex] forKey:@"tftmod.manualFloor2"];
    if (self.styleSeg) [ud setObject:styles[self.styleSeg.selectedSegmentIndex] forKey:@"tftmod.manualStarUp"];
    if (self.levelSeg) [ud setObject:levels[self.levelSeg.selectedSegmentIndex] forKey:@"tftmod.manualLevel"];
    // tftmod.manualGoals is a richer structure in original; preserved as placeholder.
    // autosync
}

- (void)renderManual {
    // Original updates manualEcon/manualHunt/manualStatus from game state.
    NSString *mode = (self.modeSeg.selectedSegmentIndex == 0) ? @"Assist" : @"Manual";
    self.manualStatus.text = [NSString stringWithFormat:@"Status: %@ mode (reconstructed stub)", mode];
}

#pragma mark - Assist (moved from Settings) (seen: onAssist:, loadAssist)

- (void)loadAssist {
    // Evidence from disassembly: loads 4 bools in order into internal flags
    // tftmod.assistItems, tftmod.assistSell, tftmod.assistBoard, tftmod.assistLoot
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    BOOL a0 = [ud boolForKey:@"tftmod.assistItems"];
    BOOL a1 = [ud boolForKey:@"tftmod.assistSell"];
    BOOL a2 = [ud boolForKey:@"tftmod.assistBoard"];
    BOOL a3 = [ud boolForKey:@"tftmod.assistLoot"];

    // If defaults are unset, original behavior is unknown; keep off unless previously saved.
    if (self.assistItemsSwitch) self.assistItemsSwitch.on = a0;
    if (self.assistSellSwitch)  self.assistSellSwitch.on = a1;
    if (self.assistBoardSwitch) self.assistBoardSwitch.on = a2;
    if (self.assistLootSwitch)  self.assistLootSwitch.on = a3;

    // Sync 4 assist buttons (tags 0..3)
    NSArray *vals = @[@(a0),@(a1),@(a2),@(a3)];
    for (UIButton *b in self.assistBtns) {
        if (b.tag >= 0 && b.tag < (NSInteger)vals.count) {
            b.selected = [vals[b.tag] boolValue];
            b.alpha = b.selected ? 1.0 : 0.45;
        }
    }
}

- (void)onAssist:(UIButton *)sender {
    // Evidence: button tags 0..3 map to assistItems/Sell/Board/Loot.
    NSArray<NSString *> *keys = @[
        @"tftmod.assistItems",  // tag 0 (G glyph in binary)
        @"tftmod.assistSell",   // tag 1 (B)
        @"tftmod.assistBoard",  // tag 2 (X)
        @"tftmod.assistLoot"    // tag 3 (N)
    ];
    if (sender.tag < 0 || sender.tag >= (NSInteger)keys.count) return;
    NSString *key = keys[sender.tag];
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    BOOL nv = ![ud boolForKey:key];
    [ud setBool:nv forKey:key];
    // autosync
    [self loadAssist];
    [self addLog:[NSString stringWithFormat:@"[assist] %@ = %@", key, nv ? @"ON":@"OFF"] color:UIColor.whiteColor];
}

- (void)onAssistSwitchChanged:(UISwitch *)sw {
    NSString *key = nil;
    if (sw == self.assistItemsSwitch) key = @"tftmod.assistItems";
    else if (sw == self.assistSellSwitch) key = @"tftmod.assistSell";
    else if (sw == self.assistBoardSwitch) key = @"tftmod.assistBoard";
    else if (sw == self.assistLootSwitch) key = @"tftmod.assistLoot";
    if (!key) return;
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:key];
    // autosync
    [self loadAssist];
}

#pragma mark - Comp page (kept) (seen: buildCompView/onCompSeg/onAutoComp/onMetaReload/...)

- (UIView *)buildCompView:(CGRect)frame {
    UIView *v = [[UIView alloc] initWithFrame:frame];
    self.compSeg = [[UISegmentedControl alloc] initWithItems:@[@"Meta", @"Plan", @"Custom"]];
    self.compSeg.frame = CGRectMake(12, 10, 260, 30);
    self.compSeg.selectedSegmentIndex = 0;
    [self.compSeg addTarget:self action:@selector(onCompSeg:) forControlEvents:UIControlEventValueChanged];
    [v addSubview:self.compSeg];

    UIButton *autoComp = [self smallButton:@"Auto Comp" frame:CGRectMake(12, 50, 90, 30) action:@selector(onAutoComp)];
    UIButton *reload = [self smallButton:@"Reload" frame:CGRectMake(108, 50, 70, 30) action:@selector(onMetaReload)];
    UIButton *useCustom = [self smallButton:@"Use Custom" frame:CGRectMake(184, 50, 90, 30) action:@selector(onCustomUse)];
    UIButton *clearCustom = [self smallButton:@"Clear" frame:CGRectMake(280, 50, 60, 30) action:@selector(onCustomClear)];
    [v addSubview:autoComp]; [v addSubview:reload]; [v addSubview:useCustom]; [v addSubview:clearCustom];
    self.autoCompBtn = autoComp;

    self.compInfo = [[UILabel alloc] initWithFrame:CGRectMake(12, 90, frame.size.width-24, 60)];
    self.compInfo.numberOfLines = 3;
    self.compInfo.textColor = UIColor.lightGrayColor;
    self.compInfo.font = [UIFont systemFontOfSize:12];
    self.compInfo.text = @"Meta source: api-hc.metatft.com / TFTModMetaIndex / DDragon";
    [v addSubview:self.compInfo];

    self.compScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 160, frame.size.width, frame.size.height-160)];
    [v addSubview:self.compScroll];
    return v;
}

- (void)onCompSeg:(UISegmentedControl *)seg { [self addLog:@"[comp] segment changed" color:UIColor.whiteColor]; }
- (void)onAutoComp { [self addLog:@"[comp] onAutoComp" color:UIColor.whiteColor]; }
- (void)onMetaReload { [self addLog:@"[comp] onMetaReload" color:UIColor.whiteColor]; /* TFTModMetaFetch */ }
- (void)onCustomUse { [self addLog:@"[comp] onCustomUse" color:UIColor.whiteColor]; }
- (void)onCustomClear { [self.customComp removeAllObjects]; [self addLog:@"[comp] onCustomClear" color:UIColor.whiteColor]; }

#pragma mark - Skin page (kept) (seen: buildSkinView/onSkinKind/filterSkin/...)

- (UIView *)buildSkinView:(CGRect)frame {
    UIView *v = [[UIView alloc] initWithFrame:frame];
    self.skinKindSeg = [[UISegmentedControl alloc] initWithItems:@[@"Tactician", @"Arena", @"Boom"]];
    self.skinKindSeg.frame = CGRectMake(12, 10, 280, 30);
    self.skinKindSeg.selectedSegmentIndex = 0;
    [self.skinKindSeg addTarget:self action:@selector(onSkinKind:) forControlEvents:UIControlEventValueChanged];
    [v addSubview:self.skinKindSeg];

    self.skinSearch = [[UITextField alloc] initWithFrame:CGRectMake(12, 50, frame.size.width-140, 32)];
    self.skinSearch.placeholder = @"Search (T)";
    self.skinSearch.borderStyle = UITextBorderStyleRoundedRect;
    self.skinSearch.delegate = self;
    [self.skinSearch addTarget:self action:@selector(filterSkin) forControlEvents:UIControlEventEditingChanged];
    [v addSubview:self.skinSearch];

    self.skinClearBtn = [self smallButton:@"X" frame:CGRectMake(frame.size.width-120,50,40,32) action:@selector(onSkinClear)];
    UIButton *reload = [self smallButton:@"R" frame:CGRectMake(frame.size.width-74,50,40,32) action:@selector(onSkinReload)];
    [v addSubview:self.skinClearBtn]; [v addSubview:reload];

    self.skinInfo = [[UILabel alloc] initWithFrame:CGRectMake(12, 90, frame.size.width-24, 20)];
    self.skinInfo.textColor = UIColor.lightGrayColor;
    self.skinInfo.font = [UIFont systemFontOfSize:12];
    self.skinInfo.text = @"Skin info";
    [v addSubview:self.skinInfo];

    self.skinTable = [[UITableView alloc] initWithFrame:CGRectMake(0, 120, frame.size.width, frame.size.height-120) style:UITableViewStylePlain];
    self.skinTable.dataSource = self;
    self.skinTable.delegate = self;
    [v addSubview:self.skinTable];
    return v;
}

- (void)onSkinKind:(UISegmentedControl *)seg { [self onSkinReload]; }
- (void)filterSkin { [self.skinTable reloadData]; }
- (void)onSkinClear { self.skinSearch.text = @""; [self filterSkin]; }
- (void)onSkinReload {
    // Original loads from TFTModPortraits / DDragon / local assets (tftmod.arena/boom etc.)
    NSString *kind = @[@"Tactician",@"Arena",@"Boom"][self.skinKindSeg.selectedSegmentIndex];
    self.skinInfo.text = [NSString stringWithFormat:@"Loading %@...", kind];
    [self addLog:[NSString stringWithFormat:@"[skin] reload %@", kind] color:UIColor.whiteColor];
}
- (void)pickSkin:(NSDictionary *)row {
    // Original applies selected skin (setSkinChosen:path:kind:)
    self.skinChosen = row[@"name"] ?: @"";
    self.skinInfo.text = [NSString stringWithFormat:@"Chosen: %@", self.skinChosen];
}

#pragma mark - UITableView (skin list)

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.skinRows.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"c"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    NSDictionary *row = self.skinRows[indexPath.row];
    cell.textLabel.text = row[@"name"] ?: @"";
    cell.detailTextLabel.text = row[@"id"] ?: @"";
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [self pickSkin:self.skinRows[indexPath.row]];
}

#pragma mark - Status / log

- (void)setStatus:(NSString *)text ok:(BOOL)ok {
    if (!self.statusLabel) {
        // best-effort: log-only when status label not wired in this reconstruction
        [self addLog:text color:ok ? UIColor.systemGreenColor : UIColor.systemOrangeColor];
        return;
    }
    self.statusLabel.text = text;
    self.statusLabel.textColor = ok ? UIColor.systemGreenColor : UIColor.systemOrangeColor;
    if (self.floatHintBubble) [self layoutFloatBar]; // refresh hint bubble text/size
    [self addLog:text color:self.statusLabel.textColor];
}

- (void)tickImGui:(NSTimer *)timer {
    (void)timer;
    [self renderImGuiFrame];
}

- (void)renderImGuiFrame {
    if (self.panel.hidden) { self.imguiTimer.fireDate = [NSDate distantFuture]; return; }
    // applyHideCapture (tftmod.dylib): hide the ImGui surface during screen capture.
    if (alune::ModFeatures::shared().hide_capture() && [UIScreen mainScreen].isCaptured) {
        self.glView.hidden = YES;
        weave_menu::set_visible(false);
        return;
    }
    self.glView.hidden = NO;
    weave_menu::set_visible(true);
    if (!ImGui::GetCurrentContext()) return;
    if (!self.glReady) return;

    // Adaptive frame pacing: when no touch is down and the animations have
    // settled (no path this frame), drop to a 10 FPS maintenance tick. A
    // touch-up on any part of the surface resumes 30 FPS; the max-clamped
    // DeltaTime in ImGui_ImplIOS_NewFrame keeps animation math correct across
    // the gap. This is the main CPU/GPU saver — idle menus redraw 3x less.
    static int s_settledFrames = 0;
    ImGuiIO &pacingIO = ImGui::GetIO();
    BOOL touched = pacingIO.MouseDown[0];
    BOOL settled = !touched && weave_menu::animations_settled();
    if (settled) {
        if (++s_settledFrames >= 3) {
            s_settledFrames = 0;
            self.imguiTimer.fireDate = [NSDate dateWithTimeIntervalSinceNow:(1.0 / 10.0)];
        } else {
            self.imguiTimer.fireDate = [NSDate dateWithTimeIntervalSinceNow:(1.0 / 30.0)];
        }
    } else {
        s_settledFrames = 0;
        self.imguiTimer.fireDate = [NSDate dateWithTimeIntervalSinceNow:(1.0 / 30.0)];
    }

    TFTModImGuiEAGLView *glView = (TFTModImGuiEAGLView *)self.glView;
    [glView makeCurrent];

    BOOL pendingRelease = [glView consumePendingRelease];
    ImGui_ImplIOS_NewFrame();
    if (pendingRelease) ImGui::GetIO().MouseDown[0] = false;
    weave_menu::render();
    ImGui::Render();
    ImGui_ImplOpenGLES2_RenderDrawLists(ImGui::GetDrawData());
    [glView present];
}
- (void)addLog:(NSString *)line color:(UIColor *)color {
    if (!line) return;
    [self.log addObject:line];
    // Original also renders colored log lines in UI.
    NSLog(@"[TFTModUI] %@", line);
}

@end

#pragma mark - Notes on removed features (for reference only)
/*
REMOVED (requested):
- Media tab / media feature: buildMediaView, ensureMediaWebView, layoutMediaControls,
  onMediaGo/YouTube/Google/Back/Forward/Reload/PauseVideo/CycleSize, mediaWebView/mediaUrlField,
  key tftmod.v3.mediaLastUrl.
- Auto tab / auto feature: buildAutoView, renderAuto, auto targets/log/brain UI,
  onFloatToggleAuto, auto mode selection, key tftmod.auto.targets.
- Settings tab: buildSettingsView. Assist settings were moved into Manual (see buildManualView).

KEPT:
- Manual + Assist mode only.
- Manual controls and assist toggles (items/sell/board/loot) in Manual page.
- Comp and Skin tabs.
*/
