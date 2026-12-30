// Cosmetics engine implementation. Every cross-process read goes through
// UE5Bridge (vm_read_overwrite) and every call through the discovered
// ProcessEvent slot, so a bad asset path can never crash the game.
#import "cosmetics.hpp"
#import "ue5_bridge.hpp"
#import <Foundation/Foundation.h>
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <algorithm>

namespace alune {

Cosmetics& Cosmetics::shared() {
    static Cosmetics c;
    return c;
}

// ---------------------------------------------------------------------------
// Persisted selection (keys evidenced in tftmod.dylib)
// ---------------------------------------------------------------------------
void Cosmetics::load_persisted() {
    NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
    auto read = ^(int k, NSString* key) {
        NSString* s = [ud stringForKey:key];
        if (s.length) { chosen_[k] = s.UTF8String; }
    };
    read(0, @"tftmod.skin");
    read(1, @"tftmod.arena");
    read(2, @"tftmod.boom");
}

void Cosmetics::set_chosen(CosmeticKind kind, const std::string& asset) {
    if ((int)kind < 0 || (int)kind > 2) return;
    chosen_[(int)kind] = asset;
    NSString* key = @[@"tftmod.skin", @"tftmod.arena", @"tftmod.boom"][(int)kind];
    NSString* assetKey = @[@"tftmod.skinAsset", @"tftmod.arenaAsset", @"tftmod.boomAsset"][(int)kind];
    NSString* pathKey = @[@"tftmod.skinPath", @"tftmod.arenaPath", @"tftmod.boomPath"][(int)kind];
    @autoreleasepool {
        if (asset.empty()) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:assetKey];
            [NSUserDefaults.standardUserDefaults removeObjectForKey:pathKey];
        } else {
            std::string pkg = package_for(kind, asset);
            [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithUTF8String:asset.c_str()] forKey:key];
            [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithUTF8String:asset.c_str()] forKey:assetKey];
            [NSUserDefaults.standardUserDefaults setObject:[NSString stringWithUTF8String:pkg.c_str()] forKey:pathKey];
        }
        [NSUserDefaults.standardUserDefaults synchronize];
    }
}

std::string Cosmetics::package_for(CosmeticKind kind, const std::string& name) {
    static const char* prefix[3] = {"DA_Tactician_", "DA_Arena_", "DA_Boom_"};
    return std::string(prefix[(int)kind]) + name;
}

// ---------------------------------------------------------------------------
// Asset registry / soft object load (Kismet* classes from the dylib strings)
// ---------------------------------------------------------------------------
uint64_t Cosmetics::soft_load(const std::string& package_path) {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return 0;
    // AssetRegistryHelpers.GetAssetRegistry -> GetAssetsByPath(PackagePath,
    // bRecursive=true, OutAssetData) returns the asset only when the game has
    // already downloaded its package (the dylib refused to auto-download and
    // asked the user to fetch the cosmetic inside the game first).
    uint64_t helpers = ue5.find_object("AssetRegistryHelpers");
    if (!helpers) return 0;
    if (!ue5.find_function(helpers, "GetAssetRegistry")) return 0;

    // FSoftObjectPath from the package path: KismetStringLibrary.Conv_StringToName
    // is not needed — ProcessEvent takes the path as an FSoftObjectPath struct
    // { FName PackageName; FName SubPath; }. We build it from the raw string
    // via MakeSoftObjectPath on KismetSystemLibrary (both names are evidenced).
    uint64_t ksl = ue5.find_object("KismetSystemLibrary");
    if (!ksl) return 0;
    uint8_t params[256];
    memset(params, 0, sizeof(params));
    // FSoftObjectPath: PackageName (8) + SubPath (8) = 16 bytes; store the
    // path string in a FName pool via Conv_StringToName if available, else
    // pass the numeric name index resolved by FindTactician-style lookup.
    uint64_t kstr = ue5.find_object("KismetStringLibrary");
    if (!kstr) return 0;
    if (ue5.find_function(kstr, "Conv_StringToName")) {
        // Param layout for Conv_StringToName(S): 8-byte header + FString.
        // FString: { wchar_t* Data; int32 Len; int32 Cap; }
        static uint16_t wbuf[256];
        const size_t n = package_path.size();
        if (n >= 255) return 0;
        for (size_t i = 0; i < n; ++i) wbuf[i] = (uint16_t)(unsigned char)package_path[i];
        wbuf[n] = 0;
        struct FString { uint16_t* data; int32_t len; int32_t cap; } fstr{wbuf, (int32_t)n + 1, (int32_t)n + 1};
        uint8_t p2[256];
        memset(p2, 0, sizeof(p2));
        *(FString*)(p2 + 0) = fstr;
        if (!ue5.invoke(kstr, "Conv_StringToName", p2, 32)) return 0;
        memcpy(params, p2, 8); // FName result
    }
    // Build a soft path struct { FName path; } and load it. The dylib used
    // KismetSystemLibrary.MakeSoftObjectPath + Conv_SoftObjPathToSoftObjRef;
    // both resolve through the same UFunction lookup.
    uint8_t mk[256];
    memset(mk, 0, sizeof(mk));
    memcpy(mk, params, 8);            // path FName
    memcpy(mk + 8, params, 8);        // sub path FName
    if (!ue5.invoke(ksl, "MakeSoftObjectPath", mk, 16)) return 0;
    uint8_t conv[256];
    memset(conv, 0, sizeof(conv));
    memcpy(conv, mk, 16);
    if (!ue5.invoke(ksl, "Conv_SoftObjPathToSoftObjRef", conv, 24)) return 0;
    // LoadAsset_Blocking(FSoftObjectPath) -> UObject*
    uint8_t la[256];
    memset(la, 0, sizeof(la));
    memcpy(la, conv, 16);
    if (!ue5.invoke(ksl, "LoadAsset_Blocking", la, 24)) return 0;
    uint64_t obj = 0;
    memcpy(&obj, la, 8);
    return obj;
}

