// Feature services ported from D:\IPA\extracted\tftmod.dylib and
// D:\IPA\extracted\ResourceManager.dylib into the weave ImGui menu.
// Self-contained Foundation/UIKit services; no external dylib required.
#pragma once
#include <string>
#include <vector>

namespace alune {

struct CompEntry {
    std::string name;
    std::string traits;
    std::string units;
    double avg_place = 0.0;
    double count = 0.0;
};

class ModFeatures {
public:
    static ModFeatures& shared();

    // MetaTFT / Data Dragon / portraits (from TFTModMetaFetch, TFTModDDragon,
    // TFTModPortraits in tftmod.dylib)
    void reload_meta();
    void refresh_ddragon();
    void refresh_portraits();
    const std::string& meta_status() const { return meta_status_; }
    const std::string& ddragon_status() const { return ddragon_status_; }
    const std::string& portraits_status() const { return portraits_status_; }
    const std::vector<CompEntry>& comps() const { return comps_; }
    std::string meta_path() const;
    std::string ddragon_path() const;
    std::string portraits_path() const;

    // Command dispatcher (from manualReq: / onFloat* / onManual* in tftmod.dylib)
    std::string dispatch(const std::string& cmd);
    const std::string& last_command() const { return last_command_; }
    const std::string& command_log() const { return command_log_; }
    void append_log(const std::string& line);

    // ResourceManager.dylib's only feature (_OgiosTelegramInit -> t.me/TiOSVN#ogio)
    void open_telegram();
    void open_url(const std::string& url);

private:
    ModFeatures() {}
    void load_cached_comps();
    void parse_comps(const std::string& json);

    std::string meta_status_ = "Meta: not loaded";
    std::string ddragon_status_ = "DDragon: not loaded";
    std::string portraits_status_ = "Portraits: not loaded";
    std::vector<CompEntry> comps_;
    std::string last_command_ = "(none)";
    std::string command_log_;
};

} // namespace alune
