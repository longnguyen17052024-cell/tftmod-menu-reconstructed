#import "ue5_bridge.hpp"
#import "ue5_names.hpp"
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/getsect.h>
#include <cstring>
#include <cstdio>
#include <algorithm>
#include <set>

namespace alune {

static inline uint64_t ptr_clean(uint64_t p) { return p & 0x0000FFFFFFFFFFFFULL; }

UE5Bridge& UE5Bridge::shared() { static UE5Bridge b; return b; }

bool UE5Bridge::read(uint64_t addr, void* buf, size_t len) const {
    if (!addr || len == 0) return false;
    mach_vm_size_t out = 0;
    kern_return_t kr = mach_vm_read_overwrite(mach_task_self(), (mach_vm_address_t)addr,
                                              (mach_vm_size_t)len, (mach_vm_address_t)buf, &out);
    return kr == KERN_SUCCESS && out == len;
}

uint64_t UE5Bridge::read64(uint64_t addr, bool& ok) const {
    uint64_t v = 0;
    ok = read(addr, &v, sizeof(v));
    return v;
}

uint32_t UE5Bridge::read32(uint64_t addr, bool& ok) const {
    uint32_t v = 0;
    ok = read(addr, &v, sizeof(v));
    return v;
}

bool UE5Bridge::scan_image() {
    uint32_t count = _dyld_image_count();
    if (count == 0) return false;
    const mach_header_64* hdr = (const mach_header_64*)_dyld_get_image_header(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return false;
    header_ = (uint64_t)hdr;
    res_.slide = (uint64_t)_dyld_get_image_vmaddr_slide(0);
    const uint8_t* cmds = (const uint8_t*)(hdr + 1);
    uint64_t text_vm = 0, text_sz = 0, ustr_vm = 0, ustr_sz = 0, data_vm = 0, data_sz = 0;
    for (uint32_t i = 0; i < hdr->ncmds; ++i) {
        const load_command* lc = (const load_command*)cmds;
        if (lc->cmd == LC_SEGMENT_64) {
            const segment_command_64* seg = (const segment_command_64*)lc;
            uint64_t vm = seg->vmaddr + res_.slide;
            if (!strcmp(seg->segname, "__TEXT")) { text_vm = vm; text_sz = seg->vmsize; }
            if (!strcmp(seg->segname, "__DATA")) { data_vm = vm; data_sz = seg->vmsize; }
            const section_64* sec = (const section_64*)(seg + 1);
            for (uint32_t j = 0; j < seg->nsects; ++j) {
                if (!strcmp(sec[j].sectname, "__ustring")) {
                    ustr_vm = sec[j].addr + res_.slide;
                    ustr_sz = sec[j].size;
                }
            }
        } else if (lc->cmd == LC_FUNCTION_STARTS) {
            const linkedit_data_command* ldc = (const linkedit_data_command*)lc;
            // Function starts are ULEB deltas from __TEXT vmaddr; store file offset.
            func_starts_ = ldc->dataoff;
            func_starts_count_ = ldc->datasize;
        }
        cmds += lc->cmdsize;
    }
    res_.text_vm = text_vm; res_.text_size = text_sz;
    res_.ustring_vm = ustr_vm; res_.ustring_size = ustr_sz;
    res_.data_vm = data_vm; res_.data_size = data_sz;
    if (!text_vm || !data_vm) return false;

    // Decode ULEB128 LC_FUNCTION_STARTS into absolute VM addresses.
    if (func_starts_ && func_starts_count_) {
        uint8_t* buf = (uint8_t*)malloc(func_starts_count_);
        if (buf && read(header_ + func_starts_, buf, func_starts_count_)) {
            uint64_t p = 0, addr = text_vm - res_.slide;
            while (p < func_starts_count_) {
                uint64_t v = 0; int sh = 0; uint8_t b;
                do {
                    if (p >= func_starts_count_) break;
                    b = buf[p++];
                    v |= (uint64_t)(b & 0x7f) << sh;
                    sh += 7;
                } while (b & 0x80);
                if (p == 0) break;
                addr += v;
                func_offsets_.push_back(addr + res_.slide);
            }
        }
        free(buf);
    }
    return true;
}

// Try to decode a UTF-8 FName entry from a candidate FNamePool block.
// UE5 FNamePool entries are 2-byte length + UTF-8/UTF-16 chars + NUL.
static std::string decode_entry(const uint8_t* p, size_t max_len, bool wide) {
    if (!p || max_len < 4) return "";
    uint16_t len = (uint16_t)p[0] | ((uint16_t)p[1] << 8);
    if (len == 0 || len > 255) return "";
    std::string s;
    if (wide) {
        uint16_t tmp[256];
        if (len > 255) return "";
        size_t bytes = (size_t)len * 2;
        if (bytes + 2 > max_len) return "";
        memcpy(tmp, p + 2, bytes);
        for (uint16_t i = 0; i < len; ++i) {
            uint16_t c = tmp[i];
            if (c == 0 || c > 127) return "";
            s.push_back((char)c);
        }
    } else {
        if ((size_t)len + 2 > max_len) return "";
        for (uint16_t i = 0; i < len; ++i) {
            char c = (char)p[2 + i];
            if ((unsigned char)c < 0x20 || (unsigned char)c > 0x7e) return "";
            s.push_back(c);
        }
    }
    return s;
}

bool UE5Bridge::discover_fname_pool() {
    // Scan __DATA / __DATA_CONST for a pointer table of FNamePool blocks and
    // score decoded names against the embedded 455-entry cofi.offsets.v1 table.
    std::set<std::string> known(kUE5Names, kUE5Names + kUE5NameCount);
    uint64_t data_start = res_.data_vm;
    uint64_t data_size = res_.data_size;
    uint8_t page[4096];
    int best_hits = 0;
    uint64_t best_blocks = 0, best_stride = 0;
    int best_shift = 0;

    for (uint64_t off = 0; off + 4096 <= data_size; off += 4096) {
        bool ok = read(data_start + off, page, sizeof(page));
        if (!ok) continue;
        for (uint64_t j = 0; j + 8 <= 4096; j += 8) {
            uint64_t cand = ptr_clean(*(uint64_t*)(page + j));
            if (cand < 0x100000000ULL || cand > 0x300000000ULL) continue;
            // cand should be an array of block pointers; sample first 3 entries.
            for (int shift = 12; shift <= 17; ++shift) {
                int hits = 0;
                uint64_t blk[3];
                bool bok = read(cand, blk, sizeof(blk));
                if (!bok) continue;
                uint8_t sample[4096];
                for (int b = 0; b < 3; ++b) {
                    uint64_t bp = ptr_clean(blk[b]);
                    if (bp < 0x100000000ULL || bp > 0x300000000ULL) continue;
                    if (!read(bp, sample, sizeof(sample))) continue;
                    // Walk a few entries at plausible offsets in the block.
                    for (uint32_t pos = 0; pos + 64 < sizeof(sample); pos += 8) {
                        std::string n = decode_entry(sample + pos, sizeof(sample) - pos, false);
                        if (n.size() >= 3 && known.count(n)) ++hits;
                        std::string w = decode_entry(sample + pos, sizeof(sample) - pos, true);
                        if (w.size() >= 3 && known.count(w)) ++hits;
                    }
                }
                if (hits > best_hits) {
                    best_hits = hits; best_blocks = cand; best_shift = shift; best_stride = 0;
                }
            }
        }
    }
    if (best_hits < 12 || !best_blocks) return false;
    block_ptrs_ = best_blocks;
    block_shift_ = best_shift;
    res_.fname_blocks = best_blocks;
    res_.fname_hits = best_hits;
    (void)best_stride;
    return true;
}

bool UE5Bridge::discover_object_array() {
    // Search for TUObjectArray header: NumObjects, MaxObjects, NumChunks, MaxChunks,
    // followed by Chunks pointer array (UE5 runtime layout).
    uint8_t page[4096];
    int best_score = 0;
    uint64_t best_vm = 0; int best_num = 0, best_max = 0, best_stride = 0, best_item = 0, best_name = 0, best_outer = 0;
    uint64_t data_start = res_.data_vm;
    uint64_t data_size = res_.data_size;

    for (uint64_t off = 0; off + 4096 <= data_size; off += 4096) {
        if (!read(data_start + off, page, sizeof(page))) continue;
        for (uint64_t j = 0; j + 32 <= 4096; j += 4) {
            int32_t n = *(int32_t*)(page + j);
            int32_t mx = *(int32_t*)(page + j + 4);
            if (n < 1000 || mx < n || mx > 10000000) continue;
            int32_t nc = *(int32_t*)(page + j + 8);
            int32_t mc = *(int32_t*)(page + j + 12);
            if (nc <= 0 || nc > 512 || mc < nc || mc > 512) continue;
            int shift = 0;
            while ((1 << shift) < mx / (nc ? nc : 1)) ++shift;
            if (shift < 10 || shift > 20) continue;
            int per = 1 << shift;
            if (nc != (mx + per - 1) / per && mc < (mx + per - 1) / per) continue;
            bool ok = false;
            uint64_t chunks = ptr_clean(read64(data_start + off + j + 16, ok));
            if (!ok || chunks < 0x100000000ULL || chunks > 0x300000000ULL) continue;
            uint64_t first = ptr_clean(read64(chunks, ok));
            if (!ok || first < 0x100000000ULL || first > 0x300000000ULL) continue;
            // Validate first FUObjectItem.Object looks like a UObject (vtable in __TEXT/__DATA).
            uint64_t obj = ptr_clean(read64(first, ok));
            if (!ok || obj < 0x100000000ULL || obj > 0x300000000ULL) continue;
            uint64_t vt = ptr_clean(read64(obj, ok));
            if (!ok || vt < res_.text_vm || vt >= res_.text_vm + res_.text_size + 0x400000ULL) continue;
            int score = 10 + std::min(n, 50000) / 5000;
            // Sample a few objects and look for plausible FName indices / Outer pointers.
            uint8_t items[4096];
            if (read(first, items, sizeof(items))) {
                for (int name_cand = 8; name_cand <= 0x30; name_cand += 4) {
                    for (int outer_cand = 8; outer_cand <= 0x40; outer_cand += 8) {
                        if (name_cand == outer_cand) continue;
                        for (int k = 0; k < 8; ++k) {
                            uint32_t nm = *(uint32_t*)(items + k * 32 + name_cand);
                            if (nm < 1 || nm > 2000000) continue;
                            uint64_t outer = ptr_clean(*(uint64_t*)(items + k * 32 + outer_cand));
                            if (outer >= 0x100000000ULL && outer <= 0x300000000ULL) { ++score; break; }
                        }
                    }
                }
            }
            if (score > best_score) {
                best_score = score; best_vm = data_start + off + j;
                best_num = n; best_max = mx; best_stride = 32; best_item = 0;
            }
        }
    }
    if (best_score < 12 || !best_vm) return false;
    obj_array_vm_ = best_vm;
    per_chunk_ = best_stride ? (1 << 16) : 0; // recomputed below from header
    bool ok = false;
    int32_t mx = (int32_t)read32(best_vm + 4, ok);
    int32_t nc = (int32_t)read32(best_vm + 8, ok);
    per_chunk_ = (nc > 0 && mx > 0) ? ((mx + nc - 1) / nc) : 0;
    chunks_ptr_ = best_vm + 16;
    res_.obj_array = best_vm;
    res_.obj_count = best_num;
    res_.obj_max = best_max;
    res_.obj_stride = best_stride;
    res_.item_obj_off = best_item;
    res_.name_off = best_name;
    res_.outer_off = best_outer;
    res_.obj_score = best_score;
    (void)per_chunk_;
    return true;
}

bool UE5Bridge::discover_process_event() {
    // Find UTF-16 "FindFunctionChecked" in __ustring, then ADRP+ADD xrefs in __text
    // and vote on the vtable offset used for ProcessEvent calls in that function.
    const char16_t needle[] = u"FindFunctionChecked";
    const size_t nlen = sizeof(needle);
    uint8_t* us = (uint8_t*)malloc(res_.ustring_size);
    if (!us || !read(res_.ustring_vm, us, res_.ustring_size)) { free(us); return false; }
    std::vector<uint64_t> targets;
    for (size_t i = 0; i + nlen <= res_.ustring_size; i += 2) {
        if (memcmp(us + i, needle, nlen) == 0) targets.push_back(res_.ustring_vm + i);
    }
    free(us);
    if (targets.empty()) return false;

    uint8_t* tx = (uint8_t*)malloc(res_.text_size);
    if (!tx || !read(res_.text_vm, tx, res_.text_size)) { free(tx); return false; }
    std::vector<uint64_t> xrefs;
    for (size_t p = 0; p + 8 <= res_.text_size; p += 4) {
        uint32_t w = *(uint32_t*)(tx + p);
        if ((w & 0x9f000000U) != 0x90000000U) continue;
        int64_t immlo = (w >> 29) & 3, imm21 = (w >> 5) & 0x7ffff;
        int64_t imm = (imm21 << 2) | immlo;
        if (imm & (1LL << 20)) imm -= (1LL << 21);
        uint64_t page = ((res_.text_vm + p) & ~0xfffULL) + (imm << 12);
        uint32_t w2 = *(uint32_t*)(tx + p + 4);
        if ((w2 & 0xffc00000U) != 0x91000000U) continue;
        uint64_t t = page + ((w2 >> 10) & 0xfff);
        for (uint64_t target : targets) if (t == target || t == target + 2) { xrefs.push_back(res_.text_vm + p); break; }
    }
    if (xrefs.empty()) { free(tx); return false; }

    // For each xref find containing function via LC_FUNCTION_STARTS, then vote on
    // LDR X?, [X?, #imm] offsets preceding BL instructions.
    std::vector<int> vote(0x1000, 0);
    int total = 0;
    for (uint64_t xr : xrefs) {
        uint64_t fn_start = 0;
        for (uint64_t f : func_offsets_) { if (f <= xr) fn_start = f; else break; }
        if (!fn_start) continue;
        uint64_t fn_end = xr + 0x2000;
        for (uint64_t f : func_offsets_) { if (f > xr) { fn_end = f; break; } }
        if (fn_end > res_.text_vm + res_.text_size) fn_end = res_.text_vm + res_.text_size;
        uint64_t start = std::max(fn_start, fn_end - 0x4000ULL);
        size_t s = (size_t)(start - res_.text_vm), e = (size_t)(fn_end - res_.text_vm);
        uint64_t last_ldr[8] = {0}; int ldr_n = 0;
        for (size_t p = s; p + 4 <= e; p += 4) {
            uint32_t w = *(uint32_t*)(tx + p);
            if ((w & 0xffc00000U) == 0xf9400000U) { // LDR Xt, [Xn, #uimm12*8]
                uint64_t off = ((w >> 10) & 0xfffULL) * 8;
                if (off >= 0x40 && off < 0x1000 && off % 8 == 0) last_ldr[ldr_n++ % 8] = off;
            } else if ((w & 0xfc000000U) == 0x94000000U) { // BL
                for (int k = 0; k < ldr_n; ++k) {
                    uint64_t off = last_ldr[k];
                    if (off) { vote[off / 8]++; total++; }
                }
                ldr_n = 0;
            }
        }
    }
    free(tx);
    int best = -1, best_votes = 0;
    for (size_t i = 1; i < vote.size(); ++i) {
        if (vote[i] > best_votes) { best_votes = vote[i]; best = (int)i; }
    }
    res_.pe_votes = best_votes;
    res_.pe_total = total;
    if (best < 0 || best_votes < 50 || (total > 0 && best_votes * 100 / total < 80)) return false;
    pe_slot_byte_ = (uint64_t)best * 8;
    res_.pe_slot = best;
    return true;
}

UE5ProbeResult UE5Bridge::probe() {
    if (res_.ready) return res_;
    res_ = UE5ProbeResult();
    bool ok = scan_image();
    if (ok) ok = discover_process_event();
    if (ok) ok = discover_fname_pool();
    if (ok) ok = discover_object_array();
    res_.ready = ok;
    char buf[512];
    snprintf(buf, sizeof(buf),
             "UE5 probe: %s | PE slot=%d (%d/%d) | FName hits=%d | ObjArray=%d/%d score=%d",
             ok ? "READY" : "NOT READY", res_.pe_slot, res_.pe_votes, res_.pe_total,
             res_.fname_hits, res_.obj_count, res_.obj_max, res_.obj_score);
    res_.summary = buf;
    return res_;
}

std::string UE5Bridge::read_fname(uint32_t index) const {
    if (!block_ptrs_ || index > 2000000) return "";
    uint64_t block_idx = (uint64_t)index >> block_shift_;
    uint64_t in_block = (uint64_t)index & ((1ULL << block_shift_) - 1);
    bool ok = false;
    uint64_t bp = ptr_clean(read64(block_ptrs_ + block_idx * 8, ok));
    if (!ok || bp < 0x100000000ULL) return "";
    uint8_t buf[512];
    if (!read(bp + in_block, buf, sizeof(buf))) return "";
    std::string s = decode_entry(buf, sizeof(buf), false);
    if (s.empty()) s = decode_entry(buf, sizeof(buf), true);
    return s;
}

uintptr_t UE5Bridge::vtable_slot(uintptr_t uobject) const {
    if (!uobject || !pe_slot_byte_) return 0;
    bool ok = false;
    uint64_t vt = ptr_clean(read64(uobject, ok));
    if (!ok) return 0;
    uint64_t fn = ptr_clean(read64(vt + pe_slot_byte_, ok));
    return ok ? (uintptr_t)fn : 0;
}

std::string UE5Bridge::read_class_name(uintptr_t uobject) const {
    bool ok = false;
    uint64_t vt = ptr_clean(read64(uobject, ok));
    if (!ok || vt < res_.text_vm || vt > res_.text_vm + res_.text_size + 0x800000ULL) return "";
    uint64_t uclass = ptr_clean(read64(vt + 0x10, ok)); // UObject::GetClass() at vtable+0x10 (may vary)
    if (!ok) return "";
    // UClass name is typically at UClass+0x60..0x80; scan small window for a known FName index.
    uint8_t buf[0x100];
    if (!read(uclass, buf, sizeof(buf))) return "";
    for (size_t off = 0; off + 4 <= sizeof(buf); off += 4) {
        uint32_t idx = *(uint32_t*)(buf + off);
        if (idx == 0 || idx > 2000000) continue;
        std::string n = read_fname(idx);
        if (n.find("TFT") != std::string::npos || n == "Actor" || n == "PlayerController" || n == "Object") return n;
    }
    return "";
}

uintptr_t UE5Bridge::find_object(const char* class_name) {
    if (!res_.ready || !obj_array_vm_) return 0;
    bool ok = false;
    uint64_t chunks = ptr_clean(read64(chunks_ptr_, ok));
    if (!ok) return 0;
    uint32_t max = res_.obj_max;
    for (uint32_t i = 0; i < max; i += 32) {
        uint64_t chunk = ptr_clean(read64(chunks + (i / per_chunk_) * 8, ok));
        if (!ok || !chunk) continue;
        uint8_t items[32 * 32]; // 32 FUObjectItem (stride 32)
        if (!read(chunk + (i % per_chunk_) * 32, items, sizeof(items))) continue;
        for (int k = 0; k < 32 && i + k < (uint32_t)res_.obj_count; ++k) {
            uint64_t obj = ptr_clean(*(uint64_t*)(items + k * 32));
            if (obj < 0x100000000ULL) continue;
            std::string cn = read_class_name(obj);
            if (cn == class_name) return (uintptr_t)obj;
        }
    }
    return 0;
}

uintptr_t UE5Bridge::find_function(uintptr_t uobject, const char* fn_name) {
    if (!uobject || !res_.ready) return 0;
    bool ok = false;
    uint64_t vt = ptr_clean(read64(uobject, ok));
    if (!ok) return 0;
    uint64_t uclass = ptr_clean(read64(vt + 0x10, ok));
    if (!ok) return 0;
    // UStruct.Children / UField.Next offsets are discovered at runtime in the
    // original dumper; if unavailable we cannot safely walk the chain.
    return 0;
}

bool UE5Bridge::call_function(uintptr_t uobject, const char* fn_name, void* params) {
    uint64_t pe = vtable_slot(uobject);
    if (!pe) return false;
    uintptr_t fn = find_function(uobject, fn_name);
    if (!fn) return false;
    typedef void (*PEFn)(uintptr_t, uintptr_t, void*, void*);
    ((PEFn)pe)(uobject, fn, params, nullptr);
    return true;
}

} // namespace alune
