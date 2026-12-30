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
#include <cctype>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <sstream>

namespace alune {

// ---------------------------------------------------------------------------
// Self-contained SHA-256 (used to verify Cofi meta packages without extra libs)
// ---------------------------------------------------------------------------
namespace sha256_detail {
static const uint32_t K[64] = {
    0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
    0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
    0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
    0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
    0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
    0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
    0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
    0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffau,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
};
static inline uint32_t rotr(uint32_t x, unsigned n) { return (x >> n) | (x << (32 - n)); }
static std::string hex(const std::string& raw) {
    uint32_t h[8] = { 0x6a09e667u,0xbb67ae85u,0x3c6ef372u,0xa54ff53au,
                      0x510e527fu,0x9b05688cu,0x1f83d9abu,0x5be0cd19u };
    std::string msg = raw;
    uint64_t bitlen = (uint64_t)raw.size() * 8u;
    msg.push_back((char)0x80);
    while ((msg.size() % 64) != 56) msg.push_back(0);
    for (int i = 7; i >= 0; --i) msg.push_back((char)((bitlen >> (i * 8)) & 0xffu));
    uint32_t w[64];
    for (size_t off = 0; off < msg.size(); off += 64) {
        for (int i = 0; i < 16; ++i) {
            const unsigned char* p = (const unsigned char*)msg.data() + off + i * 4;
            w[i] = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
        }
        for (int i = 16; i < 64; ++i) {
            uint32_t s0 = rotr(w[i-15], 7) ^ rotr(w[i-15], 18) ^ (w[i-15] >> 3);
            uint32_t s1 = rotr(w[i-2], 17) ^ rotr(w[i-2], 19) ^ (w[i-2] >> 10);
            w[i] = w[i-16] + s0 + w[i-7] + s1;
        }
        uint32_t a=h[0], b=h[1], c=h[2], d=h[3], e=h[4], f=h[5], g=h[6], hh=h[7];
        for (int i = 0; i < 64; ++i) {
            uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
            uint32_t ch = (e & f) ^ (~e & g);
            uint32_t t1 = hh + S1 + ch + K[i] + w[i];
            uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
            uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            uint32_t t2 = S0 + maj;
            hh = g; g = f; f = e; e = d + t1;
            d = c; c = b; b = a; a = t1 + t2;
        }
        h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
    }
    static const char* digits = "0123456789abcdef";
    std::string out;
    out.reserve(64);
    for (int i = 0; i < 8; ++i)
        for (int j = 7; j >= 0; --j) {
            unsigned char b = (unsigned char)((h[i] >> (j * 4)) & 0xfu);
            out.push_back(digits[b]);
        }
    return out;
}
} // namespace sha256_detail

// ---------------------------------------------------------------------------
// Files, HTTP, JSON helpers
// ---------------------------------------------------------------------------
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

static NSString* file_in_docs(const char* name) {
    return [tft_docs_dir() stringByAppendingPathComponent:[NSString stringWithUTF8String:name]];
}

static void fetch_data(const std::string& url, NSDictionary* extraHeaders,
                       void (^done)(NSData* data, NSError* err)) {
    @autoreleasepool {
        NSURL* u = [NSURL URLWithString:[NSString stringWithUTF8String:url.c_str()]];
        if (!u) { done(nil, nil); return; }
        NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:u];
        req.timeoutInterval = 15.0;
        [req setValue:@"Mozilla/5.0 (compatible; tft-data-fetch/1.0)" forHTTPHeaderField:@"User-Agent"];
        [req setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"];
        if (extraHeaders) {
            for (NSString* k in extraHeaders) [req setValue:extraHeaders[k] forHTTPHeaderField:k];
        }
        NSURLSessionDataTask* task = [[NSURLSession sharedSession] dataTaskWithRequest:req
            completionHandler:^(NSData* data, NSURLResponse* resp, NSError* err) {
                @autoreleasepool { if (done) done(data, err); }
            }];
        [task resume];
    }
}

static void fetch_json(const std::string& url, NSString* path, void (^done)(NSData* data, NSError* err)) {
    fetch_data(url, nil, ^(NSData* data, NSError* err) {
        if (!err && data.length && path.length) [data writeToFile:path options:NSDataWritingAtomic error:nil];
        if (done) done(data, err);
    });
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

static std::string trim_str(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

static std::string lower_str(std::string s) {
    for (size_t i = 0; i < s.size(); ++i) s[i] = (char)tolower((unsigned char)s[i]);
    return s;
}

static std::vector<std::string> split_str(const std::string& s, char sep) {
    std::vector<std::string> out;
    size_t p = 0;
    while (p <= s.size()) {
        size_t e = s.find(sep, p);
        out.push_back(s.substr(p, e == std::string::npos ? e : e - p));
        if (e == std::string::npos) break;
        p = e + 1;
    }
    return out;
}

static std::string join_list(id obj, const char* subkey = nullptr) {
    if (!obj || obj == [NSNull null]) return "";
    if ([obj isKindOfClass:[NSString class]]) return [(NSString*)obj UTF8String];
    if ([obj isKindOfClass:[NSArray class]]) {
        std::string out;
        for (id e in (NSArray*)obj) {
            id v = (subkey && [e isKindOfClass:[NSDictionary class]]) ? e[[NSString stringWithUTF8String:subkey]] : e;
            std::string s = str_val(v);
            if (s.empty()) continue;
            if (!out.empty()) out += ", ";
            out += s;
        }
        return out;
    }
    return str_val(obj);
}

static std::string stamp_now() {
    time_t t = time(nullptr);
    struct tm tmv;
    localtime_r(&t, &tmv);
    char buf[32];
    snprintf(buf, sizeof(buf), "%02d:%02d:%02d", tmv.tm_hour, tmv.tm_min, tmv.tm_sec);
    return buf;
}

// ---------------------------------------------------------------------------
// ModFeatures
// ---------------------------------------------------------------------------
ModFeatures& ModFeatures::shared() {
    static ModFeatures f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f.load_cached_comps();
        f.rotate_logs();
        [[NSNotificationCenter defaultCenter] addObserverForName:@"TFTModManualRequest"
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification* note) {
                NSString* c = note.userInfo[@"cmd"];
                if (c.length) ModFeatures::shared().dispatch(c.UTF8String);
            }];
    });
    return f;
}

