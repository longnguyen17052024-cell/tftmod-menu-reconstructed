#import "alune_ios_backend.hpp"
#import "ue5_bridge.hpp"
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <sys/time.h>
#include <cstdio>

namespace alune {

// Button centers from Alune alune/images.py (1280x720 logical emulator resolution).
static CGPoint center_of(ButtonId b) {
    struct Box { int x0, y0, x1, y1; };
    Box box = {0, 0, 0, 0};
    switch (b) {
    case ButtonId::Play:              box = {890, 575, 1165, 655}; break;
    case ButtonId::Accept:            box = {516, 532, 764, 580};  break;
    case ButtonId::ExitQueue:         box = {720, 580, 788, 648};  break;
    case ButtonId::ExitNow:           box = {545, 412, 733, 450};  break;
    case ButtonId::Check:             box = {560, 380, 716, 428};  break;
    case ButtonId::CheckChoice:       box = {656, 406, 830, 460};  break;
    case ButtonId::CheckSurrender:    box = {655, 400, 810, 448};  break;
    case ButtonId::BuyXP:             box = {20, 600, 120, 690};   break;
    case ButtonId::ReturnToBoard:     box = {1155, 595, 1242, 682};break;
    case ButtonId::ChooseOne:         box = {636, 91, 693, 186};   break;
    case ButtonId::ChooseOneHidden:   box = {1155, 595, 1242, 682};break;
    case ButtonId::Surrender:         box = {395, 575, 545, 610};  break;
    case ButtonId::AugmentRoll1:      box = {285, 590, 345, 645};  break;
    case ButtonId::AugmentRoll2:      box = {610, 590, 670, 645};  break;
    case ButtonId::AugmentRoll3:      box = {935, 590, 995, 645};  break;
    case ButtonId::Augment1:          box = {195, 160, 435, 535};  break;
    case ButtonId::Augment2:          box = {520, 160, 760, 535};  break;
    case ButtonId::Augment3:          box = {845, 160, 1085, 535}; break;
    case ButtonId::StoreCard1:        box = {305, 20, 495, 255};   break;
    case ButtonId::StoreCard2:        box = {502, 20, 692, 255};   break;
    case ButtonId::StoreCard3:        box = {698, 20, 888, 255};   break;
    case ButtonId::StoreCard4:        box = {894, 20, 1084, 255};  break;
    case ButtonId::StoreCard5:        box = {1090, 20, 1275, 255}; break;
    }
    return CGPointMake((box.x0 + box.x1) / 2.0, (box.y0 + box.y1) / 2.0);
}

} // namespace alune

@implementation AluneIOSBridge

+ (AluneIOSBridge *)shared {
    static AluneIOSBridge *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[self alloc] init]; });
    return s;
}

static UIWindow *game_window(void) {
    UIApplication *app = [UIApplication sharedApplication];
    for (UIWindow *w in app.windows) {
        NSString *cn = NSStringFromClass([w class]);
        if ([cn containsString:@"TFTMod"]) continue;
        if (!w.hidden && w.bounds.size.width > 0) return w;
    }
    return nil;
}