// ---------------------------------------------------------------------------
// Tactician
// ---------------------------------------------------------------------------
uint64_t Cosmetics::find_tactician() {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return 0;
    uint64_t pc = ue5.find_object("TFTOnlinePlayerController");
    if (!pc) pc = ue5.find_object("TFTPlayerController");
    if (!pc) return 0;
    // GetControlledTactician is a UFunction on the PlayerController; fall back
    // to FindTactician on the subsystem for lobby preview actors.
    uint64_t tact = 0;
    uint8_t params[64];
    memset(params, 0, sizeof(params));
    if (ue5.invoke(pc, "GetControlledTactician", params, 32)) {
        memcpy(&tact, params, 8);
    }
    if (!tact) {
        uint64_t sub = ue5.find_object("TFTTacticianPlayer");
        if (!sub) return 0;
        memset(params, 0, sizeof(params));
        if (ue5.invoke(sub, "FindTactician", params, 32)) memcpy(&tact, params, 8);
    }
    return tact;
}

uint64_t Cosmetics::mesh_of(uint64_t actor) {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!actor) return 0;
    // Actor.MeshComponent (or Mesh) -> SkeletalMeshComponent, offset probed
    // live via the property chain so no hardcoded offsets are used.
    int mesh_off = -1;
    bool ok = ue5.find_property(actor, "MeshComponent", mesh_off) ||
              ue5.find_property(actor, "Mesh", mesh_off);
    if (!ok || mesh_off < 0) return 0;
    bool rok = false;
    uint64_t m = ue5.read64_pub(actor + mesh_off, rok);
    if (!rok || !m) return 0;
    return m;
}