std::string ModFeatures::docs_dir() const { return [tft_docs_dir() UTF8String]; }
std::string ModFeatures::meta_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"comps_data.json"] UTF8String];
}
std::string ModFeatures::cofi_meta_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"meta/metatft.tsv"] UTF8String];
}
std::string ModFeatures::ddragon_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"ddragon/versions.json"] UTF8String];
}
std::string ModFeatures::portraits_path() const {
    return [[tft_docs_dir() stringByAppendingPathComponent:@"portraits/champions.json"] UTF8String];
}

const CompEntry* ModFeatures::find_comp(const std::string& name) const {
    if (name.empty()) return nullptr;
    for (size_t i = 0; i < comps_.size(); ++i) {
        if (lower_str(comps_[i].name) == lower_str(name)) return &comps_[i];
    }
    return nullptr;
}

void ModFeatures::write_file(const char* name, const std::string& text) const {
    @autoreleasepool {
        NSData* d = [NSData dataWithBytes:text.data() length:text.size()];
        [d writeToFile:file_in_docs(name) options:NSDataWritingAtomic error:nil];
    }
}

void ModFeatures::rotate_logs() const {
    @autoreleasepool {
        NSFileManager* fm = [NSFileManager defaultManager];
        NSString* log = file_in_docs("log.txt");
        NSDictionary* attr = [fm attributesOfItemAtPath:log error:nil];
        if (attr && (unsigned long long)attr.fileSize > 200000) {
            NSArray* chain = @[@"log.prev3.txt", @"log.prev2.txt", @"log.prev.txt"];
            for (NSInteger i = (NSInteger)chain.count - 1; i >= 0; --i) {
                NSString* src = file_in_docs(i == 0 ? "log.txt" : [chain[i-1] UTF8String]);
                NSString* dst = file_in_docs([chain[i] UTF8String]);
                [fm removeItemAtPath:dst error:nil];
                if ([fm fileExistsAtPath:src]) [fm moveItemAtPath:src toPath:dst error:nil];
            }
        }
    }
}

