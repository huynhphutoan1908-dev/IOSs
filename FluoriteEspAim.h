// FluoriteEspAim.h
// Pure-Metal reconstruction of libFluorite.dylib's ESP overlay + aim/rotation path.
// Evidence binary: C:\Users\huynh\zword\samples\_scratch\libFluorite.dylib
//                  (Mach-O arm64, image_base 0x0, RVA == VA == file offset).
//
// Scope:
//   * -[_V8h5zVc drawInMTKView:]                RVA 0x376d84
//   * HUD/status/menu frame (ImGui-free)        RVA 0x36fa30
//   * ESP overlay                               RVA 0x363144
//   * Skeleton                                  RVA 0x35eb98
//   * FOV circle                                RVA 0x362e28
//   * Aim solver + prediction + LookRotation    RVA 0x3317b4 / 0x316a94
//   * Quaternion slerp                          RVA 0x3331e4
//   * Target selection                          RVA 0x31dda4
//   * Tick / tick wrapper                       RVA 0x32e080 / 0x32ed60
//   * Preset copy                               RVA 0x32d5a4
//   * Rotation/position read helpers            RVA 0x316374 / 0x315ac8 / 0x315e8c / 0x3156d0
//   * Draw-list primitives                      RVA 0x397638 / 0x397878 / 0x3977bc /
//                                                    0x395ccc / 0x397e78 / 0x37e2f8
//   * LateUpdate method hook                    RVA 0x33c63c / 0x33cc98 /
//                                                    0x3578c4 / 0x357804
//
// This file intentionally depends only on FluoriteFeatures.h among project headers.
// Runtime-only/IL2CPP entries are behind FluoriteAimBridge so no opaque game function
// is replaced with an invented static offset.

#pragma once

#include "FluoriteFeatures.h"

#ifdef __OBJC__
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

// -----------------------------------------------------------------------------
// 1. Evidence RVAs (all from libFluorite.dylib)
// -----------------------------------------------------------------------------
enum FluoriteEspRVA {
    kFluoriteRvaShaderBlob              = 0x51e400, // encrypted Metal shader blob (0x415 bytes)
    kFluoriteRvaShaderDecode            = 0x3b880c, // splitmix/xor/rotate decoder -> 0x414-byte source
    kFluoriteRvaPluginMain              = 0x365c40, // initializes runtime strings 0x5f1be8..0x5f1c18

    kFluoriteRvaDrawInMTKView           = 0x376d84, // -[_V8h5zVc drawInMTKView:]
    kFluoriteRvaHudFrame                = 0x36fa30, // legacy ImGui HUD/menu frame + 6 callbacks
    kFluoriteRvaOverlay                 = 0x363144, // ESP overlay
    kFluoriteRvaSkeleton                = 0x35eb98, // skeleton (13 fixed bones + pelvis offsets)
    kFluoriteRvaFovCircle               = 0x362e28, // FOV circle

    kFluoriteRvaAimSolve                = 0x3317b4, // rotation solving + velocity prediction + slerp
    kFluoriteRvaLookRotation            = 0x316a94, // exact two-axis LookRotation
    kFluoriteRvaSlerp                   = 0x3331e4, // slerp (double threshold 0.999999)
    kFluoriteRvaReadPosition            = 0x316374, // inner=[obj]; slot_30(inner)
    kFluoriteRvaTargetSelect            = 0x31dda4, // target selection tick
    kFluoriteRvaCandidateFilter         = 0x31d12c, // candidate filter (selection path)
    kFluoriteRvaOverlayCandidateFilter  = 0x31ca68, // overlay candidate pre-check
    kFluoriteRvaTick                    = 0x32e080, // aim tick
    kFluoriteRvaTickWrapper             = 0x32ed60, // tail branch -> 0x32e080
    kFluoriteRvaApplyPreset             = 0x32d5a4, // preset selection + exact copy
    kFluoriteRvaRuntimeGate             = 0x32cce4, // flattened runtime/input gate
    kFluoriteRvaCompositeFeature        = 0x333d6c, // game-input/animation/features subsystem

    kFluoriteRvaGetPosDirect            = 0x315ac8, // slot_30(obj) else slot_30(slot_38(obj))
    kFluoriteRvaGetPosAlt               = 0x315e8c, // slot_30(slot_28(obj)) else slot_30(obj)
    kFluoriteRvaGetBone                 = 0x3156d0, // bone_fn(entity) -> slot_30(obj)
    kFluoriteRvaBonePosition            = 0x31c808, // bone-position selector
    kFluoriteRvaProject                  = 0x314d84, // world -> screen (no flag)
    kFluoriteRvaProjectFlag             = 0x3151b4, // world -> screen + flag (viewport.z > 1.0)
    kFluoriteRvaResolveUnityRva         = 0x3146cc, // resolves UnityFramework payload RVA
    kFluoriteRvaLookupLocal             = 0x319bf8, // local player lookup
    kFluoriteRvaCollectEntities         = 0x31ab28, // entity vector collector
    kFluoriteRvaTeammateFlag            = 0x318660, // team/visibility predicate used by overlay+skeleton+selection