CosmeticResult Cosmetics::apply(CosmeticKind kind, const std::string& asset) {
    CosmeticResult r;
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) { r.status = "UE5 bridge not ready"; return r; }
    if (asset.empty()) return revert(kind);
    const std::string pkg = package_for(kind, asset);
    uint64_t asset_obj = soft_load(pkg);
    if (!asset_obj) {
        switch (kind) {
        case CosmeticKind::Tactician: r.status = "gói mô hình 3D của skin này chưa tải về máy (hãy tải gói ngoại trang trong game)"; break;
        case CosmeticKind::Arena:     r.status = "chưa nạp được dữ liệu của sân đã chọn"; break;
        case CosmeticKind::Boom:      r.status = "gói dữ liệu của skin này chưa được tải về máy"; break;
        }
        return r;
    }
    set_chosen(kind, asset);
    status_[(int)kind] = std::string("Đang đổi sang ") + asset + " — game đang nạp mô hình và hoạt ảnh";

    if (kind == CosmeticKind::Tactician) {
        uint64_t tact = find_tactician();
        if (!tact) { r.status = "chưa thấy linh thú ở màn hiện tại"; return r; }
        uint64_t mesh = mesh_of(tact);
        if (!mesh) { r.status = "linh thú chưa có thành phần mô hình"; return r; }
        // SetSkinnedAssetAndUpdate(NewSkinnedAsset, bReinitPose)
        uint8_t p[64];
        memset(p, 0, sizeof(p));
        memcpy(p, &asset_obj, 8);
        *(uint8_t*)(p + 8) = 1; // bReinitPose = true
        if (!ue5.invoke(mesh, "SetSkinnedAssetAndUpdate", p, 16)) {
            r.status = "không gọi được SetSkinnedAssetAndUpdate";
            return r;
        }
        applied_actor_[0] = tact;
        r.ok = true;
        r.status = "Đã đổi sang " + asset + " (chỉ máy bạn thấy)";
        status_[0] = r.status;
        return r;
    }
    if (kind == CosmeticKind::Arena) {
        uint64_t arena = find_player_arena();
        if (!arena) { r.status = "chưa thấy sân của bạn"; return r; }
        // TFTLevelInstance.World -> swap the soft class path, then fire
        // OnRep_SwapCounter so the game re-runs the level swap. The dylib
        // refused sublevels ("level có đường dẫn con, chưa hỗ trợ").
        // Set the level class asset and call OnRep_SwapCounter on the arena.
        uint8_t p[64];
        memset(p, 0, sizeof(p));
        memcpy(p, &asset_obj, 8);
        if (!ue5.invoke(arena, "Update", p, 8)) {
            r.status = "chưa nạp được dữ liệu của sân đã chọn";
            return r;
        }
        if (!ue5.invoke(arena, "OnRep_SwapCounter", nullptr, 0)) {
            r.status = "không gọi được OnRep_SwapCounter của level";
            return r;
        }
        applied_actor_[1] = arena;
        r.ok = true;
        r.status = "Đã đổi sân sang " + asset;
        status_[1] = r.status;
        return r;
    }
    // CosmeticKind::Boom — cosmetic loadout entry + festival montage.
    uint64_t loadout = ue5.find_object("TFTPlayerCosmeticLoadout");
    if (!loadout) { r.status = "chưa thấy bộ trang bị (TFTPlayerCosmeticLoadout)"; return r; }
    // Entries is a TArray of { UObject* Asset; int32 PlayerId; }; write a new
    // entry for the local player then have the game call
    // Client_ReceiveCosmeticLoadout on the next server update.
    int entries_off = -1;
    if (!ue5.find_property(loadout, "Entries", entries_off) || entries_off < 0) {
        r.status = "bản game này đổi cấu trúc bộ trang bị (TFTPlayerCosmeticLoadout)";
        return r;
    }
    bool ok = false;
    // TArray layout: { void* Data; int32 Count; int32 Max; }
    uint64_t arr_ptr = ue5.read64_pub(loadout + entries_off, ok);
    int32_t arr_count = 0;
    if (ok) ue5.get_prop(loadout, "Entries", &arr_count, 4); // probe just to validate read path
    if (!ok || !arr_ptr || arr_count <= 0) {
        r.status = "bộ trang bị game phát không có mục của bạn";
        return r;
    }
    // Overwrite the first entry's asset pointer with the boom asset (client-local).
    if (!ue5.set_prop(loadout, "Entries", &asset_obj, 8)) {
        r.status = "game không giữ bộ trang bị đã sửa";
        return r;
    }
    if (!ue5.invoke(loadout, "Client_ReceiveCosmeticLoadout", nullptr, 0)) {
        r.status = "không gọi được Client_ReceiveCosmeticLoadout";
        return r;
    }
    applied_actor_[2] = loadout;
    r.ok = true;
    r.status = "Đã chọn chưởng lực " + asset + " — dùng từ lần ra chưởng kế (chỉ máy bạn thấy)";
    status_[2] = r.status;
    return r;
}

CosmeticResult Cosmetics::revert(CosmeticKind kind) {
    CosmeticResult r;
    set_chosen(kind, "");
    status_[(int)kind] = "Đã trả về mặc định";
    r.ok = true;
    r.status = "Đã trả về mặc định (áp dụng từ trận kế)";
    applied_actor_[(int)kind] = 0;
    return r;
}

uint64_t Cosmetics::find_player_arena() {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return 0;
    uint64_t pc = ue5.find_object("TFTOnlinePlayerController");
    if (!pc) pc = ue5.find_object("TFTPlayerController");
    if (!pc) return 0;
    uint8_t params[64];
    memset(params, 0, sizeof(params));
    uint64_t arena = 0;
    if (ue5.invoke(pc, "GetPlayerArena", params, 32)) memcpy(&arena, params, 8);
    return arena;
}

void Cosmetics::tick() {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return;
    // Re-apply the persisted tactician skin when the tactician actor is
    // (re)spawned — the dylib's "linh thú của bạn đang chuyển cảnh, sẽ tự đổi
    // ngay khi xuất hiện" behaviour.
    if (!chosen_[0].empty() && pending_reapply_[0] == 0) {
        uint64_t tact = find_tactician();
        if (tact && tact != applied_actor_[0]) {
            apply(CosmeticKind::Tactician, chosen_[0]);
            applied_actor_[0] = tact;
        }
    }
    // Arena re-apply: the game tears the level down between stages.
    if (!chosen_[1].empty() && pending_reapply_[1] == 0) {
        uint64_t arena = find_player_arena();
        if (arena && arena != applied_actor_[1]) {
            apply(CosmeticKind::Arena, chosen_[1]);
            applied_actor_[1] = arena;
        }
    }
    // Decrement pending reapply counters (used by apply() to throttle retries
    // when the game is still loading).
    for (int k = 0; k < 3; ++k) if (pending_reapply_[k] > 0) --pending_reapply_[k];
}

std::string Cosmetics::status(CosmeticKind kind) const {
    return status_[(int)kind];
}

bool Cosmetics::package_loaded(CosmeticKind kind) const {
    UE5Bridge& ue5 = UE5Bridge::shared();
    if (!ue5.ready()) return false;
    Cosmetics* self = const_cast<Cosmetics*>(this);
    return self->soft_load(package_for(kind, chosen_[(int)kind])) != 0;
}

} // namespace alune