void ModFeatures::append_log(const std::string& line) {
    if (line.empty()) return;
    std::string stamped = "[" + stamp_now() + "] " + line;
    if (!command_log_.empty()) command_log_ += "\n";
    command_log_ += stamped;
    // Menu renders TextWrapped(command_log) every frame; TextWrapped cost grows
    // with character count. 1500 chars ≈ 25 lines — past that TextWrapped on
    // iPhone measurably contributes to the menu's frame time.
    if (command_log_.size() > 1500) command_log_ = command_log_.substr(command_log_.size() - 1500);
    // Trim to a line boundary so the cut isn't mid-line.
    size_t nl = command_log_.find('\n');
    if (nl != std::string::npos && command_log_.size() >= 1500) command_log_ = command_log_.substr(nl + 1);
    @autoreleasepool {
        NSFileManager* fm = [NSFileManager defaultManager];
        NSString* p = file_in_docs("log.txt");
        if (![fm fileExistsAtPath:p]) [fm createFileAtPath:p contents:nil attributes:nil];
        NSFileHandle* fh = [NSFileHandle fileHandleForWritingAtPath:p];
        if (fh) {
            [fh seekToEndOfFile];
            NSString* s = [NSString stringWithFormat:@"%s\n", stamped.c_str()];
            [fh writeData:[s dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        }
        static int rotate_counter = 0;
        if (++rotate_counter >= 32) { rotate_counter = 0; rotate_logs(); }
    }
}

void ModFeatures::write_state(const std::string& text) { write_file("state.txt", text); }
void ModFeatures::write_diag(const std::string& text) {
    last_diag_ = text;
    has_diag_ = !text.empty();
    write_file("diag.txt", text);
}
void ModFeatures::write_catalog(const std::string& text) { write_file("catalog.txt", text); }
void ModFeatures::write_stats(const std::string& text) { write_file("stats.txt", text); }

std::string ModFeatures::read_log() const {
    @autoreleasepool {
        NSData* d = [NSData dataWithContentsOfFile:file_in_docs("log.txt")];
        if (!d.length) return command_log_;
        std::string s((const char*)d.bytes, d.length);
        return s.size() > 12000 ? s.substr(s.size() - 12000) : s;
    }
}

std::string ModFeatures::read_diag() const {
    @autoreleasepool {
        NSData* d = [NSData dataWithContentsOfFile:file_in_docs("diag.txt")];
        return d.length ? std::string((const char*)d.bytes, d.length) : last_diag_;
    }
}

void ModFeatures::share_log() {
    @autoreleasepool {
        NSMutableArray* items = [NSMutableArray array];
        for (NSString* name in @[@"log.txt", @"diag.txt", @"state.txt"]) {
            NSString* p = file_in_docs(name.UTF8String);
            if ([[NSFileManager defaultManager] fileExistsAtPath:p]) [items addObject:p];
        }
        if (!items.count) { append_log("share: no log files"); return; }
        UIActivityViewController* vc = [[UIActivityViewController alloc] initWithActivityItems:items
                                                                        applicationActivities:nil];
        UIApplication* app = [UIApplication sharedApplication];
        UIViewController* top = nil;
        for (UIWindow* w in app.windows) {
            if (w.isKeyWindow && [w.rootViewController isKindOfClass:[UIViewController class]]) {
                top = w.rootViewController;
                while (top.presentedViewController) top = top.presentedViewController;
                break;
            }
        }
        if (!top) { append_log("share: no key window"); return; }
        if ([[UIDevice currentDevice].model containsString:@"iPad"]) {
            vc.popoverPresentationController.sourceView = top.view;
            vc.popoverPresentationController.sourceRect = CGRectMake(40, 80, 1, 1);
        }
        [top presentViewController:vc animated:YES completion:nil];
        append_log("share: opened log share sheet");
    }
}

void ModFeatures::copy_log() {
    @autoreleasepool {
        [UIPasteboard generalPasteboard].string = [NSString stringWithUTF8String:read_log().c_str()];
        append_log("copy: log copied to pasteboard");
    }
}

void ModFeatures::set_keep_awake(bool on) {
    keep_awake_ = on;
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"tftmod.v3.keepAwake"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    @autoreleasepool { [UIApplication sharedApplication].idleTimerDisabled = on; }
}

int ModFeatures::thermal_state() const {
    @autoreleasepool {
        if ([[NSProcessInfo processInfo] respondsToSelector:@selector(thermalState)])
            return (int)[NSProcessInfo processInfo].thermalState;
    }
    return 0;
}

void ModFeatures::set_hide_capture(bool on) {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"tftmod.v3.hideCapture"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
bool ModFeatures::hide_capture() const {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"tftmod.v3.hideCapture"];
}

void ModFeatures::reset_defaults() {
    @autoreleasepool {
        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        NSDictionary* all = [ud dictionaryRepresentation];
        for (NSString* k in all) {
            if ([k hasPrefix:@"tftmod."]) [ud removeObjectForKey:k];
        }
        [ud synchronize];
    }
    auto& eng = auto_engine();
    eng.set_config(Config::defaults());
    save_config(eng.config());
    append_log("reset defaults: tftmod.* cleared");
}

void ModFeatures::reset_layout() {
    @autoreleasepool {
        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        for (NSString* k in @[@"tftmod.iconCenter", @"tftmod.floatBarCenter",
                              @"tftmod.v3.iconX", @"tftmod.v3.iconY",
                              @"tftmod.v3.floatX", @"tftmod.v3.floatY"]) {
            [ud removeObjectForKey:k];
        }
        [ud synchronize];
    }
    append_log("reset layout: icon/float positions cleared");
}

void ModFeatures::enable_all_actions() {
    @autoreleasepool {
        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        for (NSString* k in @[@"tftmod.assistItems", @"tftmod.assistSell",
                              @"tftmod.assistBoard", @"tftmod.assistLoot",
                              @"tftmod.autoFlexEnabled", @"tftmod.unlockPlanEnabled",
                              @"tftmod.floatHintEnabled"]) {
            [ud setBool:YES forKey:k];
        }
        [ud synchronize];
    }
    append_log("enabled all assist actions");
}

void ModFeatures::report_tick_stall(double seconds) {
    if (seconds <= 0) return;
    last_stall_ = seconds;
    char buf[200];
    snprintf(buf, sizeof(buf), "tick stall: %.0fs without native tick; fast tick scheduled", seconds);
    append_log(buf);
    write_diag(buf);
}

// ---------------------------------------------------------------------------
// MetaTFT comps parsing (recursive: results.data.cluster_details / builds / ...)
// ---------------------------------------------------------------------------
static int array_score(NSArray* arr) {
    int best = 0;
    for (id item in arr) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary* d = (NSDictionary*)item;
        int sc = 0;
        for (NSString* k in @[@"name", @"comp_name", @"title", @"cluster_name", @"composition",
                              @"traits", @"trait_names", @"units", @"champions",
                              @"avg_place", @"average_place", @"count", @"games", @"augments"]) {
            if (d[k]) sc += 2;
        }
        if (sc > best) best = sc;
    }
    return best;
}

static NSArray* find_best_comp_array(id root, int depth) {
    if (depth > 6 || !root) return nil;
    NSArray* best = nil;
    int bestScore = 0;
    if ([root isKindOfClass:[NSArray class]]) {
        int sc = array_score((NSArray*)root);
        if (sc > bestScore) { bestScore = sc; best = (NSArray*)root; }
        if (bestScore >= 14) return best;
        for (id child in (NSArray*)root) {
            NSArray* found = find_best_comp_array(child, depth + 1);
            int fsc = found ? array_score(found) : 0;
            if (fsc > bestScore) { bestScore = fsc; best = found; }
        }
    } else if ([root isKindOfClass:[NSDictionary class]]) {
        for (NSString* key in (NSDictionary*)root) {
            NSArray* found = find_best_comp_array(root[key], depth + 1);
            int fsc = found ? array_score(found) : 0;
            if (fsc > bestScore) { bestScore = fsc; best = found; }
        }
    }
    return best;
}

static void add_comp(std::vector<CompEntry>& out, const CompEntry& e) {
    for (size_t i = 0; i < out.size(); ++i) {
        if (out[i].name == e.name && out[i].units == e.units) return;
    }
    if (!e.name.empty() || !e.units.empty()) out.push_back(e);
}

void ModFeatures::parse_comps(const std::string& json) {
    comps_.clear();
    @autoreleasepool {
        NSData* data = [NSData dataWithBytes:json.data() length:json.size()];
        id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray* list = find_best_comp_array(root, 0);
        if (!list) {
            meta_status_ = "Meta: cached (unrecognized comp schema)";
            return;
        }
        for (id item in list) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary* d = (NSDictionary*)item;
            CompEntry e;
            id cname = d[@"name"] ?: d[@"comp_name"] ?: d[@"title"] ?: d[@"compName"] ?: d[@"cluster_name"];
            e.name = str_val(cname);
            if (e.name.empty() && [d[@"builds"] isKindOfClass:[NSArray class]]) {
                NSArray* builds = d[@"builds"];
                if (builds.count) {
                    id b = builds[0];
                    e.name = str_val([b isKindOfClass:[NSDictionary class]] ? (b[@"name"] ?: b[@"comp_name"]) : b);
                }
            }
            e.traits = join_list(d[@"traits"] ?: d[@"trait_names"] ?: d[@"trait_list"] ?: d[@"traitNames"], nullptr);
            if (e.traits.empty()) {
                id td = d[@"trait_details"] ?: d[@"traits_data"];
                e.traits = join_list(td, "name");
            }
            id units = d[@"units"] ?: d[@"champions"] ?: d[@"champs"] ?: d[@"unit_items_processed"];
            if ([units isKindOfClass:[NSArray class]]) {
                for (id u in units) {
                    NSString* n = nil;
                    std::string items;
                    if ([u isKindOfClass:[NSString class]]) n = u;
                    else if ([u isKindOfClass:[NSDictionary class]]) {
                        n = u[@"name"] ?: u[@"champion"] ?: u[@"champion_name"] ?: u[@"unit"];
                        items = join_list(u[@"items"] ?: u[@"item_names"], "name");
                    }
                    if (n.length) {
                        if (!e.units.empty()) e.units += ", ";
                        e.units += n.UTF8String;
                    }
                    if (!items.empty()) {
                        if (!e.items.empty()) e.items += "; ";
                        e.items += items;
                    }
                }
            } else e.units = str_val(units);
            e.augments = join_list(d[@"augments"] ?: d[@"comp_augment_tiers"] ?: d[@"augments_tiers"], "name");
            e.avg_place = num_val(d[@"avg_place"] ?: d[@"average_place"] ?: d[@"avgPlace"] ?: d[@"place"]);
            e.count = num_val(d[@"count"] ?: d[@"games"] ?: d[@"matches"] ?: d[@"play_count"]);
            if (!e.items.empty() || !e.augments.empty()) {
                if (e.name.empty()) e.name = "Comp " + std::to_string(comps_.size() + 1);
                add_comp(comps_, e);
            }
        }
        if (comps_.empty()) {
            meta_status_ = "Meta: cached (empty comp list)";
            return;
        }
        char buf[256];
        snprintf(buf, sizeof(buf), "Meta: %zu comps (MetaTFT queue 1100)", comps_.size());
        meta_status_ = buf;
        std::string catalog;
        for (size_t i = 0; i < comps_.size(); ++i) {
            char line[512];
            snprintf(line, sizeof(line), "%zu. %s | %s | %s | avg %.2f | n=%.0f\n",
                     i + 1, comps_[i].name.c_str(), comps_[i].traits.c_str(),
                     comps_[i].units.c_str(), comps_[i].avg_place, comps_[i].count);
            catalog += line;
        }
        write_catalog(catalog);
        char sbuf[160];
        snprintf(sbuf, sizeof(sbuf), "comps=%zu\n", comps_.size());
        write_stats(sbuf);
    }
}