// In-process touch synthesis: no ADB / no external touch daemon.
// Tries the UIKit private UIEvent/UITouch injection path first, then falls
// back to direct touchesBegan/Moved/Ended on the hit-tested game view.
- (BOOL)sendTapAtLogicalX:(int)x720 y:(int)y720 {
    UIWindow *win = game_window();
    if (!win) return NO;
    CGFloat sx = win.bounds.size.width / 1280.0;
    CGFloat sy = win.bounds.size.height / 720.0;
    CGPoint pt = CGPointMake(x720 * sx, y720 * sy);
    UIView *view = [win hitTest:pt withEvent:nil];
    if (!view) view = win.rootViewController.view;
    if (!view) return NO;

    Class tc = objc_getClass("UITouch");
    Class ec = objc_getClass("UIEvent");
    if (!tc || !ec) return NO;

    id touch = ((id(*)(id, SEL))objc_msgSend)((id)tc, sel_registerName("new"));
    if (!touch) return NO;
    SEL loc = sel_registerName("_setLocationInWindow:");
    if (![touch respondsToSelector:loc]) loc = sel_registerName("setLocationInWindow:");
    if ([touch respondsToSelector:loc]) {
        ((void(*)(id, SEL, CGPoint))objc_msgSend)(touch, loc, pt);
    }
    if ([touch respondsToSelector:sel_registerName("setView:")])
        ((void(*)(id, SEL, id))objc_msgSend)(touch, sel_registerName("setView:"), view);
    if ([touch respondsToSelector:sel_registerName("setWindow:")])
        ((void(*)(id, SEL, id))objc_msgSend)(touch, sel_registerName("setWindow:"), win);
    if ([touch respondsToSelector:sel_registerName("setTapCount:")])
        ((void(*)(id, SEL, NSUInteger))objc_msgSend)(touch, sel_registerName("setTapCount:"), 1);

    id ev = ((id(*)(id, SEL))objc_msgSend)((id)ec, sel_registerName("new"));
    BOOL sent = NO;
    SEL setTouches = sel_registerName("_setTouches:withEvent:");
    SEL sendEvt = sel_registerName("sendEvent:");
    UIApplication *app = [UIApplication sharedApplication];
    if (ev && [ev respondsToSelector:setTouches] && [app respondsToSelector:sendEvt]) {
        ((void(*)(id, SEL, id, id))objc_msgSend)(ev, setTouches, @[ touch ], touch);
        // Began -> Ended
        ((void(*)(id, SEL, NSUInteger))objc_msgSend)(touch, sel_registerName("setPhase:"), UITouchPhaseBegan);
        ((void(*)(id, SEL, id))objc_msgSend)(app, sendEvt, ev);
        ((void(*)(id, SEL, NSUInteger))objc_msgSend)(touch, sel_registerName("setPhase:"), UITouchPhaseEnded);
        ((void(*)(id, SEL, id))objc_msgSend)(app, sendEvt, ev);
        sent = YES;
    }
    if (!sent) {
        NSSet *touches = [NSSet setWithObject:touch];
        if ([touch respondsToSelector:sel_registerName("setPhase:")])
            ((void(*)(id, SEL, NSUInteger))objc_msgSend)(touch, sel_registerName("setPhase:"), UITouchPhaseBegan);
        [view touchesBegan:touches withEvent:nil];
        if ([touch respondsToSelector:sel_registerName("setPhase:")])
            ((void(*)(id, SEL, NSUInteger))objc_msgSend)(touch, sel_registerName("setPhase:"), UITouchPhaseEnded);
        [view touchesEnded:touches withEvent:nil];
        sent = YES;
    }
    return sent;
}

- (NSString *)probeSummary {
    const auto r = alune::UE5Bridge::shared().probe();
    std::string s = r.summary;
    if (!r.detail.empty()) { s += "\n"; s += r.detail; }
    return [NSString stringWithUTF8String:s.c_str()];
}
- (void)reprobe { alune::UE5Bridge::shared().reprobe(); }
- (BOOL)ue5Ready { return alune::UE5Bridge::shared().probe().ready ? YES : NO; }
- (BOOL)inGameDetected {
    if (![self ue5Ready]) return NO;
    static double last_scan = 0.0;
    static BOOL cached = NO;
    double now = alune::IOSBackend().now();
    if (now - last_scan >= 10.0) {
        cached = alune::UE5Bridge::shared().find_object("TFTShopPoolSubsystem") != 0 ? YES : NO;
        last_scan = now;
    }
    return cached;
}

@end

