// Feature services ported from D:\IPA\extracted\tftmod.dylib and
// D:\IPA\extracted\ResourceManager.dylib into the weave ImGui menu.
// Self-contained Foundation/UIKit services; no external dylib required.
#pragma once
#include <string>
#include <vector>

@class NSString;
@class NSData;
@class NSDictionary;

namespace alune {

struct CompEntry {
    std::string name;
    std::string traits;
    std::string units;
    std::string items;     // unit_items_processed / unit item string
    std::string augments;  // comp_augment_tiers / augment tiers
    double avg_place = 0.0;
    double count = 0.0;
};

class ModFeatures {
public:
    static ModFeatures& shared();

    // MetaTFT / Cofi meta package / Data Dragon / portraits
    // (TFTModMetaFetch, TFTMetaDownload, TFTModDDragon, TFTModPortraits)
    void reload_meta();       // api-hc.metatft.com comps_data
    void reload_cofi_meta();  // authcofi.io.vn latest.php?schema=2 + package.php?id=
    void refresh_meta_extra();// unit_items_processed, augments_tiers, comp_augment_tiers, patch, lookup
    void refresh_ddragon();   // vi_VN/tft-champion.json + index.plist
    void refresh_portraits(); // img/tft-champion/*.png + index.plist + portraitsOK
    const std::string& meta_status() const { return meta_status_; }
    const std::string& cofi_status() const { return cofi_status_; }
    const std::string& extra_status() const { return extra_status_; }
    const std::string& ddragon_status() const { return ddragon_status_; }
    const std::string& portraits_status() const { return portraits_status_; }
    const std::vector<CompEntry>& comps() const { return comps_; }
    const CompEntry* find_comp(const std::string& name) const;
    std::string meta_path() const;
    std::string cofi_meta_path() const;
    std::string ddragon_path() const;
    std::string portraits_path() const;
    std::string docs_dir() const;

    // Command dispatcher (from manualReq: / onFloat* / onManual* in tftmod.dylib)
    std::string dispatch(const std::string& cmd);
    const std::string& last_command() const { return last_command_; }
    const std::string& command_log() const { return command_log_; }
    void append_log(const std::string& line);

    // Diagnostic files: Documents/tft-mod/{state,diag,catalog,stats,log}.txt
    // with log.prev{2,3}.txt rotation (seen in tftmod.dylib).
    void write_state(const std::string& text);
    void write_diag(const std::string& text);
    void write_catalog(const std::string& text);
    void write_stats(const std::string& text);
    std::string read_log() const;
    std::string read_diag() const;
    void share_log();
    void copy_log();
    std::string last_diag() const { return last_diag_; }
    bool has_diag() const { return has_diag_; }
    void clear_diag() { has_diag_ = false; last_diag_.clear(); }

    // UI / lifecycle helpers seen in TFTModOverlayController:
    // keepAwake, thermalState, applyHideCapture, onResetDefaults,
    // onResetLayout, onEnableAllActions, onQuickPause, showTickStall
    void set_keep_awake(bool on);
    bool keep_awake() const { return keep_awake_; }
    int thermal_state() const;
    void set_hide_capture(bool on);
    bool hide_capture() const;
    void reset_defaults();
    void reset_layout();
    void enable_all_actions();
    void report_tick_stall(double seconds);
    double last_tick_stall() const { return last_stall_; }

    // ResourceManager.dylib's only feature (_OgiosTelegramInit -> t.me/TiOSVN#ogio)
    void open_telegram();
    void open_url(const std::string& url);

private:
    ModFeatures() {}
    void load_cached_comps();
    void finish_ddragon(NSString* ver, NSString* locale, NSData* data);
    void finish_portraits(NSString* ver, NSString* locale, NSDictionary* champs, NSData* json);
    void parse_comps(const std::string& json);
    void parse_tsv(const std::string& tsv, const std::string& prefix);
    bool apply_cofi_package(const std::string& raw, const std::string& sha_expected,
                            const std::string& tag);
    void write_file(const char* name, const std::string& text) const;
    void rotate_logs() const;

    std::string meta_status_ = "Meta: not loaded";
    std::string cofi_status_ = "Cofi: not loaded";
    std::string extra_status_ = "Meta extras: not loaded";
    std::string ddragon_status_ = "DDragon: not loaded";
    std::string portraits_status_ = "Portraits: not loaded";
    std::vector<CompEntry> comps_;
    std::string last_command_ = "(none)";
    std::string command_log_;
    std::string last_diag_;
    bool has_diag_ = false;
    bool keep_awake_ = false;
    double last_stall_ = 0.0;
};

} // namespace alune