// Cofi /meta/metatft.tsv loader (header-aware tab-separated rows)
void ModFeatures::parse_tsv(const std::string& tsv, const std::string& prefix) {
    std::vector<CompEntry> parsed;
    auto lines = split_str(tsv, '\n');
    std::vector<std::string> header;
    int ciName = 0, ciTraits = 1, ciUnits = 2, ciAvg = 3, ciCount = 4;
    bool haveHeader = false;
    for (size_t li = 0; li < lines.size(); ++li) {
        std::string line = trim_str(lines[li]);
        if (line.empty() || line[0] == '#') continue;
        auto cols = split_str(line, '\t');
        if (cols.size() < 3) continue;
        std::string low0 = lower_str(trim_str(cols[0]));
        if (low0.find("comp") != std::string::npos || low0.find("name") != std::string::npos) {
            if (!haveHeader) {
                header = cols;
                for (size_t i = 0; i < header.size(); ++i) {
                    std::string h = lower_str(trim_str(header[i]));
                    if (h.find("comp") != std::string::npos || h.find("name") != std::string::npos) ciName = (int)i;
                    else if (h.find("trait") != std::string::npos) ciTraits = (int)i;
                    else if (h.find("unit") != std::string::npos || h.find("champ") != std::string::npos) ciUnits = (int)i;
                    else if (h.find("place") != std::string::npos || h.find("avg") != std::string::npos) ciAvg = (int)i;
                    else if (h.find("count") != std::string::npos || h.find("game") != std::string::npos) ciCount = (int)i;
                }
                haveHeader = true;
                continue;
            }
        }
        auto get = [&](int idx) -> std::string {
            return (idx >= 0 && (size_t)idx < cols.size()) ? trim_str(cols[idx]) : "";
        };
        CompEntry e;
        e.name = get(ciName);
        e.traits = get(ciTraits);
        e.units = get(ciUnits);
        e.avg_place = atof(get(ciAvg).c_str());
        e.count = atof(get(ciCount).c_str());
        if (e.name.empty() && e.units.empty()) {
            // Headerless 3-column fallback: name, traits, units
            e.name = get(0); e.traits = get(1); e.units = get(2);
        }
        if (!e.name.empty() || !e.units.empty()) add_comp(parsed, e);
    }
    if (parsed.empty()) return;
    comps_.swap(parsed);
    char buf[256];
    snprintf(buf, sizeof(buf), "%s: %zu comps", prefix.c_str(), comps_.size());
    meta_status_ = buf;
    std::string catalog;
    for (size_t i = 0; i < comps_.size(); ++i) {
        char line[512];
        snprintf(line, sizeof(line), "%zu. %s | %s | %s | avg %.2f | n=%.0f\n",
                 i + 1, comps_[i].name.c_str(), comps_[i].traits.c_str(),
                 comps_[i].units.c_str(), comps_[i].avg_place, comps_[i].count);
        catalog += line;
    }
    write_catalog(catalog);
}