    kFluoriteRvaLateUpdateHook          = 0x33c63c,
    kFluoriteRvaLateUpdateUnhook        = 0x33cc98,
    kFluoriteRvaLateUpdateTrampoline    = 0x3578c4,
    kFluoriteRvaLateUpdateSlotTrampoline= 0x357804,

    kFluoriteRvaScreenMetrics           = 0x3834fc,
    kFluoriteRvaContext                 = 0x383624,
    kFluoriteRvaInitRuntimeTable        = 0x310c18,
    kFluoriteRvaOnUiScaleChanged        = 0x36f9cc,
    kFluoriteRvaPreFrame                = 0x31a4ec,
    kFluoriteRvaPostTick                = 0x33f020,
    kFluoriteRvaBeforePresent           = 0x38bcb0,
    kFluoriteRvaPresentHelper           = 0x38350c,

    kFluoriteRvaColorPack               = 0x37e2f8,
    kFluoriteRvaLine                    = 0x397638,
    kFluoriteRvaRectFill                = 0x397878,
    kFluoriteRvaRectStroke              = 0x3977bc,
    kFluoriteRvaPolyline                = 0x395ccc,
    kFluoriteRvaCircle                  = 0x397e78,
    kFluoriteRvaLabel                   = 0x363f4c,
    kFluoriteRvaFontMeasure             = 0x39d9bc,
    kFluoriteRvaTextDrawHelper          = 0x310544,

    kFluoriteRvaRuntimeTablePtr         = 0x6031a0,
    kFluoriteRvaVisibleCounter          = 0x6031a8,
    kFluoriteRvaConfig                  = 0x5f15d8,
    kFluoriteRvaUiScale                 = 0x5f1df8,
    kFluoriteRvaReferenceWidth          = 0x5f1d88,
    kFluoriteRvaReferenceHeight         = 0x5f1d8c,
    kFluoriteRvaTrackState              = 0x5fd2e0,
    kFluoriteRvaTrackGuard              = 0x5fd308,
    kFluoriteRvaFirstFrameFlag          = 0x5fd8d0,

    kFluoriteRvaStringComma             = 0x5f1be8,
    kFluoriteRvaStringPlayer            = 0x5f1bf0,
    kFluoriteRvaStringDistanceFmt       = 0x5f1bf7,
    kFluoriteRvaStringFooterFmt         = 0x5f1bfd
};

// Exact decoded Metal shader source (RVA 0x51e400, decoded by 0x3b880c).
// String length is 0x414 bytes, NUL-terminated at index 0x414 (array size 0x415).
extern const char g_fluorite_esp_shader_source[0x415];

// ESP/aim-specific decoded strings (new symbol; avoids duplicating
// g_fluorite_decoded_strings from FluoriteFeatures.mm).
extern const FluoriteDecodedString g_fluorite_esp_decoded_strings[];
extern const size_t g_fluorite_esp_decoded_string_count;

// Runtime table slot evidence (g_6031a0 = 0x100 bytes; slots at +0x08..+0xf8).
typedef struct FluoriteEspSlotEvidence {
    uint16_t    table_offset;        // offset in FluoriteRuntimeTable; 0xFFFF for payload globals
    uint32_t    payload_global_rva;  // runtime payload global resolved via 0x3146cc (0 if static)
    uint32_t    static_target_rva;   // direct ADR target from 0x310c18 (0 if dynamic)
    const char *role;                // verified from call sites (see .mm)
} FluoriteEspSlotEvidence;

extern const FluoriteEspSlotEvidence g_fluorite_esp_slot_evidence[];
extern const size_t g_fluorite_esp_slot_evidence_count;

// -----------------------------------------------------------------------------
// 2. Byte-accurate configuration image (RVA 0x5f15d8..0x5f1ab4, size 0x4dc)
//    Original layout is 4-byte aligned (ends at 0x4dc), so pack to 4.
// -----------------------------------------------------------------------------
#pragma pack(push, 4)
typedef struct FluoriteEspPreset {
    uint8_t  enabled;         // +0x00 (default 0)
    uint8_t  flag_01;         // +0x01 -> cfg+0x01 (default 1)
    uint8_t  _pad02[2];       // +0x02..+0x03
    int32_t  aim_mode;        // +0x04 -> cfg+0x04 (default 1)
    uint8_t  gateway;         // +0x08 -> cfg+0x0c (default 1)
    uint8_t  _pad09[3];       // +0x09..+0x0b
    float    preset_color[4]; // +0x0c..+0x1b -> cfg+0x3ec..0x3fb (default 1,1,1,1)
    uint8_t  team_check;      // +0x1c -> cfg+0x285 (default 1)
    uint8_t  flag_1d;         // +0x1d -> cfg+0x286 (default 1)
    uint8_t  flag_1e;         // +0x1e -> cfg+0x287 (default 0)
    uint8_t  flag_1f;         // +0x1f -> cfg+0x284 (default 0)
    int32_t  bone_mode;       // +0x20 -> cfg+0x27c (default 5)
    int32_t  score_mode;      // +0x24 -> cfg+0x280 (default 1)
    int32_t  target_mode;     // +0x28 -> cfg+0x278 (default 3)
    float    fov_radius;      // +0x2c -> cfg+0x268 (default 160.0f)
    float    max_distance;    // +0x30 -> cfg+0x26c (default 120.0f)
    float    smoothing;       // +0x34 -> cfg+0x270 (default 0.5f)
    float    prediction;      // +0x38 -> cfg+0x274 (default 40.0f)
} FluoriteEspPreset;          // sizeof == 0x3c

