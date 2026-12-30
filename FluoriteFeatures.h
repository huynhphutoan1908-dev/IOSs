// FluoriteFeatures.h
// Complete static reconstruction of libFluorite.dylib (Mach-O arm64, image_base=0x0)
// Evidence binary: C:\Users\huynh\zword\samples\_scratch\libFluorite.dylib
// All RVAs below are static evidence from that dylib (RVA == VA == file offset).
//
// Contents (mapped to the 5 requested items):
//   (1) Decoded string literals + [blob_rva -> decoded_string] table + clean decoders
//   (2) IL2CPP/engine symbols, hook sites, dispatch sites, role of each function
//   (3) g_6031a0 origin/init (+0x08..+0x90 and beyond) + neighbors 0x6031a8..0x6031b8, 0x5fd2e8
//   (4) Clean Vec2/Vec3/Vec4 AAPCS64 types + core logic reconstructions
//       (no dedicated camera/physics/character-attribute adjuster was found in the
//        static binary; only camera/projection helpers exist: 0x3834fc screen metrics,
//        slot_40 main camera, slot_48 world-to-viewport, 0x314d84 world->screen Vec2 helper)
//   (5) Static-only evidence with [INFERRED] / [RUNTIME] boundaries marked

#pragma once

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

// -----------------------------------------------------------------------------
// 1. ARM64 AAPCS64 homogeneous floating-point aggregate types
//    Vec2 -> s0..s1, Vec3 -> s0..s2, Vec4/Quat -> s0..s3
//    (The original dylib passes Vec3/Vec4 in s0..s2 / s0..s3, never via memory.)
// -----------------------------------------------------------------------------
typedef struct FluoriteVec2 {
    float x;
    float y;
} FluoriteVec2;

typedef struct FluoriteVec3 {
    float x;
    float y;
    float z;
} FluoriteVec3;

typedef struct FluoriteVec4 {
    float x;
    float y;
    float z;
    float w;
} FluoriteVec4;

typedef FluoriteVec4 FluoriteQuat;