bool ModFeatures::apply_cofi_package(const std::string& raw, const std::string& sha_expected,
                                     const std::string& tag) {
    std::string want = lower_str(trim_str(sha_expected));
    std::string got = sha256_detail::hex(raw);
    if (!want.empty() && want != got) {
        char buf[256];
        snprintf(buf, sizeof(buf), "Cofi: sha256 mismatch (got %s)", got.substr(0, 12).c_str());
        cofi_status_ = buf;
        append_log(buf);
        return false;
    }
    ensure_subdir(@"meta");
    NSData* data = [NSData dataWithBytes:raw.data() length:raw.size()];
    [data writeToFile:[tft_docs_dir() stringByAppendingPathComponent:@"meta/metatft.tsv"]
              options:NSDataWritingAtomic error:nil];
    [data writeToFile:[tft_docs_dir() stringByAppendingPathComponent:@"hybrid.tsv"]
              options:NSDataWritingAtomic error:nil];
    if (raw[0] == '{' || raw[0] == '[') {
        parse_comps(raw);
        cofi_status_ = "Cofi: " + meta_status_ + " (" + tag + ", sha OK)";
    } else {
        parse_tsv(raw, "Cofi meta");
        char buf[256];
        snprintf(buf, sizeof(buf), "Cofi: %zu comps (%s, sha OK)", comps_.size(), tag.c_str());
        cofi_status_ = buf;
    }
    append_log(cofi_status_);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModMetaUpdated" object:nil];
    return true;
}

void ModFeatures::load_cached_comps() {
    @autoreleasepool {
        NSString* p = [tft_docs_dir() stringByAppendingPathComponent:@"comps_data.json"];
        NSData* d = [NSData dataWithContentsOfFile:p];
        if (d.length) parse_comps(std::string((const char*)d.bytes, d.length));
        else meta_status_ = "Meta: no cache (press Reload Meta)";

        NSString* tsv = [tft_docs_dir() stringByAppendingPathComponent:@"meta/metatft.tsv"];
        NSData* td = [NSData dataWithContentsOfFile:tsv];
        if (td.length) {
            parse_tsv(std::string((const char*)td.bytes, td.length), "Cofi cached");
            cofi_status_ = "Cofi: cached " + meta_status_;
        }
        NSString* extra = [tft_docs_dir() stringByAppendingPathComponent:@"meta/patch.json"];
        if ([NSData dataWithContentsOfFile:extra].length) extra_status_ = "Meta extras: cached";

        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        NSString* ver = [ud stringForKey:@"tftmod.ddragon.version"];
        if (ver.length) {
            char buf[160];
            snprintf(buf, sizeof(buf), "DDragon: %s (cached)", ver.UTF8String);
            ddragon_status_ = buf;
        }
        NSNumber* nch = [ud objectForKey:@"tftmod.portraits.count"];
        NSNumber* nok = [ud objectForKey:@"tftmod.portraitsOK"];
        if (nch) {
            char buf[160];
            snprintf(buf, sizeof(buf), "Portraits: %d champs (%d PNG)", nch.intValue, nok ? nok.intValue : 0);
            portraits_status_ = buf;
        }
        keep_awake_ = [ud boolForKey:@"tftmod.v3.keepAwake"];
        if (keep_awake_) [UIApplication sharedApplication].idleTimerDisabled = YES;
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
                    return;
                }
                f.parse_comps(std::string((const char*)data.bytes, data.length));
                [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModMetaUpdated" object:nil];
            });
    }
}