typedef struct FluoriteEspConfig {
    uint8_t  aim_enabled;             // +0x000 (cfg[0], default 1)
    uint8_t  aim_accept;              // +0x001 (cfg[1], default 1; preset+1 copy)
    uint8_t  _pad002[2];              // +0x002..+0x003
    uint32_t aim_mode;                // +0x004 (default 1; preset+4 copy; cfg+4==0 gates 0x3317b4)
    uint8_t  _pad008[4];              // +0x008..+0x00b
    uint8_t  gateway;                 // +0x00c (default 1; preset+8 copy; FOV gate)
    uint8_t  _pad00d[3];              // +0x00d..+0x00f
    FluoriteEspPreset presets[10];    // +0x010..+0x267 (10 * 0x3c)

    float    fov_radius;              // +0x268 (default 160.0f)
    float    max_distance;            // +0x26c (default 120.0f)
    float    smoothing;               // +0x270 (default 0.5f)
    float    prediction;              // +0x274 (default 40.0f)
    int32_t  target_mode;             // +0x278 (default 3)
    int32_t  bone_mode;               // +0x27c (default 5)
    int32_t  score_mode;              // +0x280 (default 1)
    uint8_t  flag_284;                // +0x284 (default 0)
    uint8_t  team_check;              // +0x285 (default 1)
    uint8_t  flag_286;                // +0x286 (default 1)
    uint8_t  flag_287;                // +0x287 (default 0)
    uint64_t rva_aim_fns[41];         // +0x288..+0x3cf

    // Overlay/ESP toggles (cfg+0x3d0..+0x3d7, default {1,0,1,1,1,1,0,1})
    uint8_t  overlay_enable;          // +0x3d0
    uint8_t  draw_snapline;           // +0x3d1
    uint8_t  draw_box;                // +0x3d2
    uint8_t  draw_name;               // +0x3d3
    uint8_t  draw_health;             // +0x3d4
    uint8_t  draw_distance;           // +0x3d5
    uint8_t  draw_skeleton;           // +0x3d6
    uint8_t  draw_footer;             // +0x3d7

    float    skeleton_thickness;      // +0x3d8 (default 1.5f)
    FluoriteVec4 box_color;           // +0x3dc (default 1,1,1,1)
    FluoriteVec4 preset_color;        // +0x3ec (default 1,1,1,1; preset+0xc copy; FOV color)
    FluoriteVec4 outline_color_a;     // +0x3fc (default 1,0,0,1)
    FluoriteVec4 outline_color_b;     // +0x40c (default 0,1,0,1)
    FluoriteVec4 skeleton_red;        // +0x41c (default 1,0,0,1)
    FluoriteVec4 skeleton_green;      // +0x42c (default 0,1,0,1)
    FluoriteVec4 footer_color;        // +0x43c (default 1,0,0,1)
    float    footer_font_size;        // +0x44c (default 24.0f)
    FluoriteVec4 name_color;          // +0x450 (default 1,1,1,1)
    float    name_font_size;          // +0x460 (default 12.0f)
    FluoriteVec4 distance_color;      // +0x464 (default 1,1,1,1)
    float    distance_font_size;      // +0x474 (default 12.0f)
    float    unknown_478;             // +0x478 (default 0.0f)
    float    aspect_ratio;            // +0x47c (bits 0x3faaaaa8 = 1.3333330154418945f)
    uint32_t late_update_hook_enable; // +0x480 (default 0; gates 0x33c63c)
    float    reference_scale;         // +0x484 (default 720.0f)
    uint8_t  flag_488;                // +0x488 (default 0)
    uint8_t  flag_489;                // +0x489 (default 0)
    uint8_t  _pad48a[2];              // +0x48a..+0x48b
    float    sensitivity;             // +0x48c (bits 0x3d3851ec = 0.04500000178813934f)
    uint8_t  flag_490;                // +0x490 (default 1)
    uint8_t  fov_gate_491;            // +0x491 (default 0; must be 0 for overlay/FOV)
    uint8_t  _pad492[6];              // +0x492..+0x497
    uint64_t rva_overlay_fns[6];      // +0x498..+0x4c7
    uint32_t unknown_4c8;             // +0x4c8 (default 0)
    FluoriteVec4 accent_color;        // +0x4cc..+0x4db (default 0, 0x3f008081, 1, 1)
} FluoriteEspConfig;                  // sizeof == 0x4dc
#pragma pack(pop)

// -----------------------------------------------------------------------------
// 3. Aim tracking state (RVA 0x5fd2e0..0x5fd308, size 0x28)
// -----------------------------------------------------------------------------
typedef struct FluoriteAimTrackState {
    uint64_t     target;          // +0x00
    FluoriteVec3 target_position; // +0x08..+0x13
    FluoriteVec3 velocity;        // +0x14..+0x1f
    double       timestamp;       // +0x20..+0x27 (CFAbsoluteTimeGetCurrent)
} FluoriteAimTrackState;          // sizeof == 0x28

