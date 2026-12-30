// Feature services ported from D:\IPA\extracted\tftmod.dylib and
// D:\IPA\extracted\ResourceManager.dylib.
#import "mod_features.hpp"
#import "manual_bridge.hpp"
#import "alune_ios_backend.hpp"
#import "ue5_bridge.hpp"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#include <algorithm>

namespace alune {

static NSString* tft_docs_dir() {
    static NSString* dir = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray* paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString* base = paths.count ? paths[0] : NSHomeDirectory();
        dir = [base stringByAppendingPathComponent:@"tft-mod"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    });
    return dir;
}

static void ensure_subdir(NSString* sub) {
    NSString* p = [tft_docs_dir() stringByAppendingPathComponent:sub];
    [[NSFileManager defaultManager] createDirectoryAtPath:p
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
}

static void fetch_json(const std::string& url, NSString* path, void (^done)(NSData* data, NSError* err)) {
    @autoreleasepool {
        NSURL* u = [NSURL URLWithString:[NSString stringWithUTF8String:url.c_str()]];
        if (!u) { done(nil, nil); return; }
        NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:u];
        req.timeoutInterval = 12.0;
        [req setValue:@"Mozilla/5.0 (compatible; tft-data-fetch/1.0)" forHTTPHeaderField:@"User-Agent"];
        [req setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"];
        NSURLSessionDataTask* task = [[NSURLSession sharedSession] dataTaskWithRequest:req
            completionHandler:^(NSData* data, NSURLResponse* resp, NSError* err) {
                @autoreleasepool {
                    if (!err && data.length) {
                        [data writeToFile:path options:NSDataWritingAtomic error:nil];
                    }
                    if (done) done(data, err);
                }
            }];
        [task resume];
    }
}

ModFeatures& ModFeatures::shared() {
    static ModFeatures f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f.load_cached_comps();
        [[NSNotificationCenter defaultCenter] addObserverForName:@"TFTModManualRequest"
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification* note) {
                NSString* c = note.userInfo[@"cmd"];
                if (c.length) ModFeatures::shared().dispatch(c.UTF8String);
            }];
    });
    return f;
}

std::string ModFeatures::meta_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"comps_data.json"] UTF8String];
}

std::string ModFeatures::ddragon_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"ddragon/versions.json"] UTF8String];
}

std::string ModFeatures::portraits_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"portraits/champions.json"] UTF8String];
}

static std::string str_val(id obj, const char* fallback = "") {
    if (!obj || obj == [NSNull null]) return fallback;
    if ([obj isKindOfClass:[NSString class]]) return [(NSString*)obj UTF8String];
    return [[obj description] UTF8String];
}

static double num_val(id obj) {
    if (!obj || obj == [NSNull null]) return 0.0;
    if ([obj respondsToSelector:@selector(doubleValue)]) return [(NSNumber*)obj doubleValue];
    if ([obj isKindOfClass:[NSString class]]) return [(NSString*)obj doubleValue];
    return 0.0;
}

void ModFeatures::parse_comps(const std::string& json) {
    comps_.clear();
    @autoreleasepool {
        NSData* data = [NSData dataWithBytes:json.data() length:json.size()];
        id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray* list = nil;
        if ([root isKindOfClass:[NSArray class]]) {
            list = (NSArray*)root;
        } else if ([root isKindOfClass:[NSDictionary class]]) {
            for (NSString* key in @[@"comps", @"data", @"rows", @"items", @"records"]) {
                id v = root[key];
                if ([v isKindOfClass:[NSArray class]]) { list = v; break; }
            }
            if (!list) {
                for (NSString* key in root) {
                    id v = root[key];
                    if ([v isKindOfClass:[NSArray class]] && [(NSArray*)v count] > 3) { list = v; break; }
                }
            }
        }
        if (!list) {
            meta_status_ = "Meta: cached (unrecognized comp schema)";
            return;
        }
        for (id item in list) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary* d = (NSDictionary*)item;
            CompEntry e;
            e.name = str_val(d[@"name"] ?: d[@"comp_name"] ?: d[@"title"] ?: d[@"compName"]);
            id traits = d[@"traits"] ?: d[@"trait_names"] ?: d[@"trait_list"];
            if ([traits isKindOfClass:[NSArray class]]) {
                for (id t in traits) { if (!e.traits.empty()) e.traits += ", "; e.traits += str_val(t); }
            } else e.traits = str_val(traits);
            id units = d[@"units"] ?: d[@"champions"] ?: d[@"champs"];
            if ([units isKindOfClass:[NSArray class]]) {
                for (id u in units) {
                    NSString* n = nil;
                    if ([u isKindOfClass:[NSString class]]) n = u;
                    else if ([u isKindOfClass:[NSDictionary class]]) n = u[@"name"] ?: u[@"champion"] ?: u[@"champion_name"];
                    if (n.length) { if (!e.units.empty()) e.units += ", "; e.units += n.UTF8String; }
                }
            } else e.units = str_val(units);
            e.avg_place = num_val(d[@"avg_place"] ?: d[@"average_place"] ?: d[@"avgPlace"] ?: d[@"place"]);
            e.count = num_val(d[@"count"] ?: d[@"games"] ?: d[@"matches"] ?: d[@"play_count"]);
            if (!e.name.empty() || !e.units.empty()) {
                if (e.name.empty()) e.name = "Comp " + std::to_string(comps_.size() + 1);
                comps_.push_back(e);
            }
        }
        char buf[256];
        snprintf(buf, sizeof(buf), "Meta: %zu comps (MetaTFT queue 1100)", comps_.size());
        meta_status_ = buf;
    }
}

