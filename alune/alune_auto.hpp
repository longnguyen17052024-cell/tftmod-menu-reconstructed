// Native iOS port of muitenphale/Alune's decision state machine.
// Alune (Windows/LDPlayer) = ADB screenshot + OpenCV template matching + input tap.
// Here the screenshot/ADB layer is replaced by an in-process game backend:
//   * UE5 reflection / Server_Shop* UFunction RPCs for in-game decisions
//   * in-app synthesized touches for menu/lobby/queue UI flow (no ADB, no emulator)
// This file is pure C++11 so it stays independent of UIKit / ImGui.

#pragma once
#include <string>
#include <vector>
#include <cstdint>

namespace alune {

enum class GameState {
    Unknown,
    Loading,
    MainMenu,
    ChooseMode,
    Lobby,
    InQueue,
    QueueMissed,
    InGame,
    PostGame,
    ChoiceConfirm,
};

enum class ButtonId {
    Play,
    Accept,
    Check,
    CheckChoice,
    ExitQueue,
    ExitNow,
    BuyXP,
    ChooseOne,
    ChooseOneHidden,
    ReturnToBoard,
    Surrender,
    CheckSurrender,
    AugmentRoll1,
    AugmentRoll2,
    AugmentRoll3,
    Augment1,
    Augment2,
    Augment3,
    StoreCard1,
    StoreCard2,
    StoreCard3,
    StoreCard4,
    StoreCard5,
};

enum class RpcId {
    ShopRoll,
    ShopExp,
    ShopPurchase,   // arg = shop slot index 0..4
    ShopSell,       // arg = actor id
    ShopLock,
    AugmentChoiceSelect,  // arg = choice index 0..2
    AugmentChoiceReroll,  // arg = choice index 0..2
    ArmoryChoiceSelect,   // arg = choice index
    MoveActor,
    MoveTactician,        // arg = grid index (0-based bench/board slot)
    EquipItem,
};

struct Config {
    bool enabled = false;
    bool paused = false;
    bool play_next_game = true;
    std::string game_mode = "normal";
    int queue_timeout = 150;           // seconds (Alune config.yaml)
    int buy_xp_chance = 50;            // percent per decision (Alune chances.buy_xp)
    bool surrender_early = false;      // after round 3-1 (Alune surrender_early)
    int surrender_random_delay = 0;    // seconds
    int min_gold = 0;                  // tftmod.v3.minGold: keep gold reserve when rolling
    int max_games = 0;                 // tftmod.v3.maxGames: 0 = unlimited
    double max_hours = 0.0;            // tftmod.v3.maxHours: 0 = unlimited
    std::string custom_comp;           // tftmod.customComp
    std::vector<std::string> traits;   // Alune traits: shop cards matching these are bought

    static Config defaults();
};

// Snapshot of the in-process game state.
// Flags that require vision (buttons/overlays) are supplied by the iOS backend
// from in-process UI inspection; flags that come from UE5 come from WorldReader.
struct Snapshot {
    GameState state = GameState::Unknown;
    bool backend_ready = false;        // UE5 reflection bridge resolved
    bool in_carousel = false;
    bool on_other_board = false;
    bool augment_offered = false;
    bool choose_one_hidden = false;
    bool choose_one_active = false;
    bool can_buy_xp = false;
    bool surrender_available = false;
    bool play_visible = false;
    bool accept_visible = false;
    bool check_visible = false;
    bool check_choice_visible = false;
    bool queue_cancel_visible = false;
    bool exit_now_visible = false;
    bool first_place_visible = false;
    int  round = 0;
    int  stage = 0;
    int  gold = -1;            // -1 when UE5 bridge does not expose gold
    int  health = -1;          // player HP (ported from updated build's Brain feed)
    int  level = -1;           // player level, -1 unknown
    int  rerolls = -1;         // free rerolls (NumRerolls)
    bool planning = false;     // IsPlanningPhase
    bool pvp_round = false;    // PvP vs PvE round
    // trait tags per shop slot (index 0..4), empty when unknown
    std::vector<std::string> shop_slot_traits;
    std::string status;
};

class Backend {
public:
    virtual ~Backend() {}
    virtual bool poll(Snapshot& out) = 0;
    virtual bool tap(ButtonId button) = 0;
    virtual bool tap_point(int x720, int y720) = 0;
    virtual bool rpc(RpcId cmd, int arg0) = 0;
    virtual double now() = 0;
    virtual void log(const std::string& msg) = 0;
};

class Engine {
public:
    explicit Engine(Backend& backend);
    void set_config(const Config& cfg) { cfg_ = cfg; }
    const Config& config() const { return cfg_; }
    void tick();                 // non-blocking; call from the overlay timer
    void reset();                // stop pending in-game / queue sequences
    int games_played() const { return games_played_; }
    bool stopped_by_limit() const { return stopped_by_limit_; }

private:
    enum class Phase { Idle, Queue, InGame, SurrenderWait };
    Backend& backend_;
    Config cfg_;
    Phase phase_ = Phase::Idle;
    int games_played_ = 0;
    double last_tick_ = 0.0;
    double phase_since_ = 0.0;
    double queue_since_ = 0.0;
    double action_after_ = 0.0;
    double surrender_after_ = 0.0;
    double enabled_since_ = 0.0;
    bool   queued_from_lobby_ = false;
    bool   stopped_by_limit_ = false;

    void take_app_decision(const Snapshot& s);
    void take_game_decision(const Snapshot& s);
    void handle_queue(const Snapshot& s);
    void buy_from_shop(const Snapshot& s);
    void handle_augments(const Snapshot& s);
    void surrender_game();
    bool wait_until(double t) const { return backend_.now() >= t; }
    int  rand_int(int lo, int hi);
};

} // namespace alune