// -----------------------------------------------------------------------------
// 4. Screen metrics (RVA 0x3834fc; size 0x50)
// -----------------------------------------------------------------------------
typedef struct FluoriteEspMetrics {
    uint32_t _unknown00;       // +0x00
    uint32_t _unknown04;       // +0x04
    float    width;            // +0x08
    float    height;           // +0x0c
    float    frame_time;       // +0x10 = 1 / preferredFramesPerSecond (default 60 -> 1/60)
    float    _unknown14;       // +0x14
    uint8_t  _unknown18[0x20]; // +0x18..+0x37
    float    ui_scale_ratio;   // +0x38 = ui_scale / (480.0f / refW)
    float    _unknown3c;       // +0x3c
    uint8_t  _unknown40[8];    // +0x40..+0x47
    float    safe_area_48;     // +0x48 (0x376f..: stp s0,s0,[metrics,#0x48], same scalar)
    float    safe_area_4c;     // +0x4c (same safe-area scalar in both slots)
} FluoriteEspMetrics;          // sizeof == 0x50

// -----------------------------------------------------------------------------
// 5. Bridge for runtime-only / IL2CPP boundaries
//    All function pointers are optional unless documented; absent callbacks follow
//    the documented pure/reconstructed path (never an invented game offset).
// -----------------------------------------------------------------------------
typedef struct FluoriteAimBridge {
    void *user;

    // Runtime table g_6031a0 / 0x310c18
    FluoriteRuntimeTable *runtime_table;                         // direct table pointer
    FluoriteRuntimeTable *(*getRuntimeTable)(void *user);        // alternative table getter
    void (*initRuntimeTable)(void *user, FluoriteRuntimeTable *rt); // RVA 0x310c18

    // Engine context / metrics (0x383624 / 0x3834fc)
    uint64_t runtimeContext;                                     // fallback context when getContext is null
    uint64_t (*getContext)(void *user);                          // RVA 0x383624
    void (*getScreenMetrics)(void *user, FluoriteEspMetrics *out); // RVA 0x3834fc
    double (*getTime)(void *user);                               // CFAbsoluteTimeGetCurrent

    // Game/IL2CPP queries
    uint64_t (*resolveUnityRva)(void *user, uint64_t rva);       // RVA 0x3146cc
    uint64_t (*lookupLocalPlayer)(void *user, uint64_t object);  // RVA 0x319bf8
    // 0x31ab28 returns the pointer vector in x8; out-param adaptation for C.
    uint8_t (*collectEntities)(void *user, uint64_t object, FluoritePtrVec *out);
    void (*freeEntities)(void *user, FluoritePtrVec *vec);
    uint8_t (*filterEntity)(void *user, uint64_t local, uint64_t candidate); // RVA 0x31d12c
    uint8_t (*filterOverlayCandidate)(void *user, uint64_t candidate);       // RVA 0x31ca68
    uint8_t (*isTeamFlag)(void *user, uint64_t object);          // RVA 0x318660
    // 0x31c808(entity, cfg+0x27c, ...) returns Vec3 in s0..s2; out-param adaptation.
    uint8_t (*getBonePosition)(void *user, uint64_t entity, int32_t bone_mode, FluoriteVec3 *out);
    // Optional dynamic filter pair (g_5f10b8 resolved through 0x3146cc); returns bit flags.
    uint32_t (*resolveDynamicFlags)(void *user, uint32_t which, uint64_t candidate);
    // Rotation readers:
    //   local path     : g_5f10a8 -> 0x3146cc -> method(local) at 0x333104
    //   transform path : g_5f0f18 -> 0x3146cc -> method(transform) at 0x332fb8
    int (*readRotationLocal)(void *user, uint64_t local, FluoriteQuat *out);
    int (*readRotationTransform)(void *user, uint64_t transform, FluoriteQuat *out);
    // slot_90 returns a std::string in the original ABI; bridge returns a C string or null.
    const char *(*getEntityName)(void *user, uint64_t entity, char *buffer, size_t capacity);

    // Aim gates / opaque subsystems
    int (*selectPresetIndex)(void *user, uint64_t local);        // 0x32d5a4 flattened selector; -1 = none
    int (*runtimeCanAim)(void *user, uint64_t local, uint32_t flag); // 0x32cce4 flattened gate
    void (*featureTick)(void *user, uint64_t local, uint64_t target); // 0x333d6c composite subsystem

    // 0x376d84 frame hooks
    int (*ensureRuntimeReady)(void *user);                       // runtime retry path (0x310c18)
    void (*preFrame)(void *user);                                // RVA 0x31a4ec
    void (*postTick)(void *user, uint64_t local);                // RVA 0x33f020
    void (*onUiScaleChanged)(void *user);                        // RVA 0x36f9cc
    void (*beforePresent)(void *user);                           // RVA 0x38bcb0
    void (*presentHelper)(void *user);                           // RVA 0x38350c

    // LateUpdate hook bridge (0x33c63c / 0x33cc98 / 0x3578c4 / 0x357804)
    uint64_t (*readPointer)(void *user, uint64_t address);
    int (*writePointer)(void *user, uint64_t address, uint64_t value);
    uint64_t (*getLateUpdateMethod)(void *user, uint64_t klass); // il2cpp_class_get_method_from_name(klass,"LateUpdate",0)
    // Fallback vtable path: resolves the runtime method pointer via the
    // unmasked payload global pair (0x33c818..0x33c870 -> 0x3146cc).
    uint64_t (*getLateUpdateFallbackMethod)(void *user, uint64_t object);
    void (*onLateUpdate)(void *user);                            // 0x3578c4 trampoline body
    void (*onLateUpdateSlot)(void *user);                        // 0x357804 slot trampoline body
} FluoriteAimBridge;

