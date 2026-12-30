#import "ue5_bridge.hpp"
#import "ue5_names.hpp"
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <algorithm>
#include <set>
#include <thread>
#include <atomic>
#include <time.h>

namespace alune {

static double monotonic_now() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1000000000.0;
}

static inline uint64_t ptr_clean(uint64_t p) { return p & 0x0000FFFFFFFFFFFFULL; }

UE5Bridge& UE5Bridge::shared() { static UE5Bridge b; return b; }

bool UE5Bridge::read(uint64_t addr, void* buf, size_t len) const {
    if (!addr || len == 0) return false;
    vm_size_t out = 0;
    kern_return_t kr = vm_read_overwrite(mach_task_self(), (vm_address_t)addr,
                                         (vm_size_t)len, (vm_address_t)buf, &out);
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

bool UE5Bridge::valid_heap_ptr(uint64_t p) const {
    return p >= 0x100000000ULL && p <= 0x400000000ULL;
}

bool UE5Bridge::valid_code_ptr(uint64_t p) const {
    return res_.text_vm != 0 && p >= res_.text_vm && p < res_.text_vm + res_.text_size;
}

static std::string printable_name(const uint8_t* p, size_t max_len, bool wide) {
    if (!p || max_len < 4) return "";
    uint16_t hdr = (uint16_t)p[0] | ((uint16_t)p[1] << 8);
    uint16_t len = hdr & 0x3fff;
    bool is_wide = wide || ((hdr >> 14) & 1);
    if (len == 0 || len > 255) return "";
    std::string s;
    if (is_wide) {
        if ((size_t)len * 2 + 2 > max_len) return "";
        for (uint16_t i = 0; i < len; ++i) {
            uint16_t c = (uint16_t)p[2 + i * 2] | ((uint16_t)p[3 + i * 2] << 8);
            if (c == 0 || c > 126) return "";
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

// Decode a UE5 FNamePool entry (2-byte FNameEntryHeader + chars + terminator).
static std::string decode_entry(const uint8_t* p, size_t max_len) {
    std::string s = printable_name(p, max_len, false);
    if (s.empty()) s = printable_name(p, max_len, true);
    return s;
}

bool UE5Bridge::scan_image() {
    uint32_t count = _dyld_image_count();
    if (count == 0) return false;
    const mach_header_64* hdr = (const mach_header_64*)_dyld_get_image_header(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return false;
    header_ = (uint64_t)hdr;
    res_.slide = (uint64_t)_dyld_get_image_vmaddr_slide(0);
    const uint8_t* cmds = (const uint8_t*)(hdr + 1);
    uint64_t text_vm = 0, text_sz = 0, ustr_vm = 0, ustr_sz = 0;
    uint64_t link_vm = 0, link_file = 0;
    data_range_count_ = 0;
    for (uint32_t i = 0; i < hdr->ncmds; ++i) {
        const load_command* lc = (const load_command*)cmds;
        if (lc->cmd == LC_SEGMENT_64) {
            const segment_command_64* seg = (const segment_command_64*)lc;
            uint64_t vm = seg->vmaddr + res_.slide;
            if (!strcmp(seg->segname, "__TEXT")) { text_vm = vm; text_sz = seg->vmsize; }
            else if (!strcmp(seg->segname, "__LINKEDIT")) { link_vm = vm; link_file = seg->fileoff; }
            else if (data_range_count_ < 4 &&
                     (!strcmp(seg->segname, "__DATA") ||
                      !strcmp(seg->segname, "__DATA_CONST") ||
                      !strcmp(seg->segname, "__BSS"))) {
                data_ranges_[data_range_count_][0] = vm;
                data_ranges_[data_range_count_][1] = seg->vmsize;
                ++data_range_count_;
            }
            const section_64* sec = (const section_64*)(seg + 1);
            for (uint32_t j = 0; j < seg->nsects; ++j) {
                if (!strcmp(sec[j].sectname, "__ustring")) {
                    ustr_vm = sec[j].addr + res_.slide;
                    ustr_sz = sec[j].size;
                }
            }
        } else if (lc->cmd == LC_FUNCTION_STARTS) {
            const linkedit_data_command* ldc = (const linkedit_data_command*)lc;
            func_starts_ = link_vm ? (link_vm + (ldc->dataoff - link_file))
                                   : (header_ + ldc->dataoff);
            func_starts_count_ = ldc->datasize;
        }
        cmds += lc->cmdsize;
    }
    res_.text_vm = text_vm; res_.text_size = text_sz;
    res_.ustring_vm = ustr_vm; res_.ustring_size = ustr_sz;
    res_.data_vm = data_range_count_ ? data_ranges_[0][0] : 0;
    res_.data_size = data_range_count_ ? data_ranges_[0][1] : 0;
    if (!text_vm || !text_sz || data_range_count_ == 0) return false;
    func_offsets_.clear();
    if (func_starts_ && func_starts_count_ && func_starts_count_ < 16 * 1024 * 1024) {
        uint8_t* buf = (uint8_t*)malloc(func_starts_count_);
        if (buf && read(func_starts_, buf, func_starts_count_)) {
            uint64_t p = 0, addr = text_vm - res_.slide;
            while (p < func_starts_count_) {
                uint64_t v = 0; int sh = 0; uint8_t b;
                do {
                    b = buf[p++];
                    v |= (uint64_t)(b & 0x7f) << sh;
                    sh += 7;
                } while ((b & 0x80) && p < func_starts_count_);
                addr += v;
                func_offsets_.push_back(addr + res_.slide);
            }
        }
        free(buf);
    }
    return true;
}

bool UE5Bridge::discover_fname_pool() {
    std::set<std::string> known(kUE5Names, kUE5Names + kUE5NameCount);
    uint8_t page[4096];
    int best_hits = 0;
    uint64_t best_blocks = 0;
    int best_shift = 16;

    // FNamePool.Blocks is a pointer to contiguous fixed-size (1<<shift) memory
    // blocks. Require blk[1]-blk[0] == blk[2]-blk[1] == (1<<shift) before
    // touching candidate block memory: prunes ~99.9% of false candidates.
    for (int r = 0; r < data_range_count_; ++r) {
        uint64_t base = data_ranges_[r][0], size = data_ranges_[r][1];
        for (uint64_t off = 0; off + sizeof(page) <= size; off += sizeof(page)) {
            if (!read(base + off, page, sizeof(page))) continue;
            for (uint64_t j = 0; j + 24 <= sizeof(page); j += 8) {
                uint64_t cand = ptr_clean(*(uint64_t*)(page + j));
                if (!valid_heap_ptr(cand)) continue;
                uint64_t blk[3];
                if (!read(cand, blk, sizeof(blk))) continue;
                if (!valid_heap_ptr(blk[0]) || !valid_heap_ptr(blk[1]) || !valid_heap_ptr(blk[2])) continue;
                uint64_t delta = blk[1] - blk[0];
                if (delta != blk[2] - blk[1] || delta < (1ULL << 14) || delta > (1ULL << 18)) continue;
                int shift = 0;
                while ((1ULL << shift) < delta) ++shift;
                uint8_t sample[16384];
                if (!read(blk[0], sample, sizeof(sample))) continue;
                int hits = 0;
                // Sequential FName entry walk.
                for (uint32_t pos = 0; pos + 4 < sizeof(sample); ) {
                    uint16_t hdr = (uint16_t)sample[pos] | ((uint16_t)sample[pos + 1] << 8);
                    uint16_t len = hdr & 0x3fff;
                    if (len == 0 || len > 255) break;
                    std::string n = printable_name(sample + pos, sizeof(sample) - pos, false);
                    if (n.empty()) n = printable_name(sample + pos, sizeof(sample) - pos, true);
                    if (n.size() >= 3 && known.count(n)) ++hits;
                    uint32_t adv = 2 + (uint32_t)len * (((hdr >> 14) & 1) ? 2 : 1) + 1;
                    pos += (adv + 1) & ~1U;
                }
                if (hits > best_hits) { best_hits = hits; best_blocks = cand; best_shift = shift; }
                if (best_hits >= 40) break;
            }
            if (best_hits >= 40) break;
        }
        if (best_hits >= 40) break;
    }
    if (best_hits < 8 || !best_blocks) return false;
    block_ptrs_ = best_blocks;
    block_shift_ = best_shift;
    res_.fname_blocks = best_blocks;
    res_.fname_hits = best_hits;

    // Determine FNameEntryId offset unit (1 or 2 bytes) by round-tripping
    // decoded names from the first block against read_fname().
    int score[2] = {0, 0};
    uint8_t sample[16384];
    bool ok = false;
    uint64_t b0 = ptr_clean(read64(block_ptrs_, ok));
    if (ok && valid_heap_ptr(b0) && read(b0, sample, sizeof(sample))) {
        for (uint32_t pos = 0; pos + 4 < sizeof(sample); ) {
            uint16_t hdr = (uint16_t)sample[pos] | ((uint16_t)sample[pos + 1] << 8);
            uint16_t len = hdr & 0x3fff;
            if (len == 0 || len > 255) break;
            std::string n = decode_entry(sample + pos, sizeof(sample) - pos);
            if (n.size() >= 3 && known.count(n) && (pos % 2 == 0)) {
                if (read_fname(pos, 1) == n) ++score[0];
                if (read_fname(pos / 2, 2) == n) ++score[1];
            }
            uint32_t adv = 2 + (uint32_t)len * (((hdr >> 14) & 1) ? 2 : 1) + 1;
            pos += (adv + 1) & ~1U;
        }
    }
    fname_unit_ = (score[0] > score[1]) ? 1 : 2;
    (void)best_shift;
    return true;
}

std::string UE5Bridge::read_fname(uint32_t index, int unit) const {
    if (!block_ptrs_ || index > 2000000) return "";
    int u = unit > 0 ? unit : fname_unit_;
    uint64_t block_idx = (uint64_t)index >> block_shift_;
    uint64_t in_block = (uint64_t)index & ((1ULL << block_shift_) - 1);
    bool ok = false;
    uint64_t bp = ptr_clean(read64(block_ptrs_ + block_idx * 8, ok));
    if (!ok || !valid_heap_ptr(bp)) return "";
    uint8_t buf[512];
    if (!read(bp + in_block * (uint64_t)u, buf, sizeof(buf))) return "";
    return decode_entry(buf, sizeof(buf));
}

uint32_t UE5Bridge::object_fname_idx(uint64_t item_addr) const {
    if (!item_addr || res_.name_off < 0) return 0;
    bool ok = false;
    return read32(item_addr + (uint64_t)res_.name_off, ok);
}

uintptr_t UE5Bridge::object_of_item(uint64_t item_addr) const {
    if (!item_addr || res_.item_obj_off < 0) return 0;
    bool ok = false;
    return (uintptr_t)ptr_clean(read64(item_addr + (uint64_t)res_.item_obj_off, ok));
}

uintptr_t UE5Bridge::class_of_object(uintptr_t uobject) const {
    if (!uobject || res_.uobject_class_off < 0) return 0;
    bool ok = false;
    return (uintptr_t)ptr_clean(read64(uobject + (uint64_t)res_.uobject_class_off, ok));
}

bool UE5Bridge::discover_object_array() {
    std::set<std::string> known(kUE5Names, kUE5Names + kUE5NameCount);
    uint8_t page[4096];
    int best_score = 0;
    uint64_t best_vm = 0;
    int best_num = 0, best_max = 0, best_stride = 32, best_item = 0, best_name = 0, best_outer = 0;
    int best_per = 0;

    for (int r = 0; r < data_range_count_; ++r) {
        uint64_t base = data_ranges_[r][0], size = data_ranges_[r][1];
        for (uint64_t off = 0; off + sizeof(page) <= size; off += sizeof(page)) {
            if (!read(base + off, page, sizeof(page))) continue;
            for (uint64_t j = 0; j + 24 <= sizeof(page); j += 4) {
                int32_t n = *(int32_t*)(page + j);
                int32_t mx = *(int32_t*)(page + j + 4);
                if (n < 1000 || mx < n || mx > 10000000) continue;
                int32_t nc = *(int32_t*)(page + j + 8);
                int32_t mc = *(int32_t*)(page + j + 12);
                if (nc < 1 || nc > 4096 || mc < nc || mc > 4096) continue;
                int per = (mx + nc - 1) / nc;
                if (per < 0x1000 || per > 0x100000) continue;
                bool ok = false;
                uint64_t chunks = ptr_clean(read64(base + off + j + 16, ok));
                if (!ok || !valid_heap_ptr(chunks)) continue;
                uint64_t first = ptr_clean(read64(chunks, ok));
                if (!ok || !valid_heap_ptr(first)) continue;
                // Determine FUObjectItem stride by checking consecutive Object pointers.
                int stride = 0;
                uint8_t items[4 * 48];
                if (!read(first, items, sizeof(items))) continue;
                for (int s : {24, 32, 40, 48}) {
                    int good = 0;
                    for (int k = 0; k < 4; ++k) {
                        uint64_t obj = ptr_clean(*(uint64_t*)(items + k * s));
                        if (!valid_heap_ptr(obj)) continue;
                        uint64_t vt = ptr_clean(read64(obj, ok));
                        if (ok && valid_code_ptr(vt)) ++good;
                    }
                    if (good >= 3) { stride = s; break; }
                }
                if (!stride) continue;
                int score = 10 + std::min(n, 50000) / 5000;
                int name_off = 0, outer_off = 0, name_hits = 0, outer_hits = 0;
                for (int no = 8; no <= 0x20; no += 4) {
                    int hits = 0;
                    for (int k = 0; k < 12; ++k) {
                        uint32_t idx = *(uint32_t*)(items + k * stride + no);
                        if (idx == 0 || idx > 2000000) continue;
                        std::string nm = read_fname(idx);
                        if (nm.size() >= 3 && known.count(nm)) ++hits;
                    }
                    if (hits > name_hits) { name_hits = hits; name_off = no; }
                }
                for (int oo = 8; oo <= 0x28; oo += 8) {
                    int hits = 0;
                    for (int k = 0; k < 12; ++k) {
                        if (oo == name_off) continue;
                        uint64_t o = ptr_clean(*(uint64_t*)(items + k * stride + oo));
                        if (!valid_heap_ptr(o)) continue;
                        uint64_t vt = ptr_clean(read64(o, ok));
                        if (ok && valid_code_ptr(vt)) ++hits;
                    }
                    if (hits > outer_hits) { outer_hits = hits; outer_off = oo; }
                }
                score += name_hits * 3 + outer_hits;
                if (score > best_score) {
                    best_score = score; best_vm = base + off + j;
                    best_num = n; best_max = mx; best_stride = stride;
                    best_item = 0; best_name = name_off; best_outer = outer_off;
                    best_per = per;
                }
            }
        }
    }
    if (best_score < 18 || !best_vm || best_name == 0) return false;
    obj_array_vm_ = best_vm;
    chunks_ptr_ = best_vm + 16;
    per_chunk_ = best_per;
    obj_stride_ = best_stride;
    res_.obj_array = best_vm;
    res_.obj_count = best_num;
    res_.obj_max = best_max;
    res_.obj_stride = best_stride;
    res_.item_obj_off = best_item;
    res_.name_off = best_name;
    res_.outer_off = best_outer;
    res_.obj_score = best_score;
    return true;
}

bool UE5Bridge::discover_ustruct() {
    // Build a UObject pointer -> FName map for the first portion of the object
    // array so reflection offsets can be validated against concrete names.
    ptr_name_.clear();
    uint64_t obj_class = 0, actor_class = 0, class_class = 0;
    const int limit = std::min(res_.obj_count, 60000);
    bool ok = false;
    uint64_t chunks = ptr_clean(read64(chunks_ptr_, ok));
    if (!ok || !valid_heap_ptr(chunks)) return false;
    uint8_t chunk_buf[8192]; // 256 items at stride 32
    const int items_per_read = (int)(sizeof(chunk_buf) / (size_t)obj_stride_);
    for (int i = 0; i < limit; i += items_per_read) {
        int chunk_idx = i / per_chunk_;
        int in_chunk = i % per_chunk_;
        uint64_t base = ptr_clean(read64(chunks + (uint64_t)chunk_idx * 8, ok));
        if (!ok || !valid_heap_ptr(base)) continue;
        int count = std::min(items_per_read, limit - i);
        if (!read(base + (uint64_t)in_chunk * (size_t)obj_stride_, chunk_buf,
                  (size_t)count * (size_t)obj_stride_)) continue;
        for (int k = 0; k < count; ++k) {
            uint64_t item = (uint64_t)chunk_buf + (uint64_t)k * (size_t)obj_stride_;
            (void)item;
            uint32_t idx = *(uint32_t*)(chunk_buf + k * obj_stride_ + res_.name_off);
            if (idx == 0 || idx > 2000000) continue;
            std::string nm = read_fname(idx);
            if (nm.empty() || nm.size() > 128) continue;
            uint64_t obj = ptr_clean(*(uint64_t*)(chunk_buf + k * obj_stride_ + res_.item_obj_off));
            if (!valid_heap_ptr(obj)) continue;
            ptr_name_[obj] = nm;
            if (nm == "Object" && !obj_class) obj_class = obj;
            else if (nm == "Actor" && !actor_class) actor_class = obj;
            else if (nm == "Class" && !class_class) class_class = obj;
            if (obj_class && actor_class && class_class) break;
        }
        if (obj_class && actor_class && class_class) break;
    }
    if (!obj_class || !actor_class) return false;

    // UObject.ClassPrivate: for the UClass "Actor" object this points to UClass "Class".
    for (int off = 8; off <= 0x30; off += 8) {
        bool ok2 = false;
        uint64_t p = ptr_clean(read64(actor_class + off, ok2));
        if (ok2 && ptr_name_.count(p) && ptr_name_[p] == "Class") {
            res_.uobject_class_off = off;
            break;
        }
    }
    if (res_.uobject_class_off < 0) return false;

    // UStruct.SuperStruct: UClass "Actor" -> UClass "Object".
    for (int off = 0x20; off <= 0x180; off += 8) {
        bool ok2 = false;
        uint64_t p = ptr_clean(read64(actor_class + off, ok2));
        if (ok2 && p == obj_class) { res_.ustruct_super = off; break; }
    }
    if (res_.ustruct_super < 0) return false;

    // UStruct.Children: first UField/UFunction in AActor's function chain.
    for (int off = 0x20; off <= 0x180; off += 8) {
        if (off == res_.ustruct_super) continue;
        bool ok2 = false;
        uint64_t child = ptr_clean(read64(actor_class + off, ok2));
        if (!ok2 || !ptr_name_.count(child) || child == obj_class) continue;
        const std::string& nm = ptr_name_[child];
        if (nm.size() < 3 || nm == "Object" || nm == "Actor" || nm == "Class") continue;
        // UField.Next: from this child, find a pointer to another named UField.
        for (int noff = 0x10; noff <= 0x60; noff += 8) {
            bool ok3 = false;
            uint64_t nxt = ptr_clean(read64(child + noff, ok3));
            if (ok3 && ptr_name_.count(nxt) && nxt != child && ptr_name_[nxt].size() >= 3) {
                res_.ustruct_children = off;
                res_.ufield_next = noff;
                break;
            }
        }
        if (res_.ustruct_children >= 0) break;
    }
    if (res_.ustruct_children < 0 || res_.ufield_next < 0) return false;

    // UObject/FName field offset on the child UFunction object.
    bool ok2 = false;
    uint64_t child = ptr_clean(read64(actor_class + res_.ustruct_children, ok2));
    if (ok2 && ptr_name_.count(child)) {
        for (int off = 0x08; off <= 0x48; off += 4) {
            uint32_t idx = read32(child + off, ok2);
            if (ok2 && idx > 0 && idx <= 2000000 && read_fname(idx) == ptr_name_[child]) {
                res_.ufield_name = off;
                break;
            }
        }
    }

    // FProperty.Offset_Internal: probe UClass "Object"'s property chain. Every
    // UFunction child has an offset of 0; the first non-function child with a
    // plausible 0 < offset < 0x10000 is an FProperty, so vote across the chain
    // and keep the median candidate. Failures only disable get_prop/set_prop.
    prop_off_ = -1;
    uint64_t pchild = ptr_clean(read64(obj_class + (uint64_t)res_.ustruct_children, ok2));
    static int votes[64];
    int nvotes = 0;
    for (int step = 0; step < 256 && pchild && valid_heap_ptr(pchild) && nvotes < 64; ++step) {
        bool is_fn = false;
        for (int off = 0x08; off <= 0x48; off += 4) {
            uint32_t idx = read32(pchild + off, ok2);
            if (ok2 && idx > 0 && idx <= 2000000 && read_fname(idx) == ptr_name_[pchild]) is_fn = true;
        }
        if (!is_fn) {
            for (int off = 0x40; off <= 0x80; off += 4) {
                int32_t v = 0;
                if (read(pchild + off, &v, sizeof(v)) && v > 0 && v < 0x10000 &&
                    (v & 3) == 0) {
                    votes[nvotes++] = v;
                    break;
                }
            }
        }
        pchild = ptr_clean(read64(pchild + (uint64_t)res_.ufield_next, ok2));
    }
    if (nvotes > 0) {
        // Median vote (simple sort; n <= 64)
        for (int i = 1; i < nvotes; ++i) {
            int v = votes[i];
            int j = i - 1;
            while (j >= 0 && votes[j] > v) { votes[j + 1] = votes[j]; --j; }
            votes[j + 1] = v;
        }
        prop_off_ = votes[nvotes / 2];
    }
    return res_.ufield_name >= 0;
}

bool UE5Bridge::discover_process_event() {
    // Find UTF-16 "FindFunctionChecked" in __ustring, then ADRP+ADD xrefs in
    // __text and vote on the vtable offset used for ProcessEvent calls.
    const char16_t needle[] = u"FindFunctionChecked";
    const size_t nlen = sizeof(needle);
    const size_t chunk = 4 * 1024 * 1024;
    std::vector<uint64_t> targets;
    uint8_t* us = (uint8_t*)malloc(chunk);
    if (!us) return false;
    for (uint64_t off = 0; off + 2 <= res_.ustring_size; off += chunk - 2) {
        size_t n = (size_t)std::min((uint64_t)chunk, res_.ustring_size - off);
        if (!read(res_.ustring_vm + off, us, n)) continue;
        for (size_t i = 0; i + nlen <= n; i += 2) {
            if (memcmp(us + i, needle, nlen) == 0) targets.push_back(res_.ustring_vm + off + i);
        }
    }
    free(us);
    if (targets.empty()) return false;

    std::vector<uint64_t> xrefs;
    uint8_t* tx = (uint8_t*)malloc(chunk);
    if (!tx) return false;
    for (uint64_t off = 0; off + 8 <= res_.text_size; off += chunk - 8) {
        size_t n = (size_t)std::min((uint64_t)chunk, res_.text_size - off);
        if (!read(res_.text_vm + off, tx, n)) continue;
        for (size_t p = 0; p + 8 <= n; p += 4) {
            uint32_t w = *(uint32_t*)(tx + p);
            if ((w & 0x9f000000U) != 0x90000000U) continue;
            int64_t immlo = (w >> 29) & 3, imm21 = (w >> 5) & 0x7ffff;
            int64_t imm = (imm21 << 2) | immlo;
            if (imm & (1LL << 20)) imm -= (1LL << 21);
            uint64_t pc = res_.text_vm + off + p;
            uint64_t page = (pc & ~0xfffULL) + (imm << 12);
            uint32_t w2 = *(uint32_t*)(tx + p + 4);
            if ((w2 & 0xffc00000U) != 0x91000000U) continue;
            uint64_t t = page + ((w2 >> 10) & 0xfff);
            for (uint64_t target : targets) {
                if (t == target || t == target + 2) { xrefs.push_back(pc); break; }
            }
        }
    }
    free(tx);
    if (xrefs.empty()) return false;

    std::vector<int> vote(0x1000, 0);
    int total = 0;
    for (uint64_t xr : xrefs) {
        auto it = std::upper_bound(func_offsets_.begin(), func_offsets_.end(), xr);
        uint64_t fn_start = (it == func_offsets_.begin()) ? 0 : *(it - 1);
        uint64_t fn_end = (it == func_offsets_.end()) ? (res_.text_vm + res_.text_size) : *it;
        if (!fn_start || fn_end <= fn_start || fn_end - fn_start > 0x4000ULL) continue;
        size_t sz = (size_t)(fn_end - fn_start);
        uint8_t* fn = (uint8_t*)malloc(sz);
        if (!fn || !read(fn_start, fn, sz)) { free(fn); continue; }
        uint64_t last_ldr[8] = {0}; int ldr_n = 0;
        for (size_t p = 0; p + 4 <= sz; p += 4) {
            uint32_t w = *(uint32_t*)(fn + p);
            if ((w & 0xffc00000U) == 0xf9400000U) { // LDR Xt, [Xn, #uimm12*8]
                uint64_t off = ((w >> 10) & 0xfffULL) * 8;
                if (off >= 0x40 && off < 0x1000) last_ldr[ldr_n++ % 8] = off;
            } else if ((w & 0xfc000000U) == 0x94000000U) { // BL
                for (int k = 0; k < ldr_n; ++k) {
                    uint64_t off = last_ldr[k];
                    if (off) { vote[off / 8]++; total++; }
                }
                ldr_n = 0;
            }
        }
        free(fn);
    }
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
    if (probed_) return res_;
    // PERF: the full probe (image scan + PE voting + FName discovery +
    // object-array scoring) is seconds of CPU on the game binary. It used to
    // run lazily on whichever thread first called probe() — for the menu's
    // 2 s tick that was the main thread until it was moved off. Now the first
    // probe is dispatched to the background once and every main-thread caller
    // just gets the "not ready yet" snapshot instead of blocking.
    if (probing_.exchange(true)) return res_; // already in flight
    std::thread([this]() {
        reprobe();
        probing_ = false;
    }).detach();
    return res_; // NOT READY until the background probe lands
}

UE5ProbeResult UE5Bridge::reprobe() {
    res_ = UE5ProbeResult();
    res_.probed = true;
    ptr_name_.clear();
    obj_cache_.clear();
    obj_cache_at_.clear();

    res_.image_ok = scan_image();
    // Run each stage independently so the report shows what *did* match.
    if (res_.image_ok) {
        res_.pe_ok = discover_process_event();
        res_.fname_ok = discover_fname_pool();
        res_.fname_unit = fname_unit_;
        res_.obj_ok = discover_object_array();
        res_.ustruct_ok = discover_ustruct();
    }
    res_.ready = res_.image_ok && res_.pe_ok && res_.fname_ok && res_.obj_ok && res_.ustruct_ok;

    char buf[640];
    snprintf(buf, sizeof(buf),
             "UE5: %s | PE=%d(%d/%d) FName=%d Obj=%d/%d(score %d) UStruct=%d/%d/%d/%d",
             res_.ready ? "READY" : "NOT READY", res_.pe_slot, res_.pe_votes, res_.pe_total,
             res_.fname_hits, res_.obj_count, res_.obj_max, res_.obj_score,
             res_.ustruct_super, res_.ustruct_children, res_.ufield_next, res_.ufield_name);
    res_.summary = buf;

    char det[1200];
    snprintf(det, sizeof(det),
             "image=%d slide=0x%llx text=0x%llx+0x%llx ustr=0x%llx+0x%llx\n"
             "PE: %s slot=%d votes=%d/%d\n"
             "FName: %s blocks=0x%llx hits=%d unit=%d\n"
             "GUObject: %s ptr=0x%llx n=%d max=%d stride=%d off(obj/name/outer)=%d/%d/%d score=%d\n"
             "UStruct: %s super=%d children=%d next=%d fname=%d uobj.class=%d\n"
             "(source: D:\\IPA\\extracted\\tftmod.dylib reverse-engineered; TFT binary has no exported UE5 symbols)",
             (int)res_.image_ok, (unsigned long long)res_.slide,
             (unsigned long long)res_.text_vm, (unsigned long long)res_.text_size,
             (unsigned long long)res_.ustring_vm, (unsigned long long)res_.ustring_size,
             res_.pe_ok ? "ok" : "MISS", res_.pe_slot, res_.pe_votes, res_.pe_total,
             res_.fname_ok ? "ok" : "MISS", (unsigned long long)res_.fname_blocks, res_.fname_hits, res_.fname_unit,
             res_.obj_ok ? "ok" : "MISS", (unsigned long long)res_.obj_array,
             res_.obj_count, res_.obj_max, res_.obj_stride,
             res_.item_obj_off, res_.name_off, res_.outer_off, res_.obj_score,
             res_.ustruct_ok ? "ok" : "MISS",
             res_.ustruct_super, res_.ustruct_children, res_.ufield_next, res_.ufield_name, res_.uobject_class_off);
    res_.detail = det;
    return res_;
}

uintptr_t UE5Bridge::vtable_slot(uintptr_t uobject) const {
    if (!uobject || pe_slot_byte_ == 0) return 0;
    bool ok = false;
    uint64_t vt = ptr_clean(read64(uobject, ok));
    if (!ok) return 0;
    uint64_t fn = ptr_clean(read64(vt + pe_slot_byte_, ok));
    return (ok && valid_code_ptr(fn)) ? (uintptr_t)fn : 0;
}

uintptr_t UE5Bridge::find_object(const char* class_name) {
    if (!res_.ready || !obj_array_vm_) return 0;
    const double now = monotonic_now();
    auto cit = obj_cache_.find(class_name);
    if (cit != obj_cache_.end() && cit->second != 0 &&
        now - obj_cache_at_[class_name] < 10.0) {
        return (uintptr_t)cit->second;
    }
    bool ok = false;
    uint64_t chunks = ptr_clean(read64(chunks_ptr_, ok));
    if (!ok || !valid_heap_ptr(chunks)) return 0;
    const int limit = std::min(res_.obj_count, 120000);
    uint8_t chunk_buf[8192];
    const int items_per_read = (int)(sizeof(chunk_buf) / (size_t)obj_stride_);
    for (int i = 0; i < limit; i += items_per_read) {
        int chunk_idx = i / per_chunk_;
        int in_chunk = i % per_chunk_;
        uint64_t base = ptr_clean(read64(chunks + (uint64_t)chunk_idx * 8, ok));
        if (!ok || !valid_heap_ptr(base)) continue;
        int count = std::min(items_per_read, limit - i);
        if (!read(base + (uint64_t)in_chunk * (size_t)obj_stride_, chunk_buf,
                  (size_t)count * (size_t)obj_stride_)) continue;
        for (int k = 0; k < count; ++k) {
            uint32_t idx = *(uint32_t*)(chunk_buf + k * obj_stride_ + res_.name_off);
            if (idx == 0 || idx > 2000000) continue;
            if (read_fname(idx) != class_name) continue;
            uint64_t obj = ptr_clean(*(uint64_t*)(chunk_buf + k * obj_stride_ + res_.item_obj_off));
            if (valid_heap_ptr(obj)) {
                obj_cache_[class_name] = obj;
                obj_cache_at_[class_name] = now;
                return (uintptr_t)obj;
            }
        }
    }
    obj_cache_[class_name] = 0;
    obj_cache_at_[class_name] = now;
    return 0;
}

uintptr_t UE5Bridge::find_function(uintptr_t uobject, const char* fn_name) {
    if (!uobject || !res_.ready || res_.ustruct_super < 0 ||
        res_.ustruct_children < 0 || res_.ufield_next < 0 || res_.ufield_name < 0) return 0;
    bool ok = false;
    uint64_t cls = class_of_object(uobject);
    for (int depth = 0; depth < 32 && cls && valid_heap_ptr(cls); ++depth) {
        uint64_t child = ptr_clean(read64(cls + (uint64_t)res_.ustruct_children, ok));
        for (int step = 0; step < 4096 && child && valid_heap_ptr(child); ++step) {
            uint32_t idx = read32(child + (uint64_t)res_.ufield_name, ok);
            if (ok && idx > 0 && idx <= 2000000 && read_fname(idx) == fn_name) {
                return (uintptr_t)child;
            }
            child = ptr_clean(read64(child + (uint64_t)res_.ufield_next, ok));
        }
        cls = ptr_clean(read64(cls + (uint64_t)res_.ustruct_super, ok));
    }
    return 0;
}

bool UE5Bridge::call_function(uintptr_t uobject, const char* fn_name, int int_arg) {
    uint64_t pe = vtable_slot(uobject);
    if (!pe) return false;
    uintptr_t fn = find_function(uobject, fn_name);
    if (!fn || !valid_heap_ptr(fn)) return false;
    // ParamsSize of every Server_* RPC used here is <= 32 bytes; a 256-byte
    // zeroed buffer prevents any out-of-bounds read by the game's pe call.
    uint8_t params[256];
    memset(params, 0, sizeof(params));
    *(int32_t*)params = int_arg;
    typedef void (*PEFn)(uintptr_t, uintptr_t, void*, void*);
    ((PEFn)pe)(uobject, fn, params, nullptr);
    return true;
}

uintptr_t UE5Bridge::pe_address(uintptr_t uobject) const { return vtable_slot(uobject); }

bool UE5Bridge::invoke(uintptr_t uobject, const char* fn_name, void* params, uint32_t size) {
    if (!uobject || size > 256) return false;
    uint64_t pe = vtable_slot(uobject);
    if (!pe) return false;
    uintptr_t fn = find_function(uobject, fn_name);
    if (!fn || !valid_heap_ptr(fn)) return false;
    typedef void (*PEFn)(uintptr_t, uintptr_t, void*, void*);
    ((PEFn)pe)(uobject, fn, params, nullptr);
    return true;
}

bool UE5Bridge::find_property(uintptr_t uobject, const char* prop_name, int& out_offset) const {
    out_offset = -1;
    if (!uobject || prop_off_ < 0 || res_.ustruct_children < 0 || res_.ufield_next < 0 ||
        res_.ufield_name < 0) return false;
    bool ok = false;
    uint64_t cls = class_of_object(uobject);
    for (int depth = 0; depth < 32 && cls && valid_heap_ptr(cls); ++depth) {
        uint64_t child = ptr_clean(read64(cls + (uint64_t)res_.ustruct_children, ok));
        for (int step = 0; step < 4096 && child && valid_heap_ptr(child); ++step) {
            uint32_t idx = read32(child + (uint64_t)res_.ufield_name, ok);
            if (ok && idx > 0 && idx <= 2000000 && read_fname(idx) == prop_name) {
                int32_t off = 0;
                if (read(child + (uint64_t)prop_off_, &off, sizeof(off)) && off >= 0 && off < 0x40000) {
                    out_offset = off;
                    return true;
                }
                return false;
            }
            child = ptr_clean(read64(child + (uint64_t)res_.ufield_next, ok));
        }
        cls = ptr_clean(read64(cls + (uint64_t)res_.ustruct_super, ok));
    }
    return false;
}

bool UE5Bridge::get_prop(uintptr_t uobject, const char* prop_name, void* out, uint32_t size) {
    int off = -1;
    if (!find_property(uobject, prop_name, off)) return false;
    if (!out || size == 0 || size > 64) return false;
    memset(out, 0, size);
    return read(uobject + (uint64_t)off, out, size);
}

bool UE5Bridge::set_prop(uintptr_t uobject, const char* prop_name, const void* in, uint32_t size) {
    int off = -1;
    if (!find_property(uobject, prop_name, off)) return false;
    if (!in || size == 0 || size > 64) return false;
    return vm_write(mach_task_self(), (vm_address_t)(uobject + (uint64_t)off),
                    (vm_offset_t)in, (mach_msg_type_number_t)size) == KERN_SUCCESS;
}

} // namespace alune