// -----------------------------------------------------------------------------
// 2. Runtime table g_6031a0 (0x100 bytes)
//    Origin/init chain (static evidence):
//      - RVA 0x319ba0 (mod_init entry #12 at 0x584290[12]): allocates 0x100 bytes with
//        operator new (0x319bb8), zeroes all 0x100 bytes (0x319bc0..0x319bdc),
//        stores the pointer to g_6031a0 (0x6031a0) at 0x319be4.
//      - RVA 0x310c18(g_6031a0): binds each slot and writes them at the static writer
//        RVAs noted per field. Dynamic slots are resolved via fluorite_resolve_unity_rva
//        (0x3146cc) from runtime-decrypted offset payload values [RUNTIME]; four slots
//        are direct static ADR targets: +0x20=0x318b7c, +0x28=0x318ea8,
//        +0x50=0x319124, +0x58=0x319380 (written at 0x3126dc..0x3126e8 and
//        0x312c0c..0x312c1c). Called from -[_V8h5zVc drawInMTKView:] at 0x3773bc.
//      - RVA 0x313148 writes rt->enabled = 1 once binding succeeds.
//    No static direct writes were found to +0x08..+0x90 other than inside 0x310c18
//    through its passed x0 table pointer (the table is zero-initialised in 0x319ba0).
//    The only static store to g_6031a0 itself is 0x319be4 in 0x319ba0.
// -----------------------------------------------------------------------------
typedef struct FluoriteRuntimeTable {
    uint8_t  enabled;            // +0x00: set to 1 at 0x313148 (strb w8,[x19]); 0 until init completes
    uint8_t  _pad01[7];          // +0x01..+0x07
    void    *slot_08;            // +0x08: [INFERRED] int32_t/int64_t (*state_or_health)(uint64_t obj)
                                 //        writer 0x311098; called 0x31d984, 0x31d9a8, 0x31ca68, 0x31ddcc
    void    *slot_10;            // +0x10: [INFERRED] uint64_t (*pre_validate)(uint64_t obj)
                                 //        writer 0x3144c8 (stur [x9,#-8] after x9+=0x18); used 0x319bf8
    void    *slot_18;            // +0x18: [INFERRED] uint64_t (*get_game_context)(void/ctx)
                                 //        writer 0x3144c4; called 0x377258, 0x3631e0, 0x31dda4
    void    *slot_20;            // +0x20: [INFERRED] uint64_t (*get_local_player_root)(uint64_t obj)
                                 //        writer 0x3126e4 static adr x9,#0x318b7c; used 0x319bf8, 0x31dda4, 0x3631d4
    void    *slot_28;            // +0x28: [INFERRED] uint64_t (*get_transform_alt)(uint64_t obj)
                                 //        writer 0x3126e4 static adr x9,#0x318ea8; used 0x315e8c
    void    *slot_30;            // +0x30: [INFERRED] FluoriteVec3 (*get_position)(uint64_t transform)
                                 //        writer 0x312fd8; called 0x315ac8/0x315e8c, 0x316374, 0x33313c (rotation), 0x3633c8
    void    *slot_38;            // +0x38: [INFERRED] uint64_t (*get_transform)(uint64_t obj)
                                 //        writer 0x314154; called 0x3319bc and 0x33275c (slot loaded 0x332d70),
                                 //        0x315ac8, 0x31ca68, 0x36321c, 0x363370, 0x3633e4
    void    *slot_40;            // +0x40: [INFERRED] uint64_t (*get_main_camera)(void)
                                 //        writer 0x313cd8; loaded 0x314e60/0x3150d4/0x3154bc; called 0x31554c, 0x363208
    void    *slot_48;            // +0x48: [INFERRED] FluoriteVec3 (*world_to_viewport)(uint64_t cam, FluoriteVec3 pos)
                                 //        writer 0x312df8; called 0x314ed0, 0x3153a4 / 0x3153f4
    void    *slot_50;            // +0x50: uint32_t (*is_visible)(uint64_t obj)
                                 //        writer 0x312c1c static 0x319124 (decodes "IsVisible" from blob 0x47612a)
    void    *slot_58;            // +0x58: [INFERRED] uint32_t (*state_check)(uint64_t obj) (teammate/dead)
                                 //        writer 0x312c1c static 0x319380; called 0x31dbc0, 0x3633a0
    void    *slot_60;            // +0x60: [INFERRED] uint32_t (*is_valid_target)(uint64_t obj)
                                 //        writer 0x313dc0; called 0x31dad8, 0x36343c
    void    *slot_68;            // +0x68: [INFERRED] uint32_t (*is_alive)(uint64_t obj)
                                 //        writer 0x312438; called 0x363388
    void    *slot_70;            // +0x70: [INFERRED] entity/rotation helper, writer 0x313bd0
    void    *slot_78;            // +0x78: [INFERRED] void (*set_rotation)(uint64_t local_player, FluoriteQuat q, uint32_t flag)
                                 //        writer 0x314300; loaded 0x331cb0/0x3322a8/0x332a1c/0x332cec; called 0x332e44 with x0=local_player, w1=1, quat in s0..s3
    void    *slot_80;            // +0x80: [INFERRED] entity/rotation helper, writer 0x311f48
    void    *slot_88;            // +0x88: [INFERRED] rotation/aim helper, writer 0x310de0 (no direct caller verified)
    void    *slot_90;            // +0x90: [INFERRED] const char* (*get_player_name)(uint64_t obj), writer 0x313a44
    uint64_t bone_slot_98;       // +0x98: [INFERRED] skeleton bone id/transform key, writer 0x312554, used 0x361588
    uint64_t bone_slot_a0;       // +0xa0: [INFERRED] skeleton bone id/transform key, writer 0x3134d8, used 0x3615a4
    uint64_t slot_a8;            // +0xa8: [INFERRED] reserved/unused (no writer/caller verified)
    uint64_t bone_slot_b0;       // +0xb0: [INFERRED] skeleton bone id/transform key, writer 0x3138bc, used 0x361534
    uint64_t bone_slot_b8;       // +0xb8: [INFERRED] skeleton bone id/transform key, writer 0x311514
    uint64_t bone_slot_c0;       // +0xc0: [INFERRED] skeleton bone id/transform key, writer 0x313630, used 0x361550
    uint64_t bone_slot_c8;       // +0xc8: [INFERRED] skeleton bone id/transform key, writer 0x314070, used 0x36156c
    uint64_t bone_slot_d0;       // +0xd0: [INFERRED] skeleton bone id/transform key, writer 0x312cd0
    uint64_t bone_slot_d8;       // +0xd8: [INFERRED] skeleton bone id/transform key, writer 0x3133d0, used 0x35f378
    uint64_t bone_slot_e0;       // +0xe0: [INFERRED] skeleton bone id/transform key, writer 0x311d58, used 0x35f394
    uint64_t bone_slot_e8;       // +0xe8: [INFERRED] skeleton bone id/transform key, writer 0x311bb8, used 0x35f3c0
    void    *slot_f0;            // +0xf0: [INFERRED] rotation/aim helper, writer 0x31201c
    void    *slot_f8;            // +0xf8: [INFERRED] rotation/aim helper, writer 0x310ef4
} FluoriteRuntimeTable;          // sizeof == 0x100