// -----------------------------------------------------------------------------
// 6. Host state (own state; no extern symbols from FluoriteFeatures.mm reused)
// -----------------------------------------------------------------------------
typedef struct FluoriteEspHost {
    FluoriteAimBridge bridge;
    FluoriteEspConfig *config;
    FluoriteRuntimeTable *runtime_table; // fallback when bridge runtime getters are null

    FluoriteAimTrackState track;   // mirrors 0x5fd2e0..0x5fd308
    uint8_t  track_initialized;
    uint8_t  _pad01[3];

    FluoriteEspMetrics metrics;    // mirrors 0x3834fc output
    float    reference_width;      // mirrors runtime-initialized 0x5f1d88
    float    reference_height;     // mirrors runtime-initialized 0x5f1d8c
    float    ui_scale;             // mirrors 0x5f1df8 (static in-file value 1.0f)
    int32_t  visible_count;        // mirrors 0x6031a8 (atomic in original)
    uint32_t frame_index;          // first-frame flag source (0x5fd8d0)

    // LateUpdate patch state (0x5fd7c8 / 0x5fd7e0 / 0x5fd310)
    uint64_t hook_object;
    uint64_t hook_method_info;
    uint64_t hook_original;
    uint64_t hook_vtable_slot;
    uint64_t hook_vtable_original;
    uint8_t  hook_installed;
    uint8_t  hook_vtable_used;
    uint8_t  _pad02[6];
} FluoriteEspHost;

// -----------------------------------------------------------------------------
// 7. Draw-list API (pure C; original vertices are 20 bytes: pos/uv/packed RGBA)
// -----------------------------------------------------------------------------
typedef struct FluoriteDrawList FluoriteDrawList; // opaque

typedef struct FluoriteDrawVertex {
    float    x, y;  // +0x00 position (points, top-left origin)
    float    u, v;  // +0x08 texture UV
    uint32_t color; // +0x10 packed R | G<<8 | B<<16 | A<<24 (0x37e2f8)
} FluoriteDrawVertex; // sizeof == 20

typedef enum FluoriteTextAnchor {
    FluoriteTextAnchorTopLeft = 0,
    FluoriteTextAnchorCenterTop = 1,
    FluoriteTextAnchorCenterBottomPlus4 = 2 // top-left = (x - 0.5*w, y - h + 4.0) per 0x3649c4
} FluoriteTextAnchor;

uint32_t fluorite_esp_color_pack(float r, float g, float b, float a); // RVA 0x37e2f8
uint32_t fluorite_esp_color_pack_v4(FluoriteVec4 c);

FluoriteDrawList *fluorite_drawlist_create(void);
void fluorite_drawlist_destroy(FluoriteDrawList *dl);
void fluorite_drawlist_reset(FluoriteDrawList *dl);
void fluorite_drawlist_set_aa(FluoriteDrawList *dl, int enabled); // context +0x30 bit0
int  fluorite_drawlist_aa_enabled(const FluoriteDrawList *dl);
size_t fluorite_drawlist_vertex_count(const FluoriteDrawList *dl);
size_t fluorite_drawlist_index_count(const FluoriteDrawList *dl);
size_t fluorite_drawlist_command_count(const FluoriteDrawList *dl);

// Primitive helpers (exact semantics from RVA comments)
void fluorite_drawlist_line(FluoriteDrawList *dl, FluoriteVec2 p1, FluoriteVec2 p2,
                            uint32_t color, float thickness); // 0x397638
void fluorite_drawlist_rect_fill(FluoriteDrawList *dl, FluoriteVec2 pmin, FluoriteVec2 pmax,
                                 uint32_t color, float rounding, int flags); // 0x397878
void fluorite_drawlist_rect_stroke(FluoriteDrawList *dl, FluoriteVec2 pmin, FluoriteVec2 pmax,
                                   uint32_t color, float rounding, float thickness,
                                   int flags); // 0x3977bc
void fluorite_drawlist_polyline(FluoriteDrawList *dl, const FluoriteVec2 *points, int count,
                                uint32_t color, int closed, float thickness); // 0x395ccc
void fluorite_drawlist_circle(FluoriteDrawList *dl, FluoriteVec2 center, uint32_t color,
                              int segments, float radius, float thickness); // 0x397e78

// Text emit + measurement (CoreText rasterization lives in the Metal renderer)
void fluorite_drawlist_text(FluoriteDrawList *dl, const char *text, float x, float y,
                            float font_size, float r, float g, float b, float a); // RVA 0x363f4c
