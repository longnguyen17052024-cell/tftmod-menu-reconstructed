// TFT cosmetics engine (tactician skin / arena / boom swap), ported from the
// reverse-engineered tftmod.dylib feature set:
//   * Tactician: FindTactician/FindTacticianClone -> SkeletalMeshComponent ->
//     SetSkinnedAssetAndUpdate + SetRelativeScale3D/SetRelativeLocation +
//     PlaySlotAnimationAsDynamicMontage (idle/run/dance).
//   * Arena: PlayerController.GetPlayerArena -> TFTLevelInstance.World ->
//     soft class path swap + OnRep_SwapCounter to make the server-side swap
//     authoritative (client-local visuals only).
//   * Boom: TFTPlayerCosmeticLoadout.Entries -> Client_ReceiveCosmeticLoadout
//     on the next server update (festival/boom assets).
// Assets are looked up from the local asset registry by package path
// (DA_Tactician_<name>, DA_Arena_<name>, DA_Boom_<name>) and may require the
// user to download the cosmetic's asset package inside the game first.
#pragma once
#include <string>
#include <vector>

namespace alune {

enum class CosmeticKind : int { Tactician = 0, Arena = 1, Boom = 2 };

struct CosmeticResult {
    bool ok = false;
    std::string status;   // user-facing (Vietnamese, matches dylib wording)
};

class Cosmetics {
public:
    static Cosmetics& shared();

    // Load the persisted selection (tftmod.skin / arena / boom + Asset/Path)
    // and apply it if the game is in a state that allows it.
    void load_persisted();
    // Apply the chosen cosmetic for `kind` right now (in match or lobby).
    CosmeticResult apply(CosmeticKind kind, const std::string& asset_path);
    // Revert to the game default (clears persisted selection).
    CosmeticResult revert(CosmeticKind kind);
    // Re-apply any persisted selection whenever the tactician/arena appears
    // (called from the alune tick so the swap survives scene changes).
    void tick();
    // Human-readable status line for the menu.
    std::string status(CosmeticKind kind) const;
    // True when the chosen package for `kind` is present in the asset registry.
    bool package_loaded(CosmeticKind kind) const;

    const std::string& chosen(CosmeticKind kind) const { return chosen_[(int)kind]; }
    void set_chosen(CosmeticKind kind, const std::string& asset);

private:
    Cosmetics() {}
    // Soft-load a package path via KismetSystemLibrary.LoadAsset_Blocking /
    // Conv_SoftObjPathToSoftObjRef; returns 0 when not yet downloaded.
    uint64_t soft_load(const std::string& package_path);
    // Walk FindTactician / FindTacticianClone on the current PlayerController.
    uint64_t find_tactician();
    // Arena level instance from TFTOnlinePlayerController.GetPlayerArena.
    uint64_t find_player_arena();
    // Mesh component of an actor (SkeletalMeshComponent via MeshComponent).
    uint64_t mesh_of(uint64_t actor);
    // Build "DA_Tactician_<name>" style package path from a friendly name.
    static std::string package_for(CosmeticKind kind, const std::string& name);

    std::string chosen_[3];
    std::string status_[3] = {"chua doi", "chua doi", "chua doi"};
    uint64_t applied_actor_[3] = {0, 0, 0};
    int pending_reapply_[3] = {0, 0, 0}; // frames to wait before re-apply
};

} // namespace alune
