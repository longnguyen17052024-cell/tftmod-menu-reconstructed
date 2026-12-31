// Brain — suggestion engine ported from the updated tftmod.dylib build.
// Rounds rules, macro policies (P1-P4), positioning + gear + unlock suggestions
// driven from the alune Snapshot + the embedded comp DB (brain_data.hpp).
#pragma once
#include <string>
#include <vector>
#include "brain_data.hpp"

namespace alune {

struct BrainConfig {
    bool suggest_on = true;        // Gợi ý nổi cạnh nút Menu
    bool auto_flex = false;        // Best Board (Flex) auto
    bool unlock_plan = false;      // Nuôi mở khoá PvE
    bool chain_shop = false;       // chain-shop mode
    bool combat_sim = false;       // combatSim stats in log
    int  roll_stop_gold = 30;      // phanh roll at this gold (Dynamic Roll-Stop)
    int  min_roll_gold = 20;       // roll keep-floor
    static BrainConfig defaults() { return BrainConfig{}; }
};

struct BrainSuggestion {
    std::string text;      // main suggestion line
    std::vector<std::string> reasons; // bullet reasons
    int  priority = 0;     // 0 info, 1 advice, 2 urgent
    std::string action;    // dispatch command when tapped ("" = none)
};

class Brain {
public:
    static Brain& shared();
    void set_config(const BrainConfig& c) { cfg_ = c; }
    const BrainConfig& config() const { return cfg_; }

    // suggestion from a snapshot snapshot (gold, stage, round, hp, level, comps)
    // fields: gold, stage, round, hp, level, is_planning, is_pvp, comps_units (comma DA names)
    BrainSuggestion suggest(int gold, int stage, int round, int hp, int level,
                            bool planning, bool pvp, const std::string& units_csv);
    // top N comps matching owned units
    std::vector<int> top_comps(const std::string& units_csv, int n) const;
    // best comp line for display
    std::string comp_line(int idx) const;
    size_t comp_count() const { return 375; }

private:
    BrainConfig cfg_;
};

} // namespace alune