void fluorite_drawlist_text_top_left(FluoriteDrawList *dl, const char *text, float x, float y,
                                     float font_size, uint32_t color); // RVA 0x310544-style
void fluorite_drawlist_measure_text(const char *text, float font_size,
                                    float *out_width, float *out_height);

// -----------------------------------------------------------------------------
// 8. Six-callback HUD/status/menu frame contract (0x36fa30)
//    Original callback slots passed in x1:
//      [0] 0x377718  (ObjC msgSend thunk)
//      [1] 0x377730  (resolves app controller -> 0x376934(ctx,arg))
//      [2] 0x377b68  (decodes 15-byte string, invokes ObjC selector with arg)
//      [3] 0x377de8  (0x31eff8(cfg))
//      [4] 0x377df4  (0x323e70(cfg) + 0x376934(ctx, cfg+0x490))
//      [5] 0x377e28  (0x309bdc())
// -----------------------------------------------------------------------------
typedef struct FluoriteFrameContext {
    uint32_t first_frame; // w0 (0x5fd8d0 flag)
    float    width;       // s0
    float    height;      // s1
    float    extra_s2;    // s2 (view property d1)
    float    extra_s3;    // s3 (view property d0)
    float    extra_s4;    // s4 (view property d3)
    float    extra_s5;    // s5 (view property d2)
    float    ui_scale;    // 0x5f1df8
    uint32_t _pad;
} FluoriteFrameContext;

typedef void (*FluoriteFrameCallback)(void *user, const FluoriteFrameContext *ctx, uint64_t arg);

typedef struct FluoriteFrameCallbacks {
    FluoriteFrameCallback callbacks[6];
    void *user;
} FluoriteFrameCallbacks;

// -----------------------------------------------------------------------------
// 9. Host / config / frame / ESP / aim APIs
// -----------------------------------------------------------------------------
void fluorite_esp_config_init_defaults(FluoriteEspConfig *cfg);
int  fluorite_esp_config_validate_defaults(const FluoriteEspConfig *cfg);
void fluorite_esp_host_init(FluoriteEspHost *host, const FluoriteAimBridge *bridge,
                            FluoriteEspConfig *config);
const char *fluorite_esp_shader_source(void);

// 0x376d84 render-scale portion (also called by delegate)
void fluorite_esp_apply_render_scale(FluoriteEspHost *host, float width, float height);

// 0x376d84 post-frame flow into a draw list (HUD -> overlay -> tick -> FOV)
void fluorite_esp_build_frame(FluoriteEspHost *host, FluoriteDrawList *dl,
                              const FluoriteFrameCallbacks *callbacks,
                              const FluoriteFrameContext *frame);

void fluorite_esp_overlay_render(FluoriteEspHost *host, FluoriteDrawList *dl);   // 0x363144
void fluorite_esp_skeleton_draw(FluoriteEspHost *host, uint64_t entity,
                                FluoriteDrawList *dl);                          // 0x35eb98
void fluorite_esp_fov_circle(FluoriteEspHost *host, FluoriteDrawList *dl);      // 0x362e28
void fluorite_esp_hud_frame(FluoriteEspHost *host, FluoriteDrawList *dl,
                            const FluoriteFrameCallbacks *callbacks,
                            const FluoriteFrameContext *frame);                 // 0x36fa30 (Metal)

// Aim APIs
FluoriteQuat fluorite_aim_look_rotation(FluoriteVec3 local, FluoriteVec3 target); // 0x316a94
FluoriteQuat fluorite_aim_slerp(FluoriteQuat q0, FluoriteQuat q1, float t);       // 0x3331e4
FluoriteVec3 fluorite_aim_read_position(FluoriteEspHost *host, uint64_t obj);     // 0x316374
void fluorite_aim_solve(FluoriteEspHost *host, uint64_t local, uint64_t target);  // 0x3317b4
uint64_t fluorite_aim_select_target(FluoriteEspHost *host);                       // 0x31dda4
void fluorite_aim_tick(FluoriteEspHost *host);                                    // 0x32e080
void fluorite_aim_tick_wrapper(FluoriteEspHost *host);                            // 0x32ed60
int  fluorite_aim_copy_preset(FluoriteEspConfig *cfg, int index);                 // exact 0x32d5a4 copy
int  fluorite_aim_apply_preset(FluoriteEspHost *host, uint64_t local);            // 0x32d5a4 selector
int  fluorite_aim_runtime_gate(FluoriteEspHost *host, uint64_t local, uint32_t flag); // 0x32cce4
void fluorite_aim_track_reset(FluoriteAimTrackState *state);
int  fluorite_aim_install_late_update_hook(FluoriteEspHost *host, uint64_t objectOrKlass); // 0x33c63c
void fluorite_aim_remove_late_update_hook(FluoriteEspHost *host);                 // 0x33cc98
void fluorite_aim_set_active_host(FluoriteEspHost *host);
void fluorite_aim_late_update_trampoline(void);                                   // 0x3578c4
void fluorite_aim_late_update_slot_trampoline(void);                              // 0x357804