// Port of TFTModMetaDownload latest.php?schema=2 -> package.php?id=...
void ModFeatures::reload_cofi_meta() {
    cofi_status_ = "Cofi: checking latest.php?schema=2...";
    NSDictionary* hdr = @{ @"User-Agent": @"CofiTFTMeta/17", @"Accept": @"application/json" };
    fetch_data("https://authcofi.io.vn/api/tft-meta/latest.php?schema=2", hdr,
        ^(NSData* data, NSError* err) {
            ModFeatures& f = ModFeatures::shared();
            if (err || !data.length) { f.cofi_status_ = "Cofi: latest.php failed"; return; }
            @autoreleasepool {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if (![obj isKindOfClass:[NSDictionary class]]) { f.cofi_status_ = "Cofi: bad latest.php JSON"; return; }
                NSMutableDictionary* meta = [obj mutableCopy];
                for (NSString* container in @[@"meta", @"package", @"file", @"latest", @"data"]) {
                    id sub = obj[container];
                    if ([sub isKindOfClass:[NSDictionary class]]) {
                        for (NSString* k in sub) if (!meta[k]) meta[k] = sub[k];
                    }
                }
                if (meta[@"schema"] && [meta[@"schema"] respondsToSelector:@selector(intValue)] &&
                    [meta[@"schema"] intValue] != 2) {
                    f.cofi_status_ = "Cofi: unsupported schema";
                    return;
                }
                NSString* minClient = [NSString stringWithUTF8String:str_val(meta[@"min_client"]).c_str()];
                if (minClient.length && [minClient intValue] > 17) {
                    f.cofi_status_ = "Cofi: client too old (min_client)";
                    return;
                }
                NSString* setTag = [NSString stringWithUTF8String:str_val(meta[@"set"]).c_str()];
                NSString* patchTag = [NSString stringWithUTF8String:str_val(meta[@"patch"]).c_str()];
                NSString* sha = [NSString stringWithUTF8String:str_val(meta[@"sha256"]).c_str()];
                NSString* pkgId = [NSString stringWithUTF8String:str_val(meta[@"id"] ?: meta[@"package_id"]).c_str()];
                NSString* url = [NSString stringWithUTF8String:str_val(meta[@"url"] ?: meta[@"package_url"]).c_str()];
                if (!url.length) {
                    if (!pkgId.length) { f.cofi_status_ = "Cofi: no package id in latest.php"; return; }
                    url = [@"https://authcofi.io.vn/api/tft-meta/package.php?id=" stringByAppendingString:pkgId];
                }
                NSString* tag = [NSString stringWithFormat:@"%@%@", setTag.length ? setTag : @"19",
                                 patchTag.length ? [@" " stringByAppendingString:patchTag] : @""];
                f.cofi_status_ = "Cofi: downloading package...";
                fetch_data(url.UTF8String, hdr, ^(NSData* pdata, NSError* perr) {
                    if (perr || !pdata.length) {
                        f.cofi_status_ = "Cofi: package.php failed";
                        return;
                    }
                    std::string raw((const char*)pdata.bytes, pdata.length);
                    if (meta[@"bytes"] && [meta[@"bytes"] respondsToSelector:@selector(doubleValue)] &&
                        [meta[@"bytes"] doubleValue] > 0 && (double)pdata.length != [meta[@"bytes"] doubleValue]) {
                        f.cofi_status_ = "Cofi: package byte size mismatch";
                        return;
                    }
                    ModFeatures::shared().apply_cofi_package(raw, sha.UTF8String ? sha.UTF8String : "",
                                                             tag.UTF8String ? tag.UTF8String : "");
                });
            }
        });
}

// Extra MetaTFT endpoints seen in tftmod.dylib
void ModFeatures::refresh_meta_extra() {
    extra_status_ = "Meta extras: fetching...";
    ensure_subdir(@"meta");
    struct Endpoint { const char* name; const char* url; };
    static const Endpoint eps[] = {
        { "unit_items_processed", "https://api-hc.metatft.com/tft-comps-api/unit_items_processed" },
        { "augments_tiers",       "https://api-hc.metatft.com/tft-stat-api/augments_tiers" },
        { "comp_augment_tiers",   "https://api-hc.metatft.com/tft-comps-api/comp_augment_tiers" },
        { "patch",                "https://api-hc.metatft.com/tft-stat-api/patch" },
        { "lookup",               "https://data.metatft.com/lookups/TFTSet19_latest_en_us.json" },
    };
    dispatch_group_t grp = dispatch_group_create();
    __block int ok = 0;
    __block std::string patch;
    for (size_t i = 0; i < sizeof(eps)/sizeof(eps[0]); ++i) {
        dispatch_group_enter(grp);
        NSString* path = [tft_docs_dir() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"meta/%s.json", eps[i].name]];
        fetch_json(eps[i].url, path, ^(NSData* data, NSError* err) {
            if (!err && data.length) {
                ++ok;
                if (!strcmp(eps[i].name, "patch")) {
                    id p = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                    patch = str_val([p isKindOfClass:[NSDictionary class]] ? (p[@"patch"] ?: p[@"version"] ?: p[@"data"]) : p);
                    if (patch.size() > 40) patch = patch.substr(0, 40);
                }
            }
            dispatch_group_leave(grp);
        });
    }
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        ModFeatures& f = ModFeatures::shared();
        char buf[180];
        snprintf(buf, sizeof(buf), "Meta extras: %d/5 cached%s%s", ok,
                 patch.empty() ? "" : " | patch ", patch.c_str());
        f.extra_status_ = buf;
    });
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
                if (!ver.length) { f.ddragon_status_ = "DDragon: empty versions"; return; }
                NSString* champUrl = [NSString stringWithFormat:
                    @"https://ddragon.leagueoflegends.com/cdn/%@/data/vi_VN/tft-champion.json", ver];
                NSString* champPath = [tft_docs_dir() stringByAppendingPathComponent:@"ddragon/champions.json"];
                fetch_json(champUrl.UTF8String, champPath, ^(NSData* cdata, NSError* cerr) {
                    NSString* locale = @"vi_VN";
                    if (cerr || !cdata.length) {
                        locale = @"en_US";
                        NSString* champUrl2 = [NSString stringWithFormat:
                            @"https://ddragon.leagueoflegends.com/cdn/%@/data/en_US/tft-champion.json", ver];
                        fetch_json(champUrl2.UTF8String, champPath, ^(NSData* fdata, NSError* ferr) {
                            if (ferr || !fdata.length) { f.ddragon_status_ = "DDragon: champion data failed"; return; }
                            f.finish_ddragon(ver, locale, fdata);
                        });
                        return;
                    }
                    f.finish_ddragon(ver, locale, cdata);
                });
            });
    }
}

