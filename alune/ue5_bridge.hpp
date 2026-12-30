// Safe in-process UE5 reflection bridge for TFT iOS (arm64).
// Strategy mirrors the discovery evidenced in the original tftmod.dylib:
//   * Mach-O image/slide via _dyld_get_image_header/vmaddr_slide
//   * FNamePool.Blocks + GUObjectArray.ObjObjects scored against the embedded
//     455-entry cofi.offsets.v1 FName table
//   * ProcessEvent vtable slot voted from ADRP+ADD xrefs to UTF-16
//     "FindFunctionChecked" in __ustring
//   * UStruct.SuperStruct / Children / UField.Next discovered from UClass
//     Object / Actor relationships, enabling UFunction lookup by FName
// All cross-process memory is read through vm_read_overwrite so a bad
// candidate pointer can never SIGSEGV the game. Nothing is invoked unless
// every probe stage passes its validation threshold.

#pragma once
#include <cstdint>
#include <string>
#include <map>
#include <unordered_map>
#include <vector>
#include <atomic>

namespace alune {

struct UE5ProbeResult {
    bool ready = false;
    bool probed = false;
    bool image_ok = false, pe_ok = false, fname_ok = false, obj_ok = false, ustruct_ok = false;
    uint64_t slide = 0;
    uint64_t text_vm = 0, text_size = 0;
    uint64_t ustring_vm = 0, ustring_size = 0;
    uint64_t data_vm = 0, data_size = 0;
    uint64_t fname_blocks = 0;
    int      fname_hits = 0;
    int      fname_unit = 0;
    uint64_t obj_array = 0;
    int      obj_count = 0, obj_max = 0, obj_stride = 0;
    int      item_obj_off = 0, name_off = 0, outer_off = 0, obj_score = 0;
    int      ustruct_super = -1, ustruct_children = -1, ufield_next = -1, ufield_name = -1;
    int      uobject_class_off = -1;
    int      pe_slot = -1, pe_votes = 0, pe_total = 0;
    std::string summary;
    std::string detail; // multi-line diagnostic
};

class UE5Bridge {
public:
    static UE5Bridge& shared();
    UE5ProbeResult probe();          // cached; safe to call from the timer
    UE5ProbeResult reprobe();        // explicit user-triggered re-scan
    const UE5ProbeResult& result() const { return res_; }
    bool ready() const { return res_.ready; }

    // Resolve a live UObject by UClass/FName (e.g. "TFTShopPlayerSubsystem").
    uintptr_t find_object(const char* class_name);
    // Resolve a UFunction by name by walking the UClass Super/Children chain.
    uintptr_t find_function(uintptr_t uobject, const char* fn_name);
    // Invoke a UFunction via the discovered ProcessEvent vtable slot.
    bool call_function(uintptr_t uobject, const char* fn_name, int int_arg);

    // ---- Extended API (cosmetics engine + snapshot reads) ----
    // ProcessEvent with a caller-built param buffer (returns false if bridge
    // is not ready or the function cannot be resolved). Params must stay
    // <= 256 bytes and zero-initialised by the caller.
    bool invoke(uintptr_t uobject, const char* fn_name, void* params, uint32_t size);
    // UFunction address + ProcessEvent for callers that cache fn pointers.
    uintptr_t pe_address(uintptr_t uobject) const;
    // Property discovery: walk UClass children for an FProperty by name and
    // return {found, offset} using the probed FProperty.Offset_Internal.
    bool find_property(uintptr_t uobject, const char* prop_name, int& out_offset) const;
    // Copy a property's value (<= 64 bytes) from a UObject. Struct-returning
    // properties are read as raw bytes at the discovered offset.
    bool get_prop(uintptr_t uobject, const char* prop_name, void* out, uint32_t size);
    bool set_prop(uintptr_t uobject, const char* prop_name, const void* in, uint32_t size);
    bool prop_ready() const { return prop_off_ > 0; }
    // Raw pointer read at +offset, for callers composing larger struct reads.
    uint64_t read64_pub(uint64_t addr, bool& ok) const { return read64(addr, ok); }

private:
    UE5Bridge() {}
    bool scan_image();
    bool discover_fname_pool();
    bool discover_object_array();
    bool discover_ustruct();
    bool discover_process_event();
    bool read(uint64_t addr, void* buf, size_t len) const;
    uint64_t read64(uint64_t addr, bool& ok) const;
    uint32_t read32(uint64_t addr, bool& ok) const;
    std::string read_fname(uint32_t index, int unit = 0) const;
    uint32_t object_fname_idx(uint64_t item_addr) const;
    uintptr_t object_of_item(uint64_t item_addr) const;
    uintptr_t class_of_object(uintptr_t uobject) const;
    uintptr_t vtable_slot(uintptr_t uobject) const;
    bool valid_heap_ptr(uint64_t p) const;
    bool valid_code_ptr(uint64_t p) const;

    UE5ProbeResult res_;
    bool probed_ = false;
    std::atomic<bool> probing_{false};
    int prop_off_ = -1;           // FProperty.Offset_Internal discovered from UClass Object
    uint64_t header_ = 0;
    uint64_t func_starts_ = 0;
    uint32_t func_starts_count_ = 0;
    std::vector<uint64_t> func_offsets_;
    uint64_t data_ranges_[4][2] = {{0,0},{0,0},{0,0},{0,0}}; // __DATA / __DATA_CONST / __BSS vm,size
    int data_range_count_ = 0;
    std::unordered_map<uint64_t, std::string> ptr_name_;
    std::map<std::string, uint64_t> obj_cache_;    // class name -> last seen UObject
    std::map<std::string, double> obj_cache_at_;   // monotonic timestamp
    uint64_t obj_array_vm_ = 0;
    int per_chunk_ = 0;
    int obj_stride_ = 32;
    uint64_t chunks_ptr_ = 0;
    uint64_t fname_stride_ = 0;
    uint64_t block_ptrs_ = 0;     // array of block base pointers
    int block_shift_ = 16;
    int fname_unit_ = 2;          // bytes per FNameEntryId offset unit (1 or 2)
    uint64_t pe_slot_byte_ = 0;   // vtable byte offset of ProcessEvent
};

} // namespace alune