void ModFeatures::load_cached_comps() {
    @autoreleasepool {
        NSString* p = [tft_docs_dir() stringByAppendingPathComponent:@"comps_data.json"];
        NSData* d = [NSData dataWithContentsOfFile:p];
        if (d.length) {
            parse_comps(std::string((const char*)d.bytes, d.length));
        } else {
            meta_status_ = "Meta: no cache (press Reload Meta)";
        }
        NSDictionary* ud = @{};
        (void)ud;
        NSString* ver = [[NSUserDefaults standardUserDefaults] stringForKey:@"tftmod.ddragon.version"];
        if (ver.length) {
            char buf[160];
            snprintf(buf, sizeof(buf), "DDragon: %s (cached)", ver.UTF8String);
            ddragon_status_ = buf;
        }
        NSNumber* nch = [[NSUserDefaults standardUserDefaults] objectForKey:@"tftmod.portraits.count"];
        if (nch) {
            char buf[160];
            snprintf(buf, sizeof(buf), "Portraits: %d champs (cached)", nch.intValue);
            portraits_status_ = buf;
        }
    }
}

void ModFeatures::reload_meta() {
    meta_status_ = "Meta: fetching MetaTFT...";
    @autoreleasepool {
        NSString* path = [tft_docs_dir() stringByAppendingPathComponent:@"comps_data.json"];
        fetch_json("https://api-hc.metatft.com/tft-comps-api/comps_data?queue=1100", path,
            ^(NSData* data, NSError* err) {
                ModFeatures& f = ModFeatures::shared();
                if (err || !data.length) {
                    f.meta_status_ = "Meta: fetch failed (using cache)";
                    f.load_cached_comps();
                    return;
                }
                f.parse_comps(std::string((const char*)data.bytes, data.length));
                [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModMetaUpdated" object:nil];
            });
    }
}

void ModFeatures::refresh_ddragon() {
    ddragon_status_ = "DDragon: fetching versions...";
    ensure_subdir(@"ddragon");
    @autoreleasepool {
        NSString* path = [tft_docs_dir() stringByAppendingPathComponent:@"ddragon/versions.json"];
        fetch_json("https://ddragon.leagueoflegends.com/api/versions.json", path,
            ^(NSData* data, NSError* err) {
                ModFeatures& f = ModFeatures::shared();
                if (err || !data.length) { f.ddragon_status_ = "DDragon: fetch failed"; return; }
                id v = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSString* ver = ([v isKindOfClass:[NSArray class]] && [v count]) ? v[0] : nil;
                if (ver.length) {
                    [[NSUserDefaults standardUserDefaults] setObject:ver forKey:@"tftmod.ddragon.version"];
                    char buf[160];
                    snprintf(buf, sizeof(buf), "DDragon: %s", ver.UTF8String);
                    f.ddragon_status_ = buf;
                    [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModDDragonReady" object:nil];
                }
            });
    }
}

void ModFeatures::refresh_portraits() {
    portraits_status_ = "Portraits: fetching...";
    ensure_subdir(@"portraits");
    @autoreleasepool {
        NSString* ver = [[NSUserDefaults standardUserDefaults] stringForKey:@"tftmod.ddragon.version"];
        if (!ver.length) ver = @"15.22.1";
        NSString* url = [NSString stringWithFormat:
            @"https://ddragon.leagueoflegends.com/cdn/%@/data/en_US/tft-champion.json", ver];
        NSString* path = [tft_docs_dir() stringByAppendingPathComponent:@"portraits/champions.json"];
        fetch_json(url.UTF8String, path, ^(NSData* data, NSError* err) {
            ModFeatures& f = ModFeatures::shared();
            if (err || !data.length) { f.portraits_status_ = "Portraits: fetch failed"; return; }
            id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            id champs = [root isKindOfClass:[NSDictionary class]] ? root[@"data"] : nil;
            int count = [champs isKindOfClass:[NSDictionary class]] ? (int)[champs count] : 0;
            [[NSUserDefaults standardUserDefaults] setObject:@(count) forKey:@"tftmod.portraits.count"];
            char buf[160];
            snprintf(buf, sizeof(buf), "Portraits: %d champs cached", count);
            f.portraits_status_ = buf;
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModPortraitsUpdated" object:nil];
        });
    }
}

void ModFeatures::append_log(const std::string& line) {
    if (!command_log_.empty()) command_log_ += "\n";
    command_log_ += line;
    if (command_log_.size() > 6000) command_log_ = command_log_.substr(command_log_.size() - 6000);
}

std::string ModFeatures::dispatch(const std::string& cmd) {
    last_command_ = cmd;
    std::string result = "cmd: " + cmd;
    auto& eng = auto_engine();
    auto cfg = eng.config();
    bool cfg_changed = false;

    if (cmd == "stop" || cmd == "auto_off") {
        cfg.enabled = false; cfg_changed = true; eng.reset(); result = "auto disabled";
    } else if (cmd == "auto_on" || cmd == "auto") {
        cfg.enabled = true; cfg_changed = true; result = "auto enabled";
    } else if (cmd == "pause") {
        cfg.paused = !cfg.paused; cfg_changed = true;
        result = cfg.paused ? "auto paused" : "auto resumed";
    } else if (cmd == "suggest" || cmd == "hint") {
        result = "hint refreshed (Meta: " + meta_status_ + ")";
    } else {
        RpcId rpc_id;
        bool has_rpc = true;
        if (cmd == "roll" || cmd == "reroll") rpc_id = RpcId::ShopRoll;
        else if (cmd == "level" || cmd == "buy_xp" || cmd == "xp") rpc_id = RpcId::ShopExp;
        else if (cmd == "pick" || cmd == "buy") rpc_id = RpcId::ShopPurchase;
        else if (cmd == "sell_junk" || cmd == "sell") rpc_id = RpcId::ShopSell;
        else if (cmd == "lock") rpc_id = RpcId::ShopLock;
        else if (cmd == "augment1") rpc_id = RpcId::AugmentChoiceSelect;
        else if (cmd == "surrender") rpc_id = RpcId::MoveActor;
        else has_rpc = false;

        if (has_rpc) {
            IOSBackend backend;
            if (UE5Bridge::shared().ready() && backend.rpc(rpc_id, 0)) {
                result = "UE5 RPC sent: " + cmd;
            } else {
                result = "UE5 bridge not ready; " + cmd + " not sent";
            }
        } else if (cmd == "hunt" || cmd == "queue" || cmd == "accept") {
            result = "UE5 bridge " + std::string(UE5Bridge::shared().ready() ? "ready" : "not ready")
                   + "; " + cmd + " requires game hook";
        }
    }
    if (cfg_changed) save_config(cfg);
    append_log(result);
    return result;
}

void ModFeatures::open_url(const std::string& url) {
    @autoreleasepool {
        NSURL* u = [NSURL URLWithString:[NSString stringWithUTF8String:url.c_str()]];
        if (!u) return;
        UIApplication* app = [UIApplication sharedApplication];
        SEL sel = sel_registerName("openURL:options:completionHandler:");
        if ([app respondsToSelector:sel]) {
            ((void(*)(id, SEL, id, id, void(^)(BOOL)))objc_msgSend)(app, sel, u, @{}, nil);
        }
    }
}

void ModFeatures::open_telegram() {
    // Only feature in ResourceManager.dylib: _OgiosTelegramInit opens t.me/TiOSVN#ogio
    open_url("https://t.me/TiOSVN#ogio");
}

} // namespace alune