void ModFeatures::finish_ddragon(NSString* ver, NSString* locale, NSData* cdata) {
    @autoreleasepool {
        id root = [NSJSONSerialization JSONObjectWithData:cdata options:0 error:nil];
        id champs = [root isKindOfClass:[NSDictionary class]] ? root[@"data"] : nil;
        int count = [champs isKindOfClass:[NSDictionary class]] ? (int)[champs count] : 0;
        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        [ud setObject:ver forKey:@"tftmod.ddragon.version"];
        [ud setObject:locale forKey:@"tftmod.ddragon.locale"];
        [ud synchronize];
        NSDictionary* index = @{
            @"version": ver,
            @"locale": locale,
            @"files": @{ @"champions_json": @"ddragon/champions.json",
                         @"versions_json": @"ddragon/versions.json" }
        };
        [index writeToFile:[tft_docs_dir() stringByAppendingPathComponent:@"ddragon/index.plist"]
                atomically:YES];
        char buf[180];
        snprintf(buf, sizeof(buf), "DDragon: %s (%s, %d champs)", ver.UTF8String, locale.UTF8String, count);
        ddragon_status_ = buf;
        append_log(buf);
        [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModDDragonReady" object:nil];
    }
}

void ModFeatures::finish_portraits(NSString* ver, NSString* locale, NSDictionary* champs, NSData* json) {
    @autoreleasepool {
        if (![champs isKindOfClass:[NSDictionary class]]) {
            portraits_status_ = "Portraits: no champion data";
            [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"tftmod.portraitsOK"];
            return;
        }
        [json writeToFile:[tft_docs_dir() stringByAppendingPathComponent:@"portraits/champions.json"]
                  options:NSDataWritingAtomic error:nil];
        NSString* base = [NSString stringWithFormat:@"https://ddragon.leagueoflegends.com/cdn/%@/img/tft-champion/", ver];
        dispatch_group_t grp = dispatch_group_create();
        __block int ok = 0;
        NSMutableDictionary* files = [NSMutableDictionary dictionary];
        for (NSString* key in champs) {
            NSDictionary* c = champs[key];
            NSString* full = c[@"image"][@"full"];
            if (!full.length) continue;
            files[key] = full;
            dispatch_group_enter(grp);
            NSString* url = [base stringByAppendingString:full];
            NSString* out = [tft_docs_dir() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"portraits/%@", full]];
            fetch_json(url.UTF8String, out, ^(NSData* pdata, NSError* perr) {
                if (!perr && pdata.length) {
                    @synchronized(files) { ++ok; }
                }
                dispatch_group_leave(grp);
            });
        }
        dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
            NSDictionary* index = @{ @"version": ver, @"locale": locale, @"files": files };
            [index writeToFile:[tft_docs_dir() stringByAppendingPathComponent:@"portraits/index.plist"]
                    atomically:YES];
            NSUserDefaults* u = [NSUserDefaults standardUserDefaults];
            [u setObject:@((int)champs.count) forKey:@"tftmod.portraits.count"];
            [u setBool:(ok == (int)files.count && ok > 0) forKey:@"tftmod.portraitsOK"];
            [u synchronize];
            char buf[180];
            snprintf(buf, sizeof(buf), "Portraits: %d/%lu PNG (%s)", ok,
                     (unsigned long)files.count, ver.UTF8String);
            portraits_status_ = buf;
            append_log(buf);
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TFTModPortraitsUpdated" object:nil];
        });
    }
}

void ModFeatures::refresh_portraits() {
    portraits_status_ = "Portraits: fetching...";
    ensure_subdir(@"portraits");
    @autoreleasepool {
        NSUserDefaults* ud = [NSUserDefaults standardUserDefaults];
        NSString* ver = [ud stringForKey:@"tftmod.ddragon.version"];
        if (!ver.length) {
            NSData* vd = [NSData dataWithContentsOfFile:[tft_docs_dir() stringByAppendingPathComponent:@"ddragon/versions.json"]];
            id v = vd.length ? [NSJSONSerialization JSONObjectWithData:vd options:0 error:nil] : nil;
            ver = ([v isKindOfClass:[NSArray class]] && [v count]) ? v[0] : @"15.22.1";
        }
        NSString* locale = [ud stringForKey:@"tftmod.ddragon.locale"] ?: @"vi_VN";
        NSString* dataPath = [tft_docs_dir() stringByAppendingPathComponent:@"ddragon/champions.json"];
        NSData* cdata = [NSData dataWithContentsOfFile:dataPath];
        if (cdata.length) {
            id root = [NSJSONSerialization JSONObjectWithData:cdata options:0 error:nil];
            NSDictionary* champs = [root isKindOfClass:[NSDictionary class]] ? root[@"data"] : nil;
            finish_portraits(ver, locale, champs, cdata);
        } else {
            NSString* url = [NSString stringWithFormat:
                @"https://ddragon.leagueoflegends.com/cdn/%@/data/%@/tft-champion.json", ver, locale];
            fetch_json(url.UTF8String, dataPath, ^(NSData* d, NSError* e) {
                if (e || !d.length) {
                    portraits_status_ = "Portraits: fetch failed";
                    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"tftmod.portraitsOK"];
                    return;
                }
                id root = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
                NSDictionary* champs = [root isKindOfClass:[NSDictionary class]] ? root[@"data"] : nil;
                finish_portraits(ver, locale, champs, d);
            });
        }
    }
}

// ---------------------------------------------------------------------------
// Command dispatcher (manualReq: / onFloat* / onManual* / quick toggles)
// ---------------------------------------------------------------------------
static void set_bool_key(NSString* key, bool v) {
    [NSUserDefaults.standardUserDefaults setBool:v forKey:key];
    [NSUserDefaults.standardUserDefaults synchronize];
}

// Tap fallbacks: centers of the 1280x720 button boxes (mirrors of
// alune_ios_backend.mm's center_of(), kept here because the engine-less
// dispatch path has no ButtonId). Returns false when the command has no UI
// button (pure-reflection commands like sell need an actor id).
static bool tap_fallback_for(const std::string& cmd, int& x, int& y) {
    if (cmd == "roll" || cmd == "reroll")      { x = 640; y = 617; return true; }
    if (cmd == "level" || cmd == "buy_xp" || cmd == "xp") { x = 70; y = 645; return true; }
    return false; // pick/sell need an actor/slot arg; keep them RPC-only
}

