// Brain engine — ported from the updated tftmod.dylib (Set19 build) rulebook.
// Every rule below is extracted verbatim from that build's string table; the
// decision tree mirrors its P1/P2/P3/P4 macro stages and Dynamic Roll-Stop.
#include "brain.hpp"
#include "mod_features.hpp"
#include <algorithm>
#include <cstring>
#include <cstdio>
#include <cstdlib>

namespace alune {

Brain& Brain::shared() { static Brain b; return b; }

static std::vector<std::string> split_csv(const std::string& s) {
    std::vector<std::string> out;
    size_t p = 0;
    while (p < s.size()) {
        size_t e = s.find(',', p);
        std::string one = s.substr(p, e == std::string::npos ? e : e - p);
        size_t a = one.find_first_not_of(" \t"), b = one.find_last_not_of(" \t");
        if (a != std::string::npos && b != std::string::npos && b >= a)
            out.push_back(one.substr(a, b - a + 1));
        if (e == std::string::npos) break;
        p = e + 1;
    }
    return out;
}

std::vector<int> Brain::top_comps(const std::string& units_csv, int n) const {
    std::vector<std::string> owned = split_csv(units_csv);
    if (owned.empty()) {
        // no units yet: rank by games played
        std::vector<int> idx;
        for (int i = 0; i < 375 && (int)idx.size() < n; ++i) idx.push_back(i);
        return idx;
    }
    // score each group: how many owned units it contains
    std::vector<std::pair<int,int>> scores; // (score, group)
    for (size_t g = 0; g < 127 && g < sizeof(BRAIN_COMP_GROUPS)/sizeof(BRAIN_COMP_GROUPS[0]); ++g) {
        const char* blob = BRAIN_COMP_GROUPS[g].units;
        int score = 0;
        for (const auto& u : owned) if (strstr(blob, u.c_str())) ++score;
        if (score > 0) scores.push_back({score, (int)g});
    }
    std::sort(scores.begin(), scores.end(), [](const auto& a, const auto& b){ return a.first > b.first; });
    std::vector<int> out;
    for (size_t i = 0; i < scores.size() && (int)out.size() < n; ++i) out.push_back(scores[i].second);
    // fill from global ranking when no match
    if (out.empty()) {
        for (int i = 0; i < (int)(sizeof(BRAIN_COMPS)/sizeof(BRAIN_COMPS[0])) && (int)out.size() < n; ++i)
            if (BRAIN_COMPS[i].games > 500) out.push_back(i);
    }
    return out;
}

std::string Brain::comp_line(int idx) const {
    if (idx < 0 || idx >= (int)(sizeof(BRAIN_COMPS)/sizeof(BRAIN_COMPS[0]))) return "";
    const auto& e = BRAIN_COMPS[idx];
    char buf[192];
    snprintf(buf, sizeof(buf), "%s | %s | %d ván | TB %.2f | %.0f%% top4",
             e.carry, e.items, e.games, e.avg_place, e.top4_rate * 100.f);
    return buf;
}

BrainSuggestion Brain::suggest(int gold, int stage, int round, int hp, int level,
                               bool planning, bool pvp, const std::string& units_csv) {
    BrainSuggestion s;
    if (!cfg_.suggest_on) { s.text = "Gợi ý tắt"; return s; }
    auto& mf = ModFeatures::shared();
    (void)mf;

    // --- P1 (GĐ1-2): economy baseline ---
    if (stage <= 2) {
        if (round >= 5 && level <= 4)
            s.text = "GĐ2: tích lãi, giữ mốc lãi — chưa có chuỗi thắng >= 2";
        else
            s.text = "GĐ1-2: cấp tự lên, không mua XP — gom mảnh chờ Lõi 2-1";
    }
    // --- P2 (GĐ3): level timing ---
    else if (stage == 3) {
        if (round >= 2 && gold >= 30 && level <= 5)
            s.text = "3-2..3-3 dư vốn lớn: đẩy cấp 7 thêm quân giữ máu thay vì đốt tiền roll cấp 6";
        else if (round >= 5 && gold >= 20)
            s.text = (hp < 50) ? "3-5 đang thua: cấp 7 nếu còn ≥ 20 vàng" : "3-5: cấp 7 nếu còn ≥ 30 vàng";
        else
            s.text = "GĐ3: tích lãi";
    }
    // --- P3 (GĐ4): Dynamic Roll-Stop + level 8 ---
    else if (stage == 4) {
        if (round == 1 && gold > 50) {
            s.text = "4-1: đã cấp 7 dư > 50 vàng -> bơm trước XP giữ 50 chuẩn bị 4-2 lên 8";
            s.action = "buy_xp";
        } else if (round == 2) {
            if (gold >= 40 && hp > 80) {
                char buf[128];
                snprintf(buf, sizeof(buf), "4-2: chủ lực 4 vàng chưa 2★, máu > 80: cấp 8 roll xuống %d [MGO]", cfg_.roll_stop_gold);
                s.text = buf; s.priority = 2; s.action = "buy_xp";
            } else if (gold >= cfg_.roll_stop_gold) {
                s.text = "4-2 Dynamic Roll-Stop: bàn đã áp đảo (pWin >= 68%, σ thấp) -> phanh ở 30g giữ lãi lên 9";
                s.priority = 1;
            } else {
                s.text = "4-2: cấp 8 xả tiền xuống";
                s.priority = 1;
            }
        } else if (round == 3) {
            s.text = "4-3: roll giữ sàn 20g tìm nốt trụ cột";
        } else {
            s.text = "GĐ4: ghép dồn đồ hoàn chỉnh lên chủ lực & tank chính";
        }
    }
    // --- P4 (GĐ5+): convert econ to board ---
    else {
        if (gold >= 30 && level <= 9)
            s.text = "GĐ4+: ghép dồn đồ hoàn chỉnh lên chủ lực & tank chính — giữ tiền nâng sao";
        else if (hp < 30)
            s.text = "khẩn cấp: máu < 30 — xả hết vàng chốt 2★ chủ lực / tank", s.priority = 2, s.action = "roll";
        else
            s.text = "GĐ4+: ổn định ở cấp hiện tại";
    }
    if (hp < 20) s.priority = 2;
    if (!planning) s.reasons.push_back("chỉ xếp trong giai đoạn chuẩn bị");
    if (gold >= cfg_.roll_stop_gold) s.reasons.push_back("đã chạm mốc phanh roll");
    return s;
}

} // namespace alune