namespace alune {

// Last enriched snapshot, published for UI readers (Brain tab).
static Snapshot g_last_snapshot;

// Names are resolved at runtime through the discovered FNamePool, so these
// reads stay safe even when Riot renames internals (probe just reports MISS).
static int32_t read_int_prop(UE5Bridge& ue5, uint64_t obj, const char* prop, bool& ok) {
    int32_t v = 0;
    ok = ue5.get_prop(obj, prop, &v, 4);
    return v;
}

bool IOSBackend::poll(Snapshot& out) {
    out = Snapshot();
    UE5Bridge& ue5 = UE5Bridge::shared();
    const UE5ProbeResult& r = ue5.probe();
    out.backend_ready = r.ready;
    if (!r.ready) {
        out.state = GameState::Unknown;
        out.status = "[alune] UE5 bridge not ready; hooks disabled";
        return true;
    }
    // In-game presence is determined from live UE5 subsystems, not screenshots.
    // Throttle the object-array scan so polling never loads the game thread.
    static double last_scan = 0.0;
    static bool in_game_cached = false;
    const double now = IOSBackend().now();
    if (now - last_scan >= 10.0) {
        in_game_cached = ue5.find_object("TFTShopPoolSubsystem") != 0;
        last_scan = now;
    }
    if (!in_game_cached) {
        // Menu/lobby/queue screens are UI-only; once the reflection offsets are
        // fully validated they are driven by in-app touch coordinates below.
        out.status = "[alune] outside match (menu/lobby/queue)";
        return true;
    }
    out.state = GameState::InGame;
    out.status = "[alune] in-game (UE5 shop subsystem present)";

    // ---- Enrich the snapshot from live game state (throttled to 1 Hz) ----
    // PlayerState -> gold / level / health; TFTShopPlayerSubsystem -> shop
    // flags; round/stage/augment/carousel from the round + augment subsystems.
    static double last_enrich = 0.0;
    static Snapshot cached;
    if (now - last_enrich < 1.0) { out = cached; out.backend_ready = r.ready; return true; }
    last_enrich = now;

    bool ok = false;
    uint64_t ps = ue5.find_object("TFTPrivatePlayerState");
    if (!ps) ps = ue5.find_object("TFTPlayerState");
    if (ps) {
        int32_t g = read_int_prop(ue5, ps, "Gold", ok);
        if (ok) out.gold = g;
        // Ported from the updated build: health + level feed the Brain engine.
        int32_t hp = read_int_prop(ue5, ps, "PlayerHealth", ok);
        if (!ok) hp = read_int_prop(ue5, ps, "Health", ok);
        if (!ok) hp = read_int_prop(ue5, ps, "CurrentHealth", ok);
        if (ok) out.health = hp;
        int32_t lvl = read_int_prop(ue5, ps, "Level", ok);
        if (ok && lvl >= 1 && lvl <= 12) out.level = lvl;
        int32_t rr = read_int_prop(ue5, ps, "NumRerolls", ok);
        if (ok) out.rerolls = rr;
    }
    uint64_t shop = ue5.find_object("TFTShopPlayerSubsystem");
    if (shop) {
        // Shop present = shop UI live, so XP purchase is available this round.
        int32_t exp_cost = read_int_prop(ue5, shop, "ExpCost", ok);
        if (ok && exp_cost > 0) out.can_buy_xp = true;
    }
    uint64_t round_sub = ue5.find_object("TFTRoundSubsystem");
    if (round_sub) {
        uint8_t params[64]; memset(params, 0, sizeof(params));
        int32_t stage = -1, rnd = -1;
        if (ue5.invoke(round_sub, "GetCurrentStageNumber", params, 16)) memcpy(&stage, params, 4);
        memset(params, 0, sizeof(params));
        if (ue5.invoke(round_sub, "GetCurrentRoundNumber", params, 16)) memcpy(&rnd, params, 4);
        if (stage >= 0 && stage < 100) out.stage = stage;
        if (rnd >= 0 && rnd < 100) out.round = rnd;
        memset(params, 0, sizeof(params));
        int32_t planning = 0;
        if (ue5.invoke(round_sub, "IsPlanningPhase", params, 16)) memcpy(&planning, params, 4);
        out.planning = planning != 0;
        out.status = planning ? "[alune] in-game, planning phase" : "[alune] in-game";
        memset(params, 0, sizeof(params));
        int32_t aug = 0;
        if (ue5.invoke(round_sub, "IsInAugmentSelection", params, 16)) memcpy(&aug, params, 4);
        out.augment_offered = aug != 0;
        memset(params, 0, sizeof(params));
        int32_t armory = 0;
        if (ue5.invoke(round_sub, "IsInArmorySelection", params, 16)) memcpy(&armory, params, 4);
        (void)armory; // armory phase tracked for later sell/slot logic
    }
    uint64_t aug_sub = ue5.find_object("TFTAugmentPlayerSubsystem");
    if (aug_sub) {
        // AugmentChoiceInstances non-empty means an augment choice is live.
        int off = -1;
        if (ue5.find_property(aug_sub, "AugmentChoiceInstances", off) && off >= 0) {
            bool ok2 = false;
            uint64_t arr = ue5.read64_pub(aug_sub + off, ok2);
            out.augment_offered = out.augment_offered || (ok2 && arr != 0);
        }
    }
    uint64_t game_state = ue5.find_object("GameState");
    if (game_state) {
        int off = -1;
        if (ue5.find_property(game_state, "Carousels", off) && off >= 0) {
            bool ok2 = false;
            uint64_t arr = ue5.read64_pub(game_state + off, ok2);
            out.in_carousel = ok2 && arr != 0; // active carousel object present
        }
    }
    cached = out;
    g_last_snapshot = out; // published for the Brain tab via alune_last_snapshot()
    return true;
}

Snapshot ios_cached_snapshot() {
    return g_last_snapshot;
}

// Last cached snapshot for UI readers (Brain tab). Updated only inside poll().
Snapshot alune_last_snapshot() {
    return ios_cached_snapshot();
}

bool IOSBackend::tap(ButtonId button) {
    CGPoint p = center_of(button);
    return [[AluneIOSBridge shared] sendTapAtLogicalX:(int)p.x y:(int)p.y];
}

bool IOSBackend::tap_point(int x720, int y720) {
    return [[AluneIOSBridge shared] sendTapAtLogicalX:x720 y:y720];
}

bool IOSBackend::rpc(RpcId cmd, int arg0) {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return false;
    const char *cls = nullptr, *fn = nullptr;
    switch (cmd) {
    case RpcId::ShopRoll:            cls = "TFTShopPlayerSubsystem"; fn = "Server_ShopRoll"; break;
    case RpcId::ShopExp:             cls = "TFTShopPlayerSubsystem"; fn = "Server_ShopExp"; break;
    case RpcId::ShopPurchase:        cls = "TFTShopPlayerSubsystem"; fn = "Server_ShopPurchase"; break;
    case RpcId::ShopSell:            cls = "TFTShopPlayerSubsystem"; fn = "Server_ShopSell"; break;
    case RpcId::ShopLock:            cls = "TFTShopPlayerSubsystem"; fn = "Server_ShopLock"; break;
    case RpcId::AugmentChoiceSelect: cls = "TFTAugmentChoiceInstance"; fn = "Server_AugmentChoiceSelect"; break;
    case RpcId::AugmentChoiceReroll: cls = "TFTAugmentChoiceInstance"; fn = "Server_AugmentChoiceReroll"; break;
    case RpcId::ArmoryChoiceSelect:  cls = "TFTArmoryChoiceInstance"; fn = "Server_ArmoryChoiceSelect"; break;
    case RpcId::MoveActor:           cls = "TFTActor"; fn = "Server_MoveActor"; break;
    case RpcId::MoveTactician:       cls = "TFTTacticianPlayer"; fn = "Server_MoveTactician"; break;
    case RpcId::EquipItem:           cls = "TFTActor"; fn = "Server_EquipItem"; break;
    }
    if (!cls || !fn) return false;
    uintptr_t obj = ue5.find_object(cls);
    if (!obj) return false;
    return ue5.call_function(obj, fn, arg0);
}

double IOSBackend::now() {
    struct timeval tv;
    gettimeofday(&tv, nullptr);
    return (double)tv.tv_sec + (double)tv.tv_usec / 1000000.0;
}

void IOSBackend::log(const std::string& msg) {
    NSLog(@"%s", msg.c_str());
}

void load_config(Engine& engine) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    Config c = Config::defaults();
    if ([ud objectForKey:@"alune.enabled"]) c.enabled = [ud boolForKey:@"alune.enabled"];
    if ([ud objectForKey:@"alune.paused"]) c.paused = [ud boolForKey:@"alune.paused"];
    if ([ud objectForKey:@"alune.playNext"]) c.play_next_game = [ud boolForKey:@"alune.playNext"];
    if ([ud objectForKey:@"alune.queueTimeout"]) c.queue_timeout = (int)[ud integerForKey:@"alune.queueTimeout"];
    if ([ud objectForKey:@"alune.buyXpChance"]) c.buy_xp_chance = (int)[ud integerForKey:@"alune.buyXpChance"];
    if ([ud objectForKey:@"alune.surrenderEarly"]) c.surrender_early = [ud boolForKey:@"alune.surrenderEarly"];
    if ([ud objectForKey:@"alune.surrenderDelay"]) c.surrender_random_delay = (int)[ud integerForKey:@"alune.surrenderDelay"];
    if ([ud objectForKey:@"tftmod.v3.minGold"]) c.min_gold = (int)[ud integerForKey:@"tftmod.v3.minGold"];
    if ([ud objectForKey:@"tftmod.v3.maxGames"]) c.max_games = (int)[ud integerForKey:@"tftmod.v3.maxGames"];
    if ([ud objectForKey:@"tftmod.v3.maxHours"]) c.max_hours = [ud doubleForKey:@"tftmod.v3.maxHours"];
    NSString *cc = [ud stringForKey:@"tftmod.customComp"];
    if (cc.length) c.custom_comp = cc.UTF8String;
    NSString *traits = [ud stringForKey:@"alune.traits"];
    if (traits.length) {
        c.traits.clear();
        for (NSString *t in [traits componentsSeparatedByString:@","]) {
            NSString *s = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (s.length) c.traits.push_back(s.UTF8String);
        }
    }
    engine.set_config(c);
}

