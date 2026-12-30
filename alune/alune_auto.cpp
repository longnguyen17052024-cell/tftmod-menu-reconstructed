#include "alune_auto.hpp"
#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <ctime>

namespace alune {

Config Config::defaults() {
    Config c;
    // Alune alune/resources/config.yaml (version 16, set 19)
    c.game_mode = "normal";
    c.queue_timeout = 150;
    c.buy_xp_chance = 50;
    c.surrender_early = false;
    c.surrender_random_delay = 0;
    c.traits = { "hyperpop", "frontman" };
    return c;
}

Engine::Engine(Backend& backend) : backend_(backend), cfg_(Config::defaults()) {
    std::srand((unsigned)std::time(nullptr));
}

void Engine::reset() {
    phase_ = Phase::Idle;
    queued_from_lobby_ = false;
    stopped_by_limit_ = false;
    action_after_ = 0.0;
    surrender_after_ = 0.0;
    queue_since_ = 0.0;
}

int Engine::rand_int(int lo, int hi) {
    if (hi <= lo) return lo;
    return lo + (std::rand() % (hi - lo + 1));
}

static bool ieq(const std::string& a, const std::string& b) {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); ++i) {
        if (std::tolower((unsigned char)a[i]) != std::tolower((unsigned char)b[i])) return false;
    }
    return true;
}

static bool contains_trait(const std::string& haystack, const std::string& needle) {
    if (needle.empty()) return false;
    // Match trait token boundaries against either "DA_Frontman19_1" or "Frontman".
    auto it = std::search(haystack.begin(), haystack.end(), needle.begin(), needle.end(),
        [](char c1, char c2) { return std::tolower((unsigned char)c1) == std::tolower((unsigned char)c2); });
    return it != haystack.end();
}

void Engine::tick() {
    const double now = backend_.now();
    if (!cfg_.enabled || cfg_.paused || !cfg_.play_next_game) return;
    if (enabled_since_ == 0.0) enabled_since_ = now;
    // Stop conditions seen in tftmod.dylib: tftmod.v3.maxGames / tftmod.v3.maxHours
    if (cfg_.max_games > 0 && games_played_ >= cfg_.max_games) {
        cfg_.enabled = false;
        stopped_by_limit_ = true;
        backend_.log("[alune] stop: maxGames reached (" + std::to_string(games_played_) + ")");
        return;
    }
    if (cfg_.max_hours > 0.0 && (now - enabled_since_) >= cfg_.max_hours * 3600.0) {
        cfg_.enabled = false;
        stopped_by_limit_ = true;
        backend_.log("[alune] stop: maxHours reached");
        return;
    }
    // Alune's loop()/take_app_decision() polls every ~2 s.
    if (now - last_tick_ < 1.5) return;
    last_tick_ = now;

    Snapshot s;
    if (!backend_.poll(s)) return;
    if (!s.status.empty()) backend_.log(s.status);

    if (phase_ == Phase::Queue) {
        handle_queue(s);
        return;
    }
    if (phase_ == Phase::SurrenderWait) {
        if (wait_until(surrender_after_)) {
            surrender_game();
            phase_ = Phase::Idle;
        }
        return;
    }
    take_app_decision(s);
}

void Engine::handle_queue(const Snapshot& s) {
    if (s.accept_visible) {
        backend_.tap(ButtonId::Accept);
        backend_.log("[alune] queue accepted");
        queue_since_ = 0.0;
        phase_ = Phase::Idle;
        return;
    }
    if (s.check_visible || s.check_choice_visible) {
        backend_.tap(s.check_choice_visible ? ButtonId::CheckChoice : ButtonId::Check);
        backend_.log("[alune] queue declined/ended, acknowledging");
        phase_ = Phase::Idle;
        return;
    }
    if (s.state != GameState::InQueue && s.state != GameState::Lobby) {
        phase_ = Phase::Idle;
        return;
    }
    if (backend_.now() - queue_since_ >= (double)cfg_.queue_timeout) {
        if (s.queue_cancel_visible) {
            backend_.tap(ButtonId::ExitQueue);
            backend_.log("[alune] queue exited due to timeout");
        }
        phase_ = Phase::Idle;
    }
}