// -----------------------------------------------------------------------------
// 3. Neighbouring globals and state structs
// -----------------------------------------------------------------------------
// g_6031a8 (uint32_t): atomic visible/render counter [INFERRED exact role].
//   Cleared with stlr wzr at 0x36318c (overlay entry) and 0x377228 (drawInMTKView);
//   read with ldar at 0x362ff0 / 0x3630c0 (compared < 1); incremented with
//   ldaxr/add #1/stlxr at 0x363674..0x363680 (overlay draw path).
// g_6031ac (uint8_t): UI/overlay-active flag; read at 0x2e8d7c / 0x36a4f4,
//   written (strb) inside 0x2dbe14, 0x2e8b80, 0x2e8c6c.
// g_6031b0 (ImFont*): active ImGui font pointer; lazy-init function at 0x375ff0
//   stores result at 0x376024; read at 0x363b44; fallback init 0x38f304.
// g_6031b8 (ImGuiContext* / GImGui): stored at 0x380568; read at 0x37de24 (and
//   ~300 ImGui-side reads from 0x37c9a8 onward).
//
// 0x5fd2e8: 0x20-byte aimbot target tracking state written inside
//   fluorite_rotation_solve at 0x331a84..0x331a9c (branch A) and
//   0x332ae8..0x332af8 (branch B). Same 0x20-byte layout from both bases:
//   Branch A (base 0x5fd2e8): stp s0,s1,[x8] (+0x00/+0x04);
//             ldr s0,[sp,#0x1ec]; str s0,[x8,#8] (+0x08);
//             str wzr,[x8,#0xc]; str xzr,[x8,#0x10]; str d0,[x8,#0x18].
//   Branch B (base 0x5fd2e8 at 0x332ae8): stp s0,s1,[x8]; str s0,[x8,#8];
//             str d0,[x8,#0x18] (does not re-clear +0x0c/+0x10).
//   Overlapping write at 0x332a9c uses base 0x5fd2f0: str s0,[x8] (=0x5fd2f0);
//             str wzr,[x8,#4] (=0x5fd2f4); str xzr,[x8,#8] (=0x5fd2f8);
//             str d1,[x8,#0x10] (=0x5fd300) — identical bytes to branch A.
//   The d0/d1 value comes from CFAbsoluteTimeGetCurrent (import stub 0x3ba430,
//   called at 0x332990 / 0x3329a8, stored to [sp,#0x1b0]).
typedef struct FluoriteTargetTrack {
    float    pos_x;        // +0x00  (0x5fd2e8)  [INFERRED component order]
    float    pos_y;        // +0x04  (0x5fd2ec)  [INFERRED component order]
    float    pos_z;        // +0x08  (0x5fd2f0)  [INFERRED component order]
    uint32_t zero_0c;      // +0x0c  (cleared 0x331a94 / via 0x5fd2f4 at 0x332aac)
    uint64_t zero_10;      // +0x10  (cleared 0x331a90 / via 0x5fd2f8 at 0x332aa8)
    double   timestamp;    // +0x18  (0x5fd300, CFAbsoluteTimeGetCurrent)
} FluoriteTargetTrack;     // sizeof == 0x20

typedef struct FluoriteTargetTrackAlt {
    float    value;        // +0x00 (0x5fd2f0) - alias of Track.pos_z
    uint32_t zero_04;      // +0x04 - alias of Track.zero_0c
    uint64_t zero_08;      // +0x08 - alias of Track.zero_10
    double   timestamp;    // +0x10 (0x5fd300) - alias of Track.timestamp
} FluoriteTargetTrackAlt;  // sizeof == 0x18, same bytes as Track+0x08

typedef struct FluoritePtrVec {
    uint64_t *begin;
    uint64_t *end;
    uint64_t *cap;
} FluoritePtrVec;

// -----------------------------------------------------------------------------
// 4. Static metadata tables (defined in FluoriteFeatures.mm)
// -----------------------------------------------------------------------------
typedef struct FluoriteDecodedString {
    uint32_t    blob_rva;        // encrypted blob RVA in libFluorite
    uint32_t    decode_site_rva; // RVA of inline decoder / function using it
    const char *text;            // decoded readable string literal
} FluoriteDecodedString;

