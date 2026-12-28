// Safe in-process UE5 reflection bridge for TFT iOS (arm64).
// Ported from the discovery strategy evidenced in the original tftmod.dylib:
//   * Mach-O image/slide via _dyld_get_image_header/vmaddr_slide
//   * FNamePool.Blocks + GUObjectArray.ObjObjects scored against embedded FName table
//   * ProcessEvent vtable slot voted from ADRP+ADD xrefs to UTF-16 "FindFunctionChecked"
// All cross-process memory is read through mach_vm_read_overwrite so a bad
// candidate pointer can never SIGSEGV the game. Nothing is invoked unless the
// probe passes its validation thresholds.

#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace alune {

struct UE5ProbeResult {
    bool ready = false;
    uint64_t slide = 0;
    uint64_t text_vm = 0, text_size = 0;
    uint64_t ustring_vm = 0, ustring_size = 0;
    uint64_t data_vm = 0, data_size = 0;
    uint64_t fname_blocks = 0;
    int      fname_hits = 0;
    uint64_t obj_array = 0;
    int      obj_count = 0, obj_max = 0, obj_stride = 0;
    int      item_obj_off = 0, name_off = 0, outer_off = 0, obj_score = 0;
    int      pe_slot = -1, pe_votes = 0, pe_total = 0;
    std::string summary;
};

class UE5Bridge {
public:
    static UE5Bridge& shared();
    UE5ProbeResult probe();          // idempotent, safe to call from menus
    const UE5ProbeResult& result() const { return res_; }
    bool ready() const { return res_.ready; }

    // Resolve a live UObject by UClass name (e.g. "TFTShopPlayerSubsystem").
    uintptr_t find_object(const char* class_name);
    // Resolve a UFunction by name on a UClass/UObject chain.
    uintptr_t find_function(uintptr_t uobject, const char* fn_name);
    // Invoke a UFunction via the discovered ProcessEvent vtable slot.
    bool call_function(uintptr_t uobject, const char* fn_name, void* params);

private:
    UE5Bridge() {}
    bool scan_image();
    bool discover_fname_pool();
    bool discover_object_array();
    bool discover_process_event();
    bool read(uint64_t addr, void* buf, size_t len) const;
    uint64_t read64(uint64_t addr, bool& ok) const;
    uint32_t read32(uint64_t addr, bool& ok) const;
    std::string read_fname(uint32_t index) const;
    std::string read_class_name(uintptr_t uobject) const;
    uintptr_t vtable_slot(uintptr_t uobject) const;

    UE5ProbeResult res_;
    uint64_t header_ = 0;
    uint64_t func_starts_ = 0;
    uint32_t func_starts_count_ = 0;
    std::vector<uint64_t> func_offsets_;
    uint64_t obj_array_vm_ = 0;
    int per_chunk_ = 0;
    uint64_t chunks_ptr_ = 0;
    uint64_t fname_stride_ = 0;   // bytes per FName entry
    uint64_t block_ptrs_ = 0;     // array of block base pointers
    int block_shift_ = 0;
    uint64_t pe_slot_byte_ = 0;   // vtable byte offset of ProcessEvent
};

} // namespace alune