void save_config(const Config& cfg) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    [ud setBool:cfg.enabled forKey:@"alune.enabled"];
    [ud setBool:cfg.paused forKey:@"alune.paused"];
    [ud setBool:cfg.play_next_game forKey:@"alune.playNext"];
    [ud setInteger:cfg.queue_timeout forKey:@"alune.queueTimeout"];
    [ud setInteger:cfg.buy_xp_chance forKey:@"alune.buyXpChance"];
    [ud setBool:cfg.surrender_early forKey:@"alune.surrenderEarly"];
    [ud setInteger:cfg.surrender_random_delay forKey:@"alune.surrenderDelay"];
    std::string joined;
    for (size_t i = 0; i < cfg.traits.size(); ++i) {
        if (i) joined += ",";
        joined += cfg.traits[i];
    }
    [ud setInteger:cfg.min_gold forKey:@"tftmod.v3.minGold"];
    [ud setInteger:cfg.max_games forKey:@"tftmod.v3.maxGames"];
    [ud setDouble:cfg.max_hours forKey:@"tftmod.v3.maxHours"];
    if (!cfg.custom_comp.empty())
        [ud setObject:[NSString stringWithUTF8String:cfg.custom_comp.c_str()] forKey:@"tftmod.customComp"];
    [ud setObject:[NSString stringWithUTF8String:joined.c_str()] forKey:@"alune.traits"];
    // autosync
}

Engine& auto_engine() {
    static IOSBackend backend;
    static Engine engine(backend);
    static bool loaded = false;
    if (!loaded) { load_config(engine); loaded = true; }
    return engine;
}

} // namespace alune