typedef struct FluoriteIl2cppSymbol {
    uint32_t    resolver_rva;    // function that resolves the symbol/method
    uint32_t    name_blob_rva;   // decoded name blob RVA (0 if non-encoded)
    const char *symbol;          // decoded symbol / class / method name
    const char *role;            // its role in the binary
} FluoriteIl2cppSymbol;

typedef struct FluoriteHookSite {
    const char *mechanism;       // e.g. "DobbyHook", "fishhook", "dispatch"
    uint32_t    impl_rva;        // hook primitive implementation (0 if absent)
    uint32_t    site_rva;        // call/dispatch site RVA (0 if absent)
    const char *detail;          // what is hooked/dispatched
} FluoriteHookSite;

typedef struct FluoriteSlotBinding {
    uint32_t    offset;          // offset in g_6031a0 table
    uint32_t    writer_rva;      // static store instruction filling the slot
    uint32_t    consumer_rva;    // representative consumer / call site
    const char *role;            // inferred or verified role
} FluoriteSlotBinding;

extern const FluoriteDecodedString g_fluorite_decoded_strings[];
extern const size_t g_fluorite_decoded_string_count;

extern const FluoriteIl2cppSymbol g_fluorite_il2cpp_symbols[];
extern const size_t g_fluorite_il2cpp_symbol_count;

extern const FluoriteHookSite g_fluorite_hook_sites[];
extern const size_t g_fluorite_hook_site_count;

extern const FluoriteSlotBinding g_fluorite_slot_bindings[];
extern const size_t g_fluorite_slot_binding_count;

// -----------------------------------------------------------------------------
// 5. Reconstructed core feature APIs (semantic names, RVA evidence in .mm)
// -----------------------------------------------------------------------------
uint64_t     fluorite_resolve_unity_rva(uint64_t rva);                                  // RVA 0x3146cc
void         fluorite_runtime_table_create(void);                                       // RVA 0x319ba0
void         fluorite_init_runtime_table(FluoriteRuntimeTable *rt);                     // RVA 0x310c18
uint64_t     fluorite_lookup_local_player(uint64_t object);                             // RVA 0x319bf8
FluoritePtrVec fluorite_collect_entities(uint64_t context);                             // RVA 0x31ab28 (+0x31ad7c, returns in x8)
uint8_t      fluorite_filter_entity(uint64_t local_player, uint64_t candidate);         // RVA 0x31d12c (+0x31ca68, 0x318660)
FluoriteVec3 fluorite_get_entity_pos(uint64_t obj);                                     // RVA 0x315ac8
FluoriteVec3 fluorite_get_entity_pos_alt(uint64_t obj);                                 // RVA 0x315e8c
FluoriteVec3 fluorite_get_bone_pos(uint64_t entity, uint64_t bone_mode);                // RVA 0x31c808 (+0x31b830)
FluoriteVec2 fluorite_world_to_screen(FluoriteVec3 world_pos, uint8_t *on_screen);      // RVA 0x3151b4
uint64_t     fluorite_select_target(void);                                              // RVA 0x31ddcc
FluoriteQuat fluorite_quat_slerp(FluoriteQuat q0, FluoriteQuat q1, float t);           // RVA 0x3331e4
void         fluorite_rotation_solve(uint64_t local_player, uint64_t target);           // RVA 0x3317b4
void         fluorite_overlay_render(void);                                             // RVA 0x363144 (void, returns via epilogue)
FluoriteVec3 fluorite_read_slot30_vec3(uint64_t obj);                                   // RVA 0x316374 (slot_30 caller helper)
FluoriteVec2 fluorite_project_world_to_screen(FluoriteVec3 world);                      // RVA 0x314d84 (Vec2 out; slot_40/slot_48/0x3834fc)

// Clean decoder helpers (de-obfuscated XOR/rotate string decoders)
void fluorite_decode_string_a(const uint8_t *enc, size_t length, uint64_t key,
                              uint64_t xor_const, char *out, size_t out_size);           // 0x3146cc style
void fluorite_decode_string_b(const uint8_t *enc, size_t length, uint64_t key,
                              char *out, size_t out_size);                              // 0x31ca68 style
void fluorite_decode_string_c(const uint8_t *enc, size_t length, uint64_t key,
                              uint64_t xor_const, uint64_t i_multiplier,
                              char *out, size_t out_size);                              // 0x30a454 style

// Neighbouring state helpers
void fluorite_target_track_store(FluoriteVec3 pos, double timestamp);                  // RVA 0x331a74 / 0x332ae0
void fluorite_visible_counter_reset(void);                                              // RVA 0x36318c / 0x377228

#ifdef __cplusplus
}
#endif