// -----------------------------------------------------------------------------
// 10. Static layout proof
// -----------------------------------------------------------------------------
#ifdef __cplusplus
static_assert(sizeof(FluoriteVec2) == 8, "Vec2 layout");
static_assert(sizeof(FluoriteVec3) == 12, "Vec3 layout");
static_assert(sizeof(FluoriteVec4) == 16, "Vec4 layout");
static_assert(sizeof(FluoriteEspPreset) == 0x3c, "FluoriteEspPreset size");
#else
#error "FluoriteEspAim.h requires C++/Objective-C++ (static layout checks)"
#endif

#ifdef __cplusplus
} // extern "C"
#endif

// Re-open static layout checks with correct field names (kept outside extern "C").
#ifdef __cplusplus
static_assert(offsetof(FluoriteEspPreset, enabled) == 0x00, "preset.enabled");
static_assert(offsetof(FluoriteEspPreset, flag_01) == 0x01, "preset.flag_01");
static_assert(offsetof(FluoriteEspPreset, aim_mode) == 0x04, "preset.aim_mode");
static_assert(offsetof(FluoriteEspPreset, gateway) == 0x08, "preset.gateway");
static_assert(offsetof(FluoriteEspPreset, preset_color) == 0x0c, "preset.preset_color");
static_assert(offsetof(FluoriteEspPreset, team_check) == 0x1c, "preset.team_check");
static_assert(offsetof(FluoriteEspPreset, flag_1d) == 0x1d, "preset.flag_1d");
static_assert(offsetof(FluoriteEspPreset, flag_1e) == 0x1e, "preset.flag_1e");
static_assert(offsetof(FluoriteEspPreset, flag_1f) == 0x1f, "preset.flag_1f");
static_assert(offsetof(FluoriteEspPreset, bone_mode) == 0x20, "preset.bone_mode");
static_assert(offsetof(FluoriteEspPreset, score_mode) == 0x24, "preset.score_mode");
static_assert(offsetof(FluoriteEspPreset, target_mode) == 0x28, "preset.target_mode");
static_assert(offsetof(FluoriteEspPreset, fov_radius) == 0x2c, "preset.fov_radius");
static_assert(offsetof(FluoriteEspPreset, max_distance) == 0x30, "preset.max_distance");
static_assert(offsetof(FluoriteEspPreset, smoothing) == 0x34, "preset.smoothing");
static_assert(offsetof(FluoriteEspPreset, prediction) == 0x38, "preset.prediction");

static_assert(sizeof(FluoriteEspConfig) == 0x4dc, "FluoriteEspConfig size");
static_assert(offsetof(FluoriteEspConfig, aim_mode) == 0x004, "cfg.aim_mode");
static_assert(offsetof(FluoriteEspConfig, gateway) == 0x00c, "cfg.gateway");
static_assert(offsetof(FluoriteEspConfig, presets) == 0x010, "cfg.presets");
static_assert(offsetof(FluoriteEspConfig, fov_radius) == 0x268, "cfg.fov_radius");
static_assert(offsetof(FluoriteEspConfig, max_distance) == 0x26c, "cfg.max_distance");
static_assert(offsetof(FluoriteEspConfig, smoothing) == 0x270, "cfg.smoothing");
static_assert(offsetof(FluoriteEspConfig, prediction) == 0x274, "cfg.prediction");
static_assert(offsetof(FluoriteEspConfig, target_mode) == 0x278, "cfg.target_mode");
static_assert(offsetof(FluoriteEspConfig, bone_mode) == 0x27c, "cfg.bone_mode");
static_assert(offsetof(FluoriteEspConfig, score_mode) == 0x280, "cfg.score_mode");
static_assert(offsetof(FluoriteEspConfig, flag_284) == 0x284, "cfg.flag_284");
static_assert(offsetof(FluoriteEspConfig, team_check) == 0x285, "cfg.team_check");
static_assert(offsetof(FluoriteEspConfig, flag_286) == 0x286, "cfg.flag_286");
static_assert(offsetof(FluoriteEspConfig, flag_287) == 0x287, "cfg.flag_287");
static_assert(offsetof(FluoriteEspConfig, rva_aim_fns) == 0x288, "cfg.rva_aim_fns");
static_assert(offsetof(FluoriteEspConfig, overlay_enable) == 0x3d0, "cfg.overlay_enable");
static_assert(offsetof(FluoriteEspConfig, skeleton_thickness) == 0x3d8, "cfg.skeleton_thickness");
static_assert(offsetof(FluoriteEspConfig, box_color) == 0x3dc, "cfg.box_color");
static_assert(offsetof(FluoriteEspConfig, preset_color) == 0x3ec, "cfg.preset_color");
static_assert(offsetof(FluoriteEspConfig, outline_color_a) == 0x3fc, "cfg.outline_color_a");
static_assert(offsetof(FluoriteEspConfig, outline_color_b) == 0x40c, "cfg.outline_color_b");
static_assert(offsetof(FluoriteEspConfig, skeleton_red) == 0x41c, "cfg.skeleton_red");
static_assert(offsetof(FluoriteEspConfig, skeleton_green) == 0x42c, "cfg.skeleton_green");
static_assert(offsetof(FluoriteEspConfig, footer_color) == 0x43c, "cfg.footer_color");
static_assert(offsetof(FluoriteEspConfig, footer_font_size) == 0x44c, "cfg.footer_font_size");
static_assert(offsetof(FluoriteEspConfig, name_color) == 0x450, "cfg.name_color");
static_assert(offsetof(FluoriteEspConfig, name_font_size) == 0x460, "cfg.name_font_size");
static_assert(offsetof(FluoriteEspConfig, distance_color) == 0x464, "cfg.distance_color");
static_assert(offsetof(FluoriteEspConfig, distance_font_size) == 0x474, "cfg.distance_font_size");
static_assert(offsetof(FluoriteEspConfig, unknown_478) == 0x478, "cfg.unknown_478");
static_assert(offsetof(FluoriteEspConfig, aspect_ratio) == 0x47c, "cfg.aspect_ratio");
static_assert(offsetof(FluoriteEspConfig, late_update_hook_enable) == 0x480, "cfg.late_update_hook_enable");
static_assert(offsetof(FluoriteEspConfig, reference_scale) == 0x484, "cfg.reference_scale");
static_assert(offsetof(FluoriteEspConfig, sensitivity) == 0x48c, "cfg.sensitivity");
static_assert(offsetof(FluoriteEspConfig, flag_490) == 0x490, "cfg.flag_490");
static_assert(offsetof(FluoriteEspConfig, fov_gate_491) == 0x491, "cfg.fov_gate_491");
static_assert(offsetof(FluoriteEspConfig, rva_overlay_fns) == 0x498, "cfg.rva_overlay_fns");
static_assert(offsetof(FluoriteEspConfig, unknown_4c8) == 0x4c8, "cfg.unknown_4c8");
static_assert(offsetof(FluoriteEspConfig, accent_color) == 0x4cc, "cfg.accent_color");