void Engine::take_app_decision(const Snapshot& s) {
    switch (s.state) {
    case GameState::ChoiceConfirm:
        backend_.log("[alune] choice confirm -> accept");
        backend_.tap(ButtonId::CheckChoice);
        break;
    case GameState::QueueMissed:
        backend_.log("[alune] queue missed -> check");
        backend_.tap(ButtonId::Check);
        break;
    case GameState::MainMenu:
        backend_.log("[alune] main menu -> play");
        backend_.tap(ButtonId::Play);
        break;
    case GameState::ChooseMode:
        backend_.log("[alune] choose mode -> play");
        backend_.tap(ButtonId::Play);
        break;
    case GameState::Lobby:
        if (!queued_from_lobby_) {
            backend_.log("[alune] lobby -> queue TFT");
            backend_.tap(ButtonId::Play);
            queued_from_lobby_ = true;
        }
        phase_ = Phase::Queue;
        queue_since_ = backend_.now();
        break;
    case GameState::InQueue:
        phase_ = Phase::Queue;
        if (queue_since_ == 0.0) queue_since_ = backend_.now();
        break;
    case GameState::InGame:
        phase_ = Phase::InGame;
        queued_from_lobby_ = false;
        take_game_decision(s);
        break;
    case GameState::PostGame:
        backend_.log("[alune] post game -> play again");
        ++games_played_;
        backend_.tap(ButtonId::Play);
        queued_from_lobby_ = false;
        break;
    case GameState::Loading:
    default:
        break;
    }
}

void Engine::handle_augments(const Snapshot& s) {
    if (!s.augment_offered) return;
    if (!s.backend_ready) {
        // Without in-process RPC, fall back to in-app taps on augment UI.
        const ButtonId rolls[3] = { ButtonId::AugmentRoll1, ButtonId::AugmentRoll2, ButtonId::AugmentRoll3 };
        const ButtonId picks[3] = { ButtonId::Augment1, ButtonId::Augment2, ButtonId::Augment3 };
        for (int i = 0; i < 3; ++i) if (rand_int(0, 1)) backend_.tap(rolls[i]);
        backend_.tap(picks[rand_int(0, 2)]);
        return;
    }
    for (int i = 0; i < 3; ++i) {
        if (rand_int(0, 1)) backend_.rpc(RpcId::AugmentChoiceReroll, i);
    }
    backend_.rpc(RpcId::AugmentChoiceSelect, rand_int(0, 2));
}

void Engine::buy_from_shop(const Snapshot& s) {
    if (cfg_.traits.empty() || s.shop_slot_traits.empty()) return;
    for (size_t slot = 0; slot < s.shop_slot_traits.size() && slot < 5; ++slot) {
        for (const auto& trait : cfg_.traits) {
            if (contains_trait(s.shop_slot_traits[slot], trait)) {
                backend_.log("[alune] buy shop slot " + std::to_string(slot + 1) + " (" + trait + ")");
                if (s.backend_ready) backend_.rpc(RpcId::ShopPurchase, (int)slot);
                else backend_.tap((ButtonId)((int)ButtonId::StoreCard1 + slot));
                break;
            }
        }
    }
}

void Engine::take_game_decision(const Snapshot& s) {
    if (!wait_until(action_after_)) return;
    action_after_ = backend_.now() + 1.0;

    if (s.in_carousel) {
        backend_.log("[alune] carousel -> tap random target");
        backend_.tap_point(rand_int(420, 825), rand_int(180, 425));
        return;
    }
    if (s.on_other_board) {
        backend_.log("[alune] other board -> return to board");
        backend_.tap(ButtonId::ReturnToBoard);
        return;
    }

    handle_augments(s);

    if (s.choose_one_hidden) {
        backend_.log("[alune] reveal choose-one");
        backend_.tap(ButtonId::ChooseOneHidden);
        action_after_ = backend_.now() + 2.0;
        return;
    }
    if (s.choose_one_active) {
        backend_.log("[alune] pick choose-one");
        backend_.tap(ButtonId::ChooseOne);
        return;
    }

    bool reserve_gold = cfg_.min_gold > 0 && s.gold >= 0 && s.gold < cfg_.min_gold;
    if (s.can_buy_xp && !reserve_gold && rand_int(1, 100) <= cfg_.buy_xp_chance) {
        backend_.log("[alune] buy XP");
        if (s.backend_ready) backend_.rpc(RpcId::ShopExp, 0);
        else backend_.tap(ButtonId::BuyXP);
    }

    buy_from_shop(s);

    // Alune check_surrender_state(): surrender at phase 3-2 when configured.
    if (cfg_.surrender_early && s.surrender_available && phase_ != Phase::SurrenderWait) {
        int delay = cfg_.surrender_random_delay > 0 ? rand_int(0, cfg_.surrender_random_delay) : 0;
        backend_.log("[alune] surrender scheduled in " + std::to_string(delay) + "s");
        surrender_after_ = backend_.now() + (double)delay;
        phase_ = Phase::SurrenderWait;
    }
    if (s.exit_now_visible) {
        backend_.tap(ButtonId::ExitNow);
        ++games_played_;
        phase_ = Phase::Idle;
    }
}

void Engine::surrender_game() {
    backend_.tap(ButtonId::Surrender);
    backend_.tap(ButtonId::CheckSurrender);
    backend_.log("[alune] surrendered");
}

} // namespace alune