static bool tap_fallback_ui(const std::string& cmd, int& x, int& y) {
    if (cmd == "queue" || cmd == "hunt")      { x = 1027; y = 615; return true; } // Play
    if (cmd == "accept")                      { x = 640;  y = 556; return true; } // Accept
    if (cmd == "again")                       { x = 1027; y = 615; return true; } // Play again
    return false;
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
    } else if (cmd == "pause" || cmd == "quickPause") {
        cfg.paused = !cfg.paused; cfg_changed = true;
        result = cfg.paused ? "auto paused" : "auto resumed";
    } else if (cmd == "suggest" || cmd == "hint") {
        result = "hint refreshed (Meta: " + meta_status_ + ")";
    } else if (cmd == "cofiMeta" || cmd == "cofi") {
        reload_cofi_meta(); result = "Cofi meta package check started";
    } else if (cmd == "metaExtra") {
        refresh_meta_extra(); result = "MetaTFT extra endpoints started";
    } else if (cmd == "reloadMeta") {
        reload_meta(); result = "MetaTFT reload started";
    } else if (cmd == "ddragon") {
        refresh_ddragon(); result = "DDragon refresh started";
    } else if (cmd == "portraits") {
        refresh_portraits(); result = "Portraits refresh started";
    } else if (cmd == "shareLog") {
        share_log(); result = "share sheet opened";
    } else if (cmd == "copy" || cmd == "copyLog") {
        copy_log(); result = "log copied";
    } else if (cmd == "diag") {
        std::string d = read_diag();
        result = d.empty() ? "diag: no diagnostics yet" : ("diag: " + d.substr(0, 160));
    } else if (cmd == "resetDefaults") {
        reset_defaults(); result = "defaults reset";
    } else if (cmd == "resetLayout") {
        reset_layout(); result = "layout reset";
    } else if (cmd == "enableAll") {
        enable_all_actions(); result = "all assist actions enabled";
    } else if (cmd == "keepAwake") {
        set_keep_awake(!keep_awake_); result = keep_awake_ ? "keep awake ON" : "keep awake OFF";
    } else if (cmd == "hideCapture") {
        set_hide_capture(!hide_capture()); result = hide_capture() ? "hide on capture ON" : "hide on capture OFF";
    } else if (cmd == "floatBtn" || cmd == "floatHint") {
        bool cur = [[NSUserDefaults standardUserDefaults] boolForKey:@"tftmod.v3.floatCompact"];
        set_bool_key(@"tftmod.v3.floatCompact", !cur);
        result = !cur ? "float bar compact" : "float bar expanded";
    } else if (cmd == "pureFlexV4") {
        bool cur = [[NSUserDefaults standardUserDefaults] boolForKey:@"tftmod.autoFlexEnabled"];
        set_bool_key(@"tftmod.autoFlexEnabled", !cur);
        result = !cur ? "Pure Flex P4 ON" : "Pure Flex P4 OFF";
    } else if (cmd == "unlockPlan") {
        bool cur = [[NSUserDefaults standardUserDefaults] boolForKey:@"tftmod.unlockPlanEnabled"];
        set_bool_key(@"tftmod.unlockPlanEnabled", !cur);
        result = !cur ? "Unlock plan ON" : "Unlock plan OFF";
    } else if (cmd == "assistItems" || cmd == "assistSell" || cmd == "assistBoard" || cmd == "assistLoot") {
        NSString* key = [@"tftmod." stringByAppendingString:[NSString stringWithUTF8String:cmd.c_str()]];
        bool cur = [[NSUserDefaults standardUserDefaults] boolForKey:key];
        set_bool_key(key, !cur);
        result = std::string(cmd.c_str()) + (!cur ? " ON" : " OFF");
    } else {
        RpcId rpc_id;
        bool has_rpc = true;
        if (cmd == "roll" || cmd == "reroll") rpc_id = RpcId::ShopRoll;
        else if (cmd == "level" || cmd == "buy_xp" || cmd == "xp") rpc_id = RpcId::ShopExp;
        else if (cmd == "pick" || cmd == "buy") rpc_id = RpcId::ShopPurchase;
        else if (cmd == "sell_junk" || cmd == "sell" || cmd == "sell2") rpc_id = RpcId::ShopSell;
        else if (cmd == "lock") rpc_id = RpcId::ShopLock;
        else if (cmd == "augment1") rpc_id = RpcId::AugmentChoiceSelect;
        else if (cmd == "surrender") rpc_id = RpcId::MoveActor;
        else has_rpc = false;

        if (has_rpc) {
            IOSBackend backend;
            if (UE5Bridge::shared().ready() && backend.rpc(rpc_id, 0)) {
                result = "UE5 RPC sent: " + cmd;
            } else {
                int tx = 0, ty = 0;
                if (tap_fallback_for(cmd, tx, ty) && backend.tap_point(tx, ty)) {
                    result = "tap sent (UE5 bridge not ready): " + cmd;
                } else {
                    result = "UE5 bridge not ready; " + cmd + " not sent";
                }
            }
        } else if (cmd == "hunt" || cmd == "queue" || cmd == "ranked" || cmd == "accept" ||
                   cmd == "starUp" || cmd == "board" || cmd == "consumables" || cmd == "tactical" ||
                   cmd == "armory" || cmd == "loot" || cmd == "carousel" || cmd == "again" || cmd == "popups") {
            // UI-flow commands have no RPC; they run as button taps only.
            IOSBackend backend;
            int tx = 0, ty = 0;
            if (tap_fallback_ui(cmd, tx, ty) && backend.tap_point(tx, ty)) {
                result = "tap sent: " + cmd;
            } else {
                result = "no tap target for " + cmd;
            }
        }
    }
    if (cfg_changed) save_config(cfg);
    append_log(result);
    ManualBridge::last_result() = result;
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