static_assert(sizeof(FluoriteAimTrackState) == 0x28, "FluoriteAimTrackState size");
static_assert(offsetof(FluoriteAimTrackState, target) == 0x00, "track.target");
static_assert(offsetof(FluoriteAimTrackState, target_position) == 0x08, "track.target_position");
static_assert(offsetof(FluoriteAimTrackState, velocity) == 0x14, "track.velocity");
static_assert(offsetof(FluoriteAimTrackState, timestamp) == 0x20, "track.timestamp");

static_assert(sizeof(FluoriteEspMetrics) == 0x50, "FluoriteEspMetrics size");
static_assert(offsetof(FluoriteEspMetrics, width) == 0x08, "metrics.width");
static_assert(offsetof(FluoriteEspMetrics, height) == 0x0c, "metrics.height");
static_assert(offsetof(FluoriteEspMetrics, frame_time) == 0x10, "metrics.frame_time");
static_assert(offsetof(FluoriteEspMetrics, ui_scale_ratio) == 0x38, "metrics.ui_scale_ratio");
static_assert(offsetof(FluoriteEspMetrics, safe_area_48) == 0x48, "metrics.safe_area_48");
static_assert(offsetof(FluoriteEspMetrics, safe_area_4c) == 0x4c, "metrics.safe_area_4c");

static_assert(sizeof(FluoriteDrawVertex) == 20, "FluoriteDrawVertex size");
static_assert(offsetof(FluoriteDrawVertex, color) == 0x10, "FluoriteDrawVertex.color");
#endif

// -----------------------------------------------------------------------------
// 11. Metal renderer + MTKViewDelegate
// -----------------------------------------------------------------------------
#ifdef __OBJC__

@interface FluoriteEspRenderer : NSObject
// Text rasterization scale (drawable pixels per point).
@property (nonatomic, assign) float textScale;
@property (nonatomic, strong, readonly) id<MTLDevice> device;

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   pixelFormat:(MTLPixelFormat)pixelFormat;

// Encodes all draw-list commands in order, presents `drawable`, and commits.
- (void)renderDrawList:(FluoriteDrawList *)drawList
          viewportSize:(CGSize)viewportSize
          backingScale:(CGFloat)backingScale
        renderPassDesc:(MTLRenderPassDescriptor *)renderPassDesc
              drawable:(id<CAMetalDrawable>)drawable;

// Encodes all draw-list commands into an existing commandBuffer targeting `texture`
// (MTLLoadActionLoad / MTLStoreActionStore) without calling presentDrawable or commit.
- (void)encodeDrawList:(FluoriteDrawList *)drawList
          viewportSize:(CGSize)viewportSize
          backingScale:(CGFloat)backingScale
     intoCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               texture:(id<MTLTexture>)texture;
@end

@interface FluoriteMTKViewDelegate : NSObject <MTKViewDelegate>
@property (nonatomic, assign) FluoriteEspHost *host;
@property (nonatomic, strong, readonly) FluoriteEspRenderer *renderer;
@property (nonatomic, assign) const FluoriteFrameCallbacks *frameCallbacks;

- (instancetype)initWithHost:(FluoriteEspHost *)host device:(id<MTLDevice>)device;
- (void)drawInMTKView:(MTKView *)view;                    // RVA 0x376d84
- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size;
@end

#endif // __OBJC__
