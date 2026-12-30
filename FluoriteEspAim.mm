// FluoriteEspAim.mm
// Pure-Metal reconstruction of the ESP overlay + aim/rotation path declared in
// FluoriteEspAim.h.  Evidence binary:
//   C:\Users\huynh\zword\samples\_scratch\libFluorite.dylib
//   Mach-O arm64, image_base 0x0, RVA == VA == file offset.
//
// Every RVA cited below is from that binary.  Runtime-only IL2CPP/game calls
// stay behind FluoriteAimBridge; no game function offset is fabricated here.
// This translation unit defines only fluorite_esp_* / fluorite_aim_* /
// fluorite_drawlist_* symbols and the FluoriteEspRenderer /
// FluoriteMTKViewDelegate Objective-C++ classes declared in FluoriteEspAim.h.

#import "FluoriteEspAim.h"

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <new>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

// -----------------------------------------------------------------------------
// Small C++ helpers
// -----------------------------------------------------------------------------
static inline bool fluorite_finite_f(float v) {
    return std::isfinite(v) != 0;
}

static inline bool fluorite_vec3_is_zero(FluoriteVec3 v) {
    return v.x == 0.0f && v.y == 0.0f && v.z == 0.0f;
}

static inline FluoriteVec3 fluorite_vec3_make(float x, float y, float z) {
    FluoriteVec3 v = { x, y, z };
    return v;
}

static inline FluoriteVec3 fluorite_vec3_add(FluoriteVec3 a, FluoriteVec3 b) {
    return fluorite_vec3_make(a.x + b.x, a.y + b.y, a.z + b.z);
}

static inline FluoriteVec3 fluorite_vec3_sub(FluoriteVec3 a, FluoriteVec3 b) {
    return fluorite_vec3_make(a.x - b.x, a.y - b.y, a.z - b.z);
}

static inline FluoriteVec3 fluorite_vec3_mul(FluoriteVec3 a, float s) {
    return fluorite_vec3_make(a.x * s, a.y * s, a.z * s);
}

static inline float fluorite_vec3_dot(FluoriteVec3 a, FluoriteVec3 b) {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

static inline float fluorite_vec3_length(FluoriteVec3 a) {
    return std::sqrt(fluorite_vec3_dot(a, a));
}

static inline float fluorite_clamp_f(float v, float lo, float hi) {
    // Matches arm64 fmin/fmax style clamping (NaN behaves as fmin/fmax).
    v = (v < lo) ? lo : v;
    v = (v > hi) ? hi : v;
    return v;
}

static inline float fluorite_bits_to_float(uint32_t bits) {
    float f = 0.0f;
    std::memcpy(&f, &bits, sizeof(f));
    return f;
}

static inline uint64_t fluorite_ptr_to_u64(const void *p) {
    return (uint64_t)(uintptr_t)p;
}

// -----------------------------------------------------------------------------
// 1. Decoded strings, slot evidence, and exact Metal shader source
// -----------------------------------------------------------------------------

// Runtime strings initialized by mod_init 0x365c40 (destination RVAs cited) and
// strings decoded inside 0x333d6c / 0x310c18 / 0x3146cc.
extern "C" const FluoriteDecodedString g_fluorite_esp_decoded_strings[] = {
    { 0x5f1be8, 0x365c40, ", " },
    { 0x5f1bf0, 0x365c40, "Player" },
    { 0x5f1bf7, 0x365c40, "[%dM]" },
    { 0x5f1bfd, 0x365c40, "Enemies: %d" },
    { 0x5f1c09, 0x365c40, "basic_string" },
    { 0x5f1c18, 0x365c40, "|0" },

    { 0x476120, 0x310c18, "GetHeadTF" },
    { 0x47612a, 0x310c18, "IsVisible" },
    { 0x4761e8, 0x3146cc, "UnityFramework" },

    // Inline decoders inside LateUpdate hook 0x33c63c (seed global 0x5f09d0):
    //   0x33cb64..0x33cbe8 -> 34 bytes at 0x477b29 (dlsym symbol name)
    //   0x33c9c8..0x33ca40 -> 11 bytes at 0x477b4b (MethodInfo name)
    { 0x477b29, 0x33c63c, "il2cpp_class_get_method_from_name" },
    { 0x477b4b, 0x33c63c, "LateUpdate" },

    { 0x4778ba, 0x333d6c, "UnityStandardAssets.CrossPlatformInput" },
    { 0x4778e1, 0x333d6c, "CrossPlatformInputManager" },
    { 0x4778fb, 0x333d6c, "SetButtonDown" },
    { 0x477909, 0x333d6c, "SetButtonUp" },
    { 0x477915, 0x333d6c, "GetButton" },
    { 0x47791f, 0x333d6c, "ButtonExists" },
    { 0x47793e, 0x333d6c, "Action1" },
    { 0x477946, 0x333d6c, "il2cpp_class_get_method_from_name" },
    { 0x477969, 0x333d6c, "StartWholeBodyFiring" },
    { 0x47797e, 0x333d6c, "RequestFastRun" },
    { 0x47798d, 0x333d6c, "RequestStopFastRun" },
    { 0x4779a0, 0x333d6c, "UpdateKinematics" },
    { 0x4779b1, 0x333d6c, "get_NewAnimComponent" },
    { 0x4779c6, 0x333d6c, "OnTransitionToDefaultState" },
    { 0x4779e1, 0x333d6c, "PlayFireAnim" },
    { 0x4779ee, 0x333d6c, "PlayWholeBodyFireAnim" },
    { 0x477a04, 0x333d6c, "PlayStopFire" },
    { 0x477a11, 0x333d6c, "SetSpeed" },
    { 0x477a1a, 0x333d6c, "IsNotNeedRefreshUpbodyLayer" },
    { 0x477a36, 0x333d6c, "LateUpdate" },
    { 0x477a41, 0x333d6c, "COW.GamePlay" },
    { 0x477a4e, 0x333d6c, "OGEJNFPNGMI" },
    { 0x477a5a, 0x333d6c, "onExecute" },
    { 0x477a64, 0x333d6c, "COW.GamePlay" },
    { 0x477a71, 0x333d6c, "LGBNLCLGOHI" },
    { 0x477a7d, 0x333d6c, "onExecute" },
    { 0x477a87, 0x333d6c, "COW.GamePlay" },
    { 0x477a94, 0x333d6c, "FHKJLJGOFFC" },
    { 0x477aa0, 0x333d6c, "onExecute" },
};
extern "C" const size_t g_fluorite_esp_decoded_string_count =
    sizeof(g_fluorite_esp_decoded_strings) / sizeof(g_fluorite_esp_decoded_strings[0]);

// g_6031a0 is a 0x100-byte table (slots +0x08..+0xf8).  Static slots come from
// direct ADR targets in 0x310c18; dynamic slots are resolved through 0x3146cc
// from runtime payload globals.  Entries with table_offset 0xFFFF document
// payload globals referenced outside the table slot array.
extern "C" const FluoriteEspSlotEvidence g_fluorite_esp_slot_evidence[] = {
    { 0x08, 0x5f0f48, 0x000000, "slot_08: state/health value (overlay health bar, selection priority)" },
    { 0x10, 0x5f0f58, 0x000000, "slot_10: pre-validate/local gate used by 0x319bf8" },
    { 0x18, 0x5f0f38, 0x000000, "slot_18: get_game_context(object); overlay/selection/tick/frame" },
    { 0x20, 0x000000, 0x318b7c, "slot_20: static 0x318b7c; local player root lookup" },
    { 0x28, 0x000000, 0x318ea8, "slot_28: static 0x318ea8; GetHeadTF transform query" },
    { 0x30, 0x5f0f88, 0x000000, "slot_30: get_position -> Vec3" },
    { 0x38, 0x5f0f98, 0x000000, "slot_38: get_transform(object)" },
    { 0x40, 0x5f0fa8, 0x000000, "slot_40: get_main_camera()" },
    { 0x48, 0x5f0fb8, 0x000000, "slot_48: world_to_viewport(camera, Vec3) -> Vec3" },
    { 0x50, 0x000000, 0x319124, "slot_50: static 0x319124; IsVisible predicate" },
    { 0x58, 0x000000, 0x319380, "slot_58: static 0x319380; state_check (bit0 rejects)" },
    { 0x60, 0x5f0fe8, 0x000000, "slot_60: valid/state predicate used by overlay colors" },
    { 0x68, 0x5f0ff8, 0x000000, "slot_68: alive/health denominator helper" },
    { 0x70, 0x5f1008, 0x000000, "slot_70: entity/team helper" },
    { 0x78, 0x5f1068, 0x000000, "slot_78: set_rotation(local, quat, 1)" },
    { 0x80, 0x5f1018, 0x000000, "slot_80: entity/rotation helper used by preset/runtime gates" },
    { 0x88, 0x5f1028, 0x000000, "slot_88: rotation/aim helper" },
    { 0x90, 0x5f1038, 0x000000, "slot_90: get_player_name (std::string ABI; bridge returns C string)" },
    { 0x98, 0x5f10f8, 0x000000, "slot_98: skeleton left-elbow bone transform query" },
    { 0xa0, 0x5f1108, 0x000000, "slot_a0: skeleton right-elbow bone transform query" },
    { 0xa8, 0x000000, 0x318ea8, "slot_a8: static 0x318ea8; skeleton head/GetHeadTF query" },
    { 0xb0, 0x5f10c8, 0x000000, "slot_b0: skeleton pelvis bone query" },
    { 0xb8, 0x5f10e8, 0x000000, "slot_b8: skeleton chest bone query" },
    { 0xc0, 0x5f1118, 0x000000, "slot_c0: skeleton left-shoulder bone query" },
    { 0xc8, 0x5f1128, 0x000000, "slot_c8: skeleton right-shoulder bone query" },
    { 0xd0, 0x5f1138, 0x000000, "slot_d0: skeleton left-knee bone query" },
    { 0xd8, 0x5f1148, 0x000000, "slot_d8: skeleton right-knee bone query" },
    { 0xe0, 0x5f1158, 0x000000, "slot_e0: skeleton left-foot bone query" },
    { 0xe8, 0x5f1168, 0x000000, "slot_e8: skeleton right-foot bone query" },
    { 0xf0, 0x5f1178, 0x000000, "slot_f0: skeleton left-hand bone query" },
    { 0xf8, 0x5f1188, 0x000000, "slot_f8: skeleton right-hand bone query" },

    { 0xFFFF, 0x5f0f18, 0x000000, "payload global: transform rotation reader resolved via 0x3146cc (0x332fb8)" },
    { 0xFFFF, 0x5f10a8, 0x000000, "payload global: local rotation reader resolved via 0x3146cc (0x333104)" },
    { 0xFFFF, 0x5f10b8, 0x000000, "payload global: dynamic validity filter RVA resolved via 0x3146cc (0x36344c/0x31d438)" },
    { 0xFFFF, 0x5f1198, 0x000000, "payload global: optional dynamic skeleton bone RVA resolved via 0x3146cc" },
};
extern "C" const size_t g_fluorite_esp_slot_evidence_count =
    sizeof(g_fluorite_esp_slot_evidence) / sizeof(g_fluorite_esp_slot_evidence[0]);

// Exact 0x415-byte shader blob source decoded at RVA 0x51e400 by 0x3b880c
// (decoded length 0x414 + NUL at index 0x414).
extern "C" const char g_fluorite_esp_shader_source[0x415] =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "\n"
    "struct Uniforms {\n"
    "    float4x4 projectionMatrix;\n"
    "};\n"
    "\n"
    "struct VertexIn {\n"
    "    float2 position  [[attribute(0)]];\n"
    "    float2 texCoords [[attribute(1)]];\n"
    "    uchar4 color     [[attribute(2)]];\n"
    "};\n"
    "\n"
    "struct VertexOut {\n"
    "    float4 position [[position]];\n"
    "    float2 texCoords;\n"
    "    float4 color;\n"
    "};\n"
    "\n"
    "vertex VertexOut vertex_main(VertexIn in                 [[stage_in]],\n"
    "                             constant Uniforms &uniforms [[buffer(1)]]) {\n"
    "    VertexOut out;\n"
    "    out.position = uniforms.projectionMatrix * float4(in.position, 0, 1);\n"
    "    out.texCoords = in.texCoords;\n"
    "    out.color = float4(in.color) / float4(255.0);\n"
    "    return out;\n"
    "}\n"
    "\n"
    "fragment half4 fragment_main(VertexOut in [[stage_in]],\n"
    "                             texture2d<half, access::sample> texture [[texture(0)]]) {\n"
    "    constexpr sampler linearSampler(coord::normalized, min_filter::linear, mag_filter::linear, mip_filter::linear);\n"
    "    half4 texColor = texture.sample(linearSampler, in.texCoords);\n"
    "    return half4(in.color) * texColor;\n"
    "}\n";

// -----------------------------------------------------------------------------
// 2. Byte-accurate default configuration (RVA 0x5f15d8..0x5f1ab4, size 0x4dc)
// -----------------------------------------------------------------------------
static const uint64_t k_default_aim_rvas[41] = {
    0x55eabb, 0x55eac2, 0x55eac7, 0x55eacd, 0x55ead4, 0x55eadb, 0x55eadf,
    0x55eae7, 0x55eaeb, 0x55eaef, 0x55e9eb, 0x55e9eb, 0x55eaf5, 0x55eaff,
    0x55eb07, 0x55eb0f, 0x55eb16, 0x55eb1f, 0x55eb26, 0x55eb39, 0x55eb4d,
    0x55eb62, 0x55eb70, 0x55eb75, 0x55eb7a, 0x55eb7f, 0x55eb85, 0x55eb8d,
    0x55eb98, 0x55eb9e, 0x55eba2, 0x55eba6, 0x55ebaf, 0x55ebb9, 0x55ebc6,
    0x55ebd4, 0x55ebde, 0x55ebe9, 0x55ebf2, 0x55ebfc, 0x55ec06
};
static const uint64_t k_default_overlay_rvas[6] = {
    0x55ec11, 0x55ec19, 0x55ec28, 0x55ec31, 0x55ec3c, 0x55ec43
};
static_assert(sizeof(k_default_aim_rvas) / sizeof(k_default_aim_rvas[0]) == 41,
              "41 aim RVAs");

extern "C" void fluorite_aim_track_reset(FluoriteAimTrackState *state) {
    if (!state) return;
    std::memset(state, 0, sizeof(*state));
}

extern "C" void fluorite_esp_config_init_defaults(FluoriteEspConfig *cfg) {
    if (!cfg) return;
    std::memset(cfg, 0, sizeof(*cfg));

    cfg->aim_enabled = 1;
    cfg->aim_accept = 1;
    cfg->aim_mode = 1;
    cfg->gateway = 1;

    for (size_t i = 0; i < 10; ++i) {
        FluoriteEspPreset &p = cfg->presets[i];
        p.enabled = 0;
        p.flag_01 = 1;
        p.aim_mode = 1;
        p.gateway = 1;
        p.preset_color[0] = 1.0f;
        p.preset_color[1] = 1.0f;
        p.preset_color[2] = 1.0f;
        p.preset_color[3] = 1.0f;
        p.team_check = 1;
        p.flag_1d = 1;
        p.flag_1e = 0;
        p.flag_1f = 0;
        p.bone_mode = 5;
        p.score_mode = 1;
        p.target_mode = 3;
        p.fov_radius = 160.0f;
        p.max_distance = 120.0f;
        p.smoothing = 0.5f;
        p.prediction = 40.0f;
    }

    cfg->fov_radius = 160.0f;       // +0x268
    cfg->max_distance = 120.0f;     // +0x26c
    cfg->smoothing = 0.5f;          // +0x270
    cfg->prediction = 40.0f;        // +0x274
    cfg->target_mode = 3;           // +0x278
    cfg->bone_mode = 5;             // +0x27c
    cfg->score_mode = 1;            // +0x280
    cfg->flag_284 = 0;              // +0x284
    cfg->team_check = 1;            // +0x285
    cfg->flag_286 = 1;              // +0x286
    cfg->flag_287 = 0;              // +0x287
    for (size_t i = 0; i < 41; ++i) cfg->rva_aim_fns[i] = k_default_aim_rvas[i];

    cfg->overlay_enable = 1;        // +0x3d0
    cfg->draw_snapline = 0;         // +0x3d1
    cfg->draw_box = 1;              // +0x3d2
    cfg->draw_name = 1;             // +0x3d3
    cfg->draw_health = 1;           // +0x3d4
    cfg->draw_distance = 1;         // +0x3d5
    cfg->draw_skeleton = 0;         // +0x3d6
    cfg->draw_footer = 1;           // +0x3d7

    cfg->skeleton_thickness = 1.5f; // +0x3d8
    cfg->box_color = FluoriteVec4{ 1.0f, 1.0f, 1.0f, 1.0f };
    cfg->preset_color = FluoriteVec4{ 1.0f, 1.0f, 1.0f, 1.0f };
    cfg->outline_color_a = FluoriteVec4{ 1.0f, 0.0f, 0.0f, 1.0f };
    cfg->outline_color_b = FluoriteVec4{ 0.0f, 1.0f, 0.0f, 1.0f };
    cfg->skeleton_red = FluoriteVec4{ 1.0f, 0.0f, 0.0f, 1.0f };
    cfg->skeleton_green = FluoriteVec4{ 0.0f, 1.0f, 0.0f, 1.0f };
    cfg->footer_color = FluoriteVec4{ 1.0f, 0.0f, 0.0f, 1.0f };
    cfg->footer_font_size = 24.0f;  // +0x44c
    cfg->name_color = FluoriteVec4{ 1.0f, 1.0f, 1.0f, 1.0f };
    cfg->name_font_size = 12.0f;    // +0x460
    cfg->distance_color = FluoriteVec4{ 1.0f, 1.0f, 1.0f, 1.0f };
    cfg->distance_font_size = 12.0f;// +0x474

    cfg->unknown_478 = 0.0f;                            // +0x478
    cfg->aspect_ratio = fluorite_bits_to_float(0x3faaaaa8); // +0x47c
    cfg->late_update_hook_enable = 0;                   // +0x480
    cfg->reference_scale = 720.0f;                      // +0x484
    cfg->flag_488 = 0;                                  // +0x488
    cfg->flag_489 = 0;                                  // +0x489
    std::memset(cfg->_pad48a, 0, sizeof(cfg->_pad48a));
    cfg->sensitivity = fluorite_bits_to_float(0x3d3851ec); // +0x48c
    cfg->flag_490 = 1;                                  // +0x490
    cfg->fov_gate_491 = 0;                              // +0x491
    std::memset(cfg->_pad492, 0, sizeof(cfg->_pad492));
    for (size_t i = 0; i < 6; ++i) cfg->rva_overlay_fns[i] = k_default_overlay_rvas[i];
    cfg->unknown_4c8 = 0;                               // +0x4c8
    cfg->accent_color = FluoriteVec4{ 0.0f, fluorite_bits_to_float(0x3f008081), 1.0f, 1.0f };
}

extern "C" int fluorite_esp_config_validate_defaults(const FluoriteEspConfig *cfg) {
    if (!cfg) return 0;
    FluoriteEspConfig def;
    fluorite_esp_config_init_defaults(&def);
    return std::memcmp(cfg, &def, sizeof(def)) == 0 ? 1 : 0;
}

extern "C" void fluorite_esp_host_init(FluoriteEspHost *host, const FluoriteAimBridge *bridge,
                                       FluoriteEspConfig *config) {
    if (!host) return;
    std::memset(host, 0, sizeof(*host));
    if (bridge) host->bridge = *bridge;
    host->config = config;
    host->runtime_table = bridge ? bridge->runtime_table : nullptr;
    fluorite_aim_track_reset(&host->track);
    host->track_initialized = 0;
    std::memset(&host->metrics, 0, sizeof(host->metrics));
    host->metrics.frame_time = 1.0f / 60.0f;
    // 0x5f1d88/0x5f1d8c are zero in the file and runtime-initialized by the
    // __mod_init_func constructors at 0x37569c/0x378e68/0x379894/0x37cad4
    // (constants 0x4780b0 = {655,492,135,156}); verified by emulation.
    host->reference_width = 655.0f;   // bits 0x4423c000 -> 0x5f1d88
    host->reference_height = 492.0f;  // bits 0x43f60000 -> 0x5f1d8c
    host->ui_scale = 1.0f;
    host->visible_count = 0;
    host->frame_index = 0;
}

extern "C" const char *fluorite_esp_shader_source(void) {
    return g_fluorite_esp_shader_source;
}

// -----------------------------------------------------------------------------
// 3. Packed RGBA color (RVA 0x37e2f8)
// -----------------------------------------------------------------------------
static inline uint32_t fluorite_pack_channel(float v) {
    // 0x37e2f8: fmin(channel, 1.0f), then < 0 -> 0, then int(channel*255 + 0.5)
    // (signed truncation).  Keep the same float rounding order.
    float c = fminf(v, 1.0f);
    if (c < 0.0f) c = 0.0f;
    int iv = (int)(c * 255.0f + 0.5f);
    if (iv < 0) iv = 0;
    if (iv > 255) iv = 255;
    return (uint32_t)iv;
}

extern "C" uint32_t fluorite_esp_color_pack(float r, float g, float b, float a) {
    return fluorite_pack_channel(r) |
           (fluorite_pack_channel(g) << 8) |
           (fluorite_pack_channel(b) << 16) |
           (fluorite_pack_channel(a) << 24);
}

extern "C" uint32_t fluorite_esp_color_pack_v4(FluoriteVec4 c) {
    return fluorite_esp_color_pack(c.x, c.y, c.z, c.w);
}

// -----------------------------------------------------------------------------
// 4. Host/bridge accessors and documented fallback paths
// -----------------------------------------------------------------------------
static FluoriteRuntimeTable *fluorite_host_rt(FluoriteEspHost *host) {
    if (!host) return nullptr;
    FluoriteAimBridge &b = host->bridge;
    if (b.runtime_table) return b.runtime_table;
    if (b.getRuntimeTable) {
        FluoriteRuntimeTable *rt = b.getRuntimeTable(b.user);
        if (rt) return rt;
    }
    return host->runtime_table;
}

static uint64_t fluorite_host_context(FluoriteEspHost *host) {
    if (!host) return 0;
    FluoriteAimBridge &b = host->bridge;
    if (b.getContext) return b.getContext(b.user);
    return b.runtimeContext;
}

static void fluorite_host_metrics(FluoriteEspHost *host, FluoriteEspMetrics *out) {
    if (!out) return;
    std::memset(out, 0, sizeof(*out));
    if (!host) return;
    if (host->bridge.getScreenMetrics) {
        host->bridge.getScreenMetrics(host->bridge.user, out);
    } else {
        *out = host->metrics;
    }
}

static double fluorite_host_time(FluoriteEspHost *host) {
    if (host && host->bridge.getTime) return host->bridge.getTime(host->bridge.user);
    return CFAbsoluteTimeGetCurrent();
}

static uint64_t fluorite_host_resolve_unity_rva(FluoriteEspHost *host, uint64_t rva) {
    if (host && host->bridge.resolveUnityRva)
        return host->bridge.resolveUnityRva(host->bridge.user, rva);
    return 0;
}

static uint64_t fluorite_host_lookup_local(FluoriteEspHost *host, uint64_t object) {
    if (!host || !object) return 0;
    if (host->bridge.lookupLocalPlayer)
        return host->bridge.lookupLocalPlayer(host->bridge.user, object);
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (rt && rt->enabled && rt->slot_20)
        return ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_20)(object);
    return 0;
}

static bool fluorite_host_collect_entities(FluoriteEspHost *host, uint64_t object,
                                           FluoritePtrVec *out) {
    if (out) std::memset(out, 0, sizeof(*out));
    if (!host || !out) return false;
    if (host->bridge.collectEntities) {
        uint8_t ok = host->bridge.collectEntities(host->bridge.user, object, out);
        return ok != 0 || (out->begin != nullptr && out->end != out->begin);
    }
    return false;
}

static void fluorite_host_free_entities(FluoriteEspHost *host, FluoritePtrVec *vec) {
    if (!vec) return;
    if (host && host->bridge.freeEntities)
        host->bridge.freeEntities(host->bridge.user, vec);
    // Without a free callback the collector owns the allocation; never free an
    // allocation we did not make.
    vec->begin = nullptr;
    vec->end = nullptr;
    vec->cap = nullptr;
}

static uint64_t fluorite_host_read_pointer(FluoriteEspHost *host, uint64_t address) {
    if (!host || !address) return 0;
    if (host->bridge.readPointer)
        return host->bridge.readPointer(host->bridge.user, address);
    return *(const uint64_t *)(uintptr_t)address;
}

static int fluorite_host_write_pointer(FluoriteEspHost *host, uint64_t address, uint64_t value) {
    if (!host || !address) return 0;
    if (host->bridge.writePointer)
        return host->bridge.writePointer(host->bridge.user, address, value);
    *(uint64_t *)(uintptr_t)address = value;
    return 1;
}

static uint32_t fluorite_host_slot08(FluoriteEspHost *host, uint64_t obj) {
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_08 || !obj) return 0;
    return (uint32_t)((int32_t (*)(uint64_t))(uintptr_t)rt->slot_08)(obj);
}

static uint32_t fluorite_host_slot58(FluoriteEspHost *host, uint64_t obj) {
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_58 || !obj) return 0;
    return ((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_58)(obj);
}

static uint32_t fluorite_host_slot60(FluoriteEspHost *host, uint64_t obj) {
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_60 || !obj) return 0;
    return ((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_60)(obj);
}

static uint32_t fluorite_host_slot68(FluoriteEspHost *host, uint64_t obj) {
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_68 || !obj) return 0;
    return ((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_68)(obj);
}

static bool fluorite_host_filter_overlay_candidate(FluoriteEspHost *host, uint64_t candidate) {
    if (!host || !candidate) return false;
    if (host->bridge.filterOverlayCandidate)
        return host->bridge.filterOverlayCandidate(host->bridge.user, candidate) != 0;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (rt && rt->enabled && rt->slot_50)
        return ((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_50)(candidate) != 0;
    return true;
}

static bool fluorite_host_filter_entity(FluoriteEspHost *host, uint64_t local, uint64_t candidate) {
    if (!host || !host->config || !candidate) return false;
    if (host->bridge.filterEntity)
        return host->bridge.filterEntity(host->bridge.user, local, candidate) != 0;

    // Reconstructed fallback from 0x31d12c using only runtime-table slots that
    // are present and documented.
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled) return false;
    if (candidate == local) return false;

    if (rt->slot_08) {
        int32_t state = (int32_t)((int64_t (*)(uint64_t))(uintptr_t)rt->slot_08)(candidate);
        if (state < 1 && host->config->flag_286 == 0) return false;
    }
    if (host->config->flag_286 == 0 && rt->slot_60) {
        if (((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_60)(candidate) != 0) return false;
    }
    if (rt->slot_58) {
        if ((((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_58)(candidate) & 1u) != 0) return false;
    }
    if (host->config->team_check != 0) {
        uint32_t flag = 0;
        if (host->bridge.isTeamFlag)
            flag = host->bridge.isTeamFlag(host->bridge.user, candidate);
        if ((flag & 1u) == 0) return false;
    }
    if (host->config->flag_287 != 0) {
        uint32_t flags = 0;
        if (host->bridge.resolveDynamicFlags)
            flags = host->bridge.resolveDynamicFlags(host->bridge.user, 0, candidate);
        if ((flags & 1u) != 0) return false;
    }
    return true;
}

static uint32_t fluorite_host_is_team_flag(FluoriteEspHost *host, uint64_t object) {
    if (!host || !object) return 0;
    if (host->bridge.isTeamFlag)
        return host->bridge.isTeamFlag(host->bridge.user, object);
    return 0;
}

static bool fluorite_host_get_bone_position(FluoriteEspHost *host, uint64_t entity,
                                            int32_t bone_mode, FluoriteVec3 *out) {
    if (out) *out = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    if (!host || !entity || !out) return false;
    if (host->bridge.getBonePosition)
        return host->bridge.getBonePosition(host->bridge.user, entity, bone_mode, out) != 0;
    return false;
}

static uint32_t fluorite_host_dynamic_flags(FluoriteEspHost *host, uint32_t which,
                                            uint64_t candidate) {
    if (!host || !candidate) return 0;
    if (host->bridge.resolveDynamicFlags)
        return host->bridge.resolveDynamicFlags(host->bridge.user, which, candidate);
    return 0;
}

static const char *fluorite_host_entity_name(FluoriteEspHost *host, uint64_t entity,
                                             char *buffer, size_t capacity) {
    if (!host || !entity || !buffer || capacity == 0) return nullptr;
    buffer[0] = '\0';
    if (host->bridge.getEntityName) {
        const char *name = host->bridge.getEntityName(host->bridge.user, entity, buffer, capacity);
        if (name && name[0]) return name;
        if (buffer[0]) return buffer;
    }
    return nullptr;
}

static void fluorite_host_feature_tick(FluoriteEspHost *host, uint64_t local, uint64_t target) {
    if (host && host->bridge.featureTick)
        host->bridge.featureTick(host->bridge.user, local, target);
}

// -----------------------------------------------------------------------------
// 5. Position/rotation/projection helpers (RVAs 0x316374, 0x315ac8, 0x315e8c,
//    0x3156d0, 0x314d84, 0x3151b4)
// -----------------------------------------------------------------------------
static FluoriteVec3 fluorite_slot30_vec3(FluoriteRuntimeTable *rt, uint64_t obj) {
    if (!rt || !rt->enabled || !rt->slot_30 || !obj)
        return fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    return ((FluoriteVec3 (*)(uint64_t))(uintptr_t)rt->slot_30)(obj);
}

// RVA 0x316374: inner = *(uint64_t *)obj; slot_30(inner).
extern "C" FluoriteVec3 fluorite_aim_read_position(FluoriteEspHost *host, uint64_t obj) {
    FluoriteVec3 zero = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    if (!host || !obj) return zero;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_30) return zero;
    uint64_t inner = fluorite_host_read_pointer(host, obj);
    if (inner == 0) return zero;
    return fluorite_slot30_vec3(rt, inner);
}

// RVA 0x315ac8: requires rt->enabled, slot_38 and slot_30; transform =
// slot_38(obj), then returns slot_30(transform) (zero if transform is null).
// Verified by emulation: no direct slot_30(obj) path and no fallback when
// slot_38 is absent.
static FluoriteVec3 fluorite_get_entity_pos(FluoriteEspHost *host, uint64_t obj) {
    FluoriteVec3 zero = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    if (!host || !obj) return zero;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_38 || !rt->slot_30) return zero;
    uint64_t tf = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_38)(obj);
    if (!tf) return zero;
    return fluorite_slot30_vec3(rt, tf);
}

// RVA 0x315e8c: requires rt->enabled, slot_28 and slot_30; transform =
// slot_28(obj), then returns slot_30(transform) (zero if transform is null).
// Verified by emulation: no direct slot_30(obj) fallback when slot_28 is null.
static FluoriteVec3 fluorite_get_entity_pos_alt(FluoriteEspHost *host, uint64_t obj) {
    FluoriteVec3 zero = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    if (!host || !obj) return zero;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_28 || !rt->slot_30) return zero;
    uint64_t tf = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_28)(obj);
    if (!tf) return zero;
    return fluorite_slot30_vec3(rt, tf);
}

// RVA 0x3156d0: bone_fn(entity) -> slot_30(object).
static FluoriteVec3 fluorite_get_bone_with_fn(FluoriteEspHost *host, uint64_t entity,
                                              uint64_t bone_fn) {
    FluoriteVec3 zero = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    if (!host || !entity || !bone_fn) return zero;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_30) return zero;
    uint64_t obj = ((uint64_t (*)(uint64_t))(uintptr_t)bone_fn)(entity);
    if (!obj) return zero;
    return fluorite_slot30_vec3(rt, obj);
}

static FluoriteVec2 fluorite_project_impl(FluoriteEspHost *host, FluoriteVec3 world,
                                          uint8_t *flag) {
    FluoriteVec2 zero = { 0.0f, 0.0f };
    if (flag) *flag = 0;
    if (!host) return zero;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_40 || !rt->slot_48) return zero;
    uint64_t cam = ((uint64_t (*)(void))(uintptr_t)rt->slot_40)();
    if (!cam) return zero;
    FluoriteVec3 vp = ((FluoriteVec3 (*)(uint64_t, FluoriteVec3))(uintptr_t)rt->slot_48)(cam, world);
    if (flag) *flag = (vp.z > 1.0f) ? 1 : 0;
    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    float w = (float)(int32_t)m.width;
    float h = (float)(int32_t)m.height;
    FluoriteVec2 out = { vp.x * w, h - vp.y * h };
    return out;
}

static FluoriteVec2 fluorite_project_world(FluoriteEspHost *host, FluoriteVec3 world) {
    return fluorite_project_impl(host, world, nullptr);
}

static FluoriteVec2 fluorite_project_world_flag(FluoriteEspHost *host, FluoriteVec3 world,
                                                uint8_t *flag) {
    return fluorite_project_impl(host, world, flag);
}

// -----------------------------------------------------------------------------
// 6. Dynamic draw-list (opaque C API around internal C++ storage)
// -----------------------------------------------------------------------------
enum FluoriteDrawCommandType {
    FluoriteDrawCommandGeometry = 0,
    FluoriteDrawCommandText = 1
};

struct FluoriteDrawCommand {
    int type = FluoriteDrawCommandGeometry;

    // Geometry command: ranges into FluoriteDrawList::vertices/indices.
    size_t vertex_start = 0;
    size_t vertex_count = 0;
    size_t index_start = 0;
    size_t index_count = 0;

    // Text command.
    std::string text;
    float x = 0.0f;
    float y = 0.0f;
    float font_size = 0.0f;
    uint32_t color = 0;
    int anchor = FluoriteTextAnchorTopLeft;
};

struct FluoriteDrawList {
    std::vector<FluoriteDrawVertex> vertices;
    std::vector<uint32_t> indices;
    std::vector<FluoriteDrawCommand> commands;
    // Original context +0x30: bit0 = AA, bit2 gates the complex AA fill path.
    uint32_t flags = 1;
};

static inline void fluorite_dl_push_vertex(FluoriteDrawList *dl, float x, float y,
                                           float u, float v, uint32_t color) {
    FluoriteDrawVertex vert;
    vert.x = x;
    vert.y = y;
    vert.u = u;
    vert.v = v;
    vert.color = color;
    dl->vertices.push_back(vert);
}

static inline void fluorite_dl_push_index(FluoriteDrawList *dl, uint32_t idx) {
    dl->indices.push_back(idx);
}

static void fluorite_dl_add_geometry_command(FluoriteDrawList *dl,
                                             size_t vstart, size_t vcount,
                                             size_t istart, size_t icount) {
    if (!dl || icount == 0) return;
    FluoriteDrawCommand cmd;
    cmd.type = FluoriteDrawCommandGeometry;
    cmd.vertex_start = vstart;
    cmd.vertex_count = vcount;
    cmd.index_start = istart;
    cmd.index_count = icount;
    dl->commands.push_back(std::move(cmd));
}

extern "C" FluoriteDrawList *fluorite_drawlist_create(void) {
    FluoriteDrawList *dl = new (std::nothrow) FluoriteDrawList();
    return dl;
}

extern "C" void fluorite_drawlist_destroy(FluoriteDrawList *dl) {
    delete dl;
}

extern "C" void fluorite_drawlist_reset(FluoriteDrawList *dl) {
    if (!dl) return;
    dl->vertices.clear();
    dl->indices.clear();
    dl->commands.clear();
}

extern "C" void fluorite_drawlist_set_aa(FluoriteDrawList *dl, int enabled) {
    if (!dl) return;
    if (enabled) dl->flags |= 1u;
    else dl->flags &= ~1u;
}

extern "C" int fluorite_drawlist_aa_enabled(const FluoriteDrawList *dl) {
    return (dl && (dl->flags & 1u)) ? 1 : 0;
}

extern "C" size_t fluorite_drawlist_vertex_count(const FluoriteDrawList *dl) {
    return dl ? dl->vertices.size() : 0;
}

extern "C" size_t fluorite_drawlist_index_count(const FluoriteDrawList *dl) {
    return dl ? dl->indices.size() : 0;
}

extern "C" size_t fluorite_drawlist_command_count(const FluoriteDrawList *dl) {
    return dl ? dl->commands.size() : 0;
}

// Non-AA polyline path of RVA 0x395ccc: emits one 4-vertex quad per segment with
// no joins, indices [0,1,2,0,2,3].  Handles both open and closed lists.
static void fluorite_dl_polyline_impl(FluoriteDrawList *dl, const FluoriteVec2 *points,
                                      int count, uint32_t color, int closed,
                                      float thickness) {
    if (!dl || !points) return;
    if (count < 2) return;
    if ((color >> 24) == 0) return;

    int segment_count = closed ? count : (count - 1);
    float half_t = thickness * 0.5f;

    for (int i = 0; i < segment_count; ++i) {
        int j = (i + 1 < count) ? (i + 1) : 0;
        FluoriteVec2 p0 = points[i];
        FluoriteVec2 p1 = points[j];

        float dx = p1.x - p0.x;
        float dy = p1.y - p0.y;
        float len2 = dx * dx + dy * dy;
        if (len2 > 0.0f) {
            float inv = 1.0f / std::sqrt(len2);
            dx *= inv;
            dy *= inv;
        }
        float ox = dx * half_t;
        float oy = dy * half_t;

        size_t vstart = dl->vertices.size();
        size_t istart = dl->indices.size();
        uint32_t base = (uint32_t)vstart;
        fluorite_dl_push_vertex(dl, p0.x + oy, p0.y - ox, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, p1.x + oy, p1.y - ox, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, p1.x - oy, p1.y + ox, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, p0.x - oy, p0.y + ox, 0.0f, 0.0f, color);
        fluorite_dl_push_index(dl, base + 0);
        fluorite_dl_push_index(dl, base + 1);
        fluorite_dl_push_index(dl, base + 2);
        fluorite_dl_push_index(dl, base + 0);
        fluorite_dl_push_index(dl, base + 2);
        fluorite_dl_push_index(dl, base + 3);
        fluorite_dl_add_geometry_command(dl, vstart, 4, istart, 6);
    }
}

extern "C" void fluorite_drawlist_polyline(FluoriteDrawList *dl, const FluoriteVec2 *points,
                                           int count, uint32_t color, int closed,
                                           float thickness) {
    fluorite_dl_polyline_impl(dl, points, count, color, closed, thickness);
}

// RVA 0x397638: adds (0.5, 0.5) to both endpoints and forwards to 0x395ccc.
extern "C" void fluorite_drawlist_line(FluoriteDrawList *dl, FluoriteVec2 p1, FluoriteVec2 p2,
                                       uint32_t color, float thickness) {
    if (!dl) return;
    if ((color >> 24) == 0) return;
    FluoriteVec2 pts[2];
    pts[0] = FluoriteVec2{ p1.x + 0.5f, p1.y + 0.5f };
    pts[1] = FluoriteVec2{ p2.x + 0.5f, p2.y + 0.5f };
    fluorite_dl_polyline_impl(dl, pts, 2, color, 0, thickness);
}

// Rounded rectangle perimeter point generation (0x397268 / 0x396d64 / 0x396b44).
// corner flags follow the original 0x10 TL / 0x20 TR / 0x40 BL / 0x80 BR layout.
static void fluorite_dl_generate_rect_points(const FluoriteVec2 &pmin, const FluoriteVec2 &pmax,
                                             float rounding, int flags,
                                             std::vector<FluoriteVec2> *out) {
    out->clear();
    if (rounding < 0.5f || (flags & 0x1f0) == 0x100) {
        out->push_back(FluoriteVec2{ pmin.x, pmin.y });
        out->push_back(FluoriteVec2{ pmax.x, pmin.y });
        out->push_back(FluoriteVec2{ pmax.x, pmax.y });
        out->push_back(FluoriteVec2{ pmin.x, pmax.y });
        return;
    }

    int cf = flags & 0x1f0;
    if (cf == 0) cf = 0xf0;

    float w = fabsf(pmax.x - pmin.x);
    float h = fabsf(pmax.y - pmin.y);
    float limit = std::min(w, h) * 0.5f - 1.0f;
    float r = rounding;
    if (limit < 0.0f) limit = 0.0f;
    if (r > limit) r = limit;

    float r_tl = (cf & 0x10) ? r : 0.0f;
    float r_tr = (cf & 0x20) ? r : 0.0f;
    float r_bl = (cf & 0x40) ? r : 0.0f;
    float r_br = (cf & 0x80) ? r : 0.0f;

    struct Corner {
        FluoriteVec2 center;
        float radius;
        int start_seg;
        int end_seg;
    };
    Corner corners[4] = {
        { FluoriteVec2{ pmin.x + r_tl, pmin.y + r_tl }, r_tl, 6, 9 },
        { FluoriteVec2{ pmax.x - r_tr, pmin.y + r_tr }, r_tr, 9, 12 },
        { FluoriteVec2{ pmax.x - r_br, pmax.y - r_br }, r_br, 0, 3 },
        { FluoriteVec2{ pmin.x + r_bl, pmax.y - r_bl }, r_bl, 3, 6 },
    };

    const float kPi = 3.14159265358979323846f;
    for (int c = 0; c < 4; ++c) {
        const Corner &co = corners[c];
        if (co.radius < 0.5f) {
            out->push_back(FluoriteVec2{ co.center.x, co.center.y });
            continue;
        }
        const int segments = co.end_seg - co.start_seg; // 3 segments per corner
        for (int i = 0; i <= segments; ++i) {
            float t = (float)i / (float)segments;
            float deg = 30.0f * (float)co.start_seg +
                        30.0f * (float)(co.end_seg - co.start_seg) * t;
            float theta = deg * (kPi / 180.0f);
            out->push_back(FluoriteVec2{
                co.center.x + co.radius * cosf(theta),
                co.center.y + co.radius * sinf(theta)
            });
        }
    }
}

// RVA 0x397878: basic 4-vertex quad when rounding<0.5 or flags&0x1f0==0x100,
// otherwise generated rounded perimeter filled as a triangle fan.
extern "C" void fluorite_drawlist_rect_fill(FluoriteDrawList *dl, FluoriteVec2 pmin,
                                            FluoriteVec2 pmax, uint32_t color,
                                            float rounding, int flags) {
    if (!dl) return;
    if ((color >> 24) == 0) return;

    if (rounding < 0.5f || (flags & 0x1f0) == 0x100) {
        size_t vstart = dl->vertices.size();
        size_t istart = dl->indices.size();
        uint32_t base = (uint32_t)vstart;
        fluorite_dl_push_vertex(dl, pmin.x, pmin.y, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, pmax.x, pmin.y, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, pmax.x, pmax.y, 0.0f, 0.0f, color);
        fluorite_dl_push_vertex(dl, pmin.x, pmax.y, 0.0f, 0.0f, color);
        fluorite_dl_push_index(dl, base + 0);
        fluorite_dl_push_index(dl, base + 1);
        fluorite_dl_push_index(dl, base + 2);
        fluorite_dl_push_index(dl, base + 2);
        fluorite_dl_push_index(dl, base + 0);
        fluorite_dl_push_index(dl, base + 3);
        fluorite_dl_add_geometry_command(dl, vstart, 4, istart, 6);
        return;
    }

    std::vector<FluoriteVec2> pts;
    fluorite_dl_generate_rect_points(pmin, pmax, rounding, flags, &pts);
    if (pts.size() < 3) return;
    size_t vstart = dl->vertices.size();
    size_t istart = dl->indices.size();
    uint32_t base = (uint32_t)vstart;
    for (const FluoriteVec2 &p : pts)
        fluorite_dl_push_vertex(dl, p.x, p.y, 0.0f, 0.0f, color);
    for (size_t i = 1; i + 1 < pts.size(); ++i) {
        fluorite_dl_push_index(dl, base + 0);
        fluorite_dl_push_index(dl, base + (uint32_t)i);
        fluorite_dl_push_index(dl, base + (uint32_t)(i + 1));
    }
    fluorite_dl_add_geometry_command(dl, vstart, pts.size(), istart, dl->indices.size() - istart);
}

// RVA 0x3977bc: generates rectangle perimeter and emits closed polyline.
extern "C" void fluorite_drawlist_rect_stroke(FluoriteDrawList *dl, FluoriteVec2 pmin,
                                              FluoriteVec2 pmax, uint32_t color,
                                              float rounding, float thickness, int flags) {
    if (!dl) return;
    if ((color >> 24) == 0) return;

    bool aa = (dl->flags & 1u) != 0;
    float min_delta = 0.5f;
    float max_delta = aa ? -0.49f : -0.5f;
    FluoriteVec2 a = { pmin.x + min_delta, pmin.y + min_delta };
    FluoriteVec2 b = { pmax.x + max_delta, pmax.y + max_delta };

    std::vector<FluoriteVec2> pts;
    fluorite_dl_generate_rect_points(a, b, rounding, flags, &pts);
    if (pts.size() < 2) return;
    fluorite_dl_polyline_impl(dl, pts.data(), (int)pts.size(), color, 1, thickness);
}

// RVA 0x397e78: radius < 0.5 or alpha == 0 returns early.  Positive segments
// generate n = clamp(segments,3,512) points at i*2*pi/n around center; then
// draw a closed polyline of thickness `thickness` at radius-0.5.
extern "C" void fluorite_drawlist_circle(FluoriteDrawList *dl, FluoriteVec2 center,
                                         uint32_t color, int segments, float radius,
                                         float thickness) {
    if (!dl) return;
    if (radius < 0.5f) return;
    if ((color >> 24) == 0) return;

    std::vector<FluoriteVec2> pts;
    if (segments > 0) {
        int n = segments;
        if (n > 512) n = 512;
        if (n < 3) n = 3;
        pts.reserve((size_t)n);
        const float two_pi = 6.28318530717958647692f;
        for (int i = 0; i < n; ++i) {
            float theta = ((float)i / (float)n) * two_pi;
            pts.push_back(FluoriteVec2{
                center.x + (radius - 0.5f) * cosf(theta),
                center.y + (radius - 0.5f) * sinf(theta)
            });
        }
    } else {
        // Automatic segment count path (0x396850 uses ~0x30 segments); n-1
        // adjustment is modelled with 48 segments.
        const int n = 48;
        const float two_pi = 6.28318530717958647692f;
        pts.reserve((size_t)(n - 1));
        for (int i = 0; i < n - 1; ++i) {
            float theta = ((float)i / (float)(n - 1)) * two_pi;
            pts.push_back(FluoriteVec2{
                center.x + (radius - 0.5f) * cosf(theta),
                center.y + (radius - 0.5f) * sinf(theta)
            });
        }
    }
    if (pts.size() >= 2)
        fluorite_dl_polyline_impl(dl, pts.data(), (int)pts.size(), color, 1, thickness);
}

// Text emit commands are stored ordered alongside geometry; CoreText sizes and
// rasterization happen in the Metal renderer (or measure API).
static void fluorite_dl_add_text_command(FluoriteDrawList *dl, const char *text,
                                         float x, float y, float font_size,
                                         uint32_t color, int anchor) {
    if (!dl || !text || !text[0]) return;
    if ((color >> 24) == 0) return;
    FluoriteDrawCommand cmd;
    cmd.type = FluoriteDrawCommandText;
    cmd.text = text;
    cmd.x = x;
    cmd.y = y;
    cmd.font_size = font_size;
    cmd.color = color;
    cmd.anchor = anchor;
    dl->commands.push_back(std::move(cmd));
}

// RVA 0x363f4c: label helper positions final quad with
// top-left = (x - 0.5*textWidth, y - textHeight + 4.0).
extern "C" void fluorite_drawlist_text(FluoriteDrawList *dl, const char *text, float x, float y,
                                       float font_size, float r, float g, float b, float a) {
    uint32_t color = fluorite_esp_color_pack(r, g, b, a);
    fluorite_dl_add_text_command(dl, text, x, y, font_size, color,
                                 FluoriteTextAnchorCenterBottomPlus4);
}

// RVA 0x310544-style top-left text helper.
extern "C" void fluorite_drawlist_text_top_left(FluoriteDrawList *dl, const char *text,
                                                float x, float y, float font_size,
                                                uint32_t color) {
    fluorite_dl_add_text_command(dl, text, x, y, font_size, color,
                                 FluoriteTextAnchorTopLeft);
}

// -----------------------------------------------------------------------------
// 7. CoreText measurement + glyph rasterization
// -----------------------------------------------------------------------------
struct FluoriteTextBitmap {
    int width = 0;
    int height = 0;
    std::vector<uint8_t> pixels; // premultiplied RGBA8 (white coverage)
};

// Creates a CTLine at fontSize*scale and reports pixel/point dimensions.
// Pixel size = ceil(width)+2 x ceil(ascent+descent)+2 (1px padding on each side).
static bool fluorite_ct_make_line(const char *text, float font_size, float scale,
                                  CTLineRef *out_line, int *out_pw, int *out_ph,
                                  float *out_point_w, float *out_point_h,
                                  CGFloat *out_ascent, CGFloat *out_descent) {
    if (out_line) *out_line = NULL;
    if (out_pw) *out_pw = 0;
    if (out_ph) *out_ph = 0;
    if (out_point_w) *out_point_w = 0.0f;
    if (out_point_h) *out_point_h = 0.0f;
    if (out_ascent) *out_ascent = 0.0;
    if (out_descent) *out_descent = 0.0;
    if (!text || !text[0] || !(font_size > 0.0f)) return false;
    if (!(scale > 0.0f)) scale = 1.0f;

    CFStringRef cf_text = CFStringCreateWithCString(kCFAllocatorDefault, text,
                                                    kCFStringEncodingUTF8);
    if (!cf_text) return false;

    CGFloat scaled_size = (CGFloat)font_size * (CGFloat)scale;
    CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, scaled_size, NULL);
    if (!font) font = CTFontCreateWithName(CFSTR("Helvetica"), scaled_size, NULL);
    if (!font) {
        CFRelease(cf_text);
        return false;
    }

    const void *keys[1] = { kCTFontAttributeName };
    const void *values[1] = { font };
    CFDictionaryRef attrs = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 1,
                                               &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    if (!attrs) {
        CFRelease(font);
        CFRelease(cf_text);
        return false;
    }
    CFAttributedStringRef attr = CFAttributedStringCreate(kCFAllocatorDefault, cf_text, attrs);
    CFRelease(attrs);
    CFRelease(font);
    CFRelease(cf_text);
    if (!attr) return false;

    CTLineRef line = CTLineCreateWithAttributedString(attr);
    CFRelease(attr);
    if (!line) return false;

    CGFloat ascent = 0.0, descent = 0.0, leading = 0.0;
    double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    if (!(width >= 0.0) || !std::isfinite(width)) {
        CFRelease(line);
        return false;
    }
    if (!std::isfinite((double)ascent) || ascent < 0.0) ascent = 0.0;
    if (!std::isfinite((double)descent) || descent < 0.0) descent = 0.0;

    int pw = (int)std::ceil(width) + 2;
    int ph = (int)std::ceil((double)ascent + (double)descent) + 2;
    if (ph < 1) ph = 1;
    if (pw < 1) pw = 1;
    for (int i = 0; i < 8; ++i) (void)i; // no-op; keeps arithmetic explicit

    if (out_pw) *out_pw = pw;
    if (out_ph) *out_ph = ph;
    if (out_point_w) *out_point_w = (float)pw / scale;
    if (out_point_h) *out_point_h = (float)ph / scale;
    if (out_ascent) *out_ascent = ascent;
    if (out_descent) *out_descent = descent;
    *out_line = line;
    return true;
}

static bool fluorite_coretext_measure(const char *text, float font_size, float scale,
                                      float *out_point_w, float *out_point_h) {
    if (out_point_w) *out_point_w = 0.0f;
    if (out_point_h) *out_point_h = 0.0f;
    CTLineRef line = NULL;
    int pw = 0, ph = 0;
    float ptw = 0.0f, pth = 0.0f;
    CGFloat ascent = 0.0, descent = 0.0;
    if (!fluorite_ct_make_line(text, font_size, scale, &line, &pw, &ph,
                               &ptw, &pth, &ascent, &descent))
        return false;
    if (line) CFRelease(line);
    if (out_point_w) *out_point_w = ptw;
    if (out_point_h) *out_point_h = pth;
    return true;
}

static bool fluorite_coretext_rasterize(const char *text, float font_size, float scale,
                                        FluoriteTextBitmap *out) {
    if (!out) return false;
    out->width = 0;
    out->height = 0;
    out->pixels.clear();
    if (!(scale > 0.0f)) scale = 1.0f;

    CTLineRef line = NULL;
    int pw = 0, ph = 0;
    float ptw = 0.0f, pth = 0.0f;
    CGFloat ascent = 0.0, descent = 0.0;
    if (!fluorite_ct_make_line(text, font_size, scale, &line, &pw, &ph,
                               &ptw, &pth, &ascent, &descent))
        return false;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    if (!cs) {
        if (line) CFRelease(line);
        return false;
    }
    CGContextRef ctx = CGBitmapContextCreate(NULL, (size_t)pw, (size_t)ph, 8,
                                             (size_t)pw * 4, cs,
                                             kCGImageAlphaPremultipliedLast |
                                             kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        if (line) CFRelease(line);
        return false;
    }

    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
    // Default bottom-left Core Graphics coordinate space (no CTM flip): baseline
    // at x=1, y=1+descent; row 0 in memory is the glyph top for our UV layout.
    CGContextSetTextPosition(ctx, 1.0, 1.0 + (double)descent);
    CTLineDraw(line, ctx);

    const uint8_t *data = (const uint8_t *)CGBitmapContextGetData(ctx);
    if (!data) {
        CGContextRelease(ctx);
        CFRelease(line);
        return false;
    }
    out->width = pw;
    out->height = ph;
    out->pixels.resize((size_t)pw * (size_t)ph * 4);
    std::memcpy(out->pixels.data(), data, out->pixels.size());

    CGContextRelease(ctx);
    CFRelease(line);
    return true;
}

extern "C" void fluorite_drawlist_measure_text(const char *text, float font_size,
                                               float *out_width, float *out_height) {
    float w = 0.0f, h = 0.0f;
    fluorite_coretext_measure(text, font_size, 1.0f, &w, &h);
    if (out_width) *out_width = w;
    if (out_height) *out_height = h;
}

// -----------------------------------------------------------------------------
// 8. Metal renderer (pure Metal, no ImGui) + MTKView delegate
// -----------------------------------------------------------------------------
struct FluoriteMetalVertex {
    float x, y;
    float u, v;
    uint8_t r, g, b, a;
    uint8_t pad[4];
};
static_assert(sizeof(FluoriteMetalVertex) == 24, "Metal vertex stride");
static_assert(offsetof(FluoriteMetalVertex, r) == 16, "Metal vertex color offset");

static inline FluoriteMetalVertex fluorite_make_metal_vertex(float x, float y, float u, float v,
                                                             uint32_t color) {
    uint32_t rc = color & 0xffu;
    uint32_t gc = (color >> 8) & 0xffu;
    uint32_t bc = (color >> 16) & 0xffu;
    uint32_t ac = (color >> 24) & 0xffu;
    auto premul = [ac](uint32_t c) -> uint8_t {
        float f = ((float)c * (float)ac) / 255.0f;
        int iv = (int)(f + 0.5f);
        if (iv < 0) iv = 0;
        if (iv > 255) iv = 255;
        return (uint8_t)iv;
    };
    FluoriteMetalVertex vert;
    vert.x = x; vert.y = y; vert.u = u; vert.v = v;
    vert.r = premul(rc);
    vert.g = premul(gc);
    vert.b = premul(bc);
    vert.a = (uint8_t)ac;
    vert.pad[0] = vert.pad[1] = vert.pad[2] = vert.pad[3] = 0;
    return vert;
}

@interface FluoriteTextCacheEntry : NSObject
@property (nonatomic, strong) id<MTLTexture> texture;
@property (nonatomic, assign) int pixelWidth;
@property (nonatomic, assign) int pixelHeight;
@property (nonatomic, assign) float pointWidth;
@property (nonatomic, assign) float pointHeight;
@end

@implementation FluoriteTextCacheEntry
@end

@interface FluoriteEspRenderer ()
@property (nonatomic, strong, readwrite) id<MTLDevice> device;
@property (nonatomic, assign, readwrite) MTLPixelFormat pixelFormat;
@property (nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property (nonatomic, strong) id<MTLRenderPipelineState> pipelineState;
@property (nonatomic, strong) id<MTLTexture> whiteTexture;
@property (nonatomic, strong) NSMutableDictionary<NSString *, FluoriteTextCacheEntry *> *textCache;
@end

@implementation FluoriteEspRenderer

- (void)fluorite_buildPipeline {
    self.pipelineState = nil;
    if (!self.device) return;
    NSError *err = nil;
    NSString *src = [NSString stringWithUTF8String:g_fluorite_esp_shader_source];
    id<MTLLibrary> library = [self.device newLibraryWithSource:src options:nil error:&err];
    if (!library) {
        NSLog(@"FluoriteEspRenderer shader compile failed: %@", err);
        return;
    }
    id<MTLFunction> vs = [library newFunctionWithName:@"vertex_main"];
    id<MTLFunction> fs = [library newFunctionWithName:@"fragment_main"];
    if (!vs || !fs) return;

    MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
    vd.attributes[0].format = MTLVertexFormatFloat2;
    vd.attributes[0].offset = 0;
    vd.attributes[0].bufferIndex = 0;
    vd.attributes[1].format = MTLVertexFormatFloat2;
    vd.attributes[1].offset = 8;
    vd.attributes[1].bufferIndex = 0;
    vd.attributes[2].format = MTLVertexFormatUChar4;
    vd.attributes[2].offset = 16;
    vd.attributes[2].bufferIndex = 0;
    vd.layouts[0].stride = sizeof(FluoriteMetalVertex);
    vd.layouts[0].stepFunction = MTLVertexStepFunctionPerVertex;
    vd.layouts[0].stepRate = 1;

    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = vs;
    pd.fragmentFunction = fs;
    pd.vertexDescriptor = vd;
    pd.colorAttachments[0].pixelFormat = self.pixelFormat;
    pd.colorAttachments[0].blendingEnabled = YES;
    pd.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
    pd.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
    pd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
    pd.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    pd.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
    pd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

    self.pipelineState = [self.device newRenderPipelineStateWithDescriptor:pd error:&err];
    if (!self.pipelineState)
        NSLog(@"FluoriteEspRenderer pipeline failed: %@", err);
}

- (void)fluorite_createWhiteTexture {
    self.whiteTexture = nil;
    if (!self.device) return;
    MTLTextureDescriptor *td =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                           width:1
                                                          height:1
                                                       mipmapped:NO];
    td.usage = MTLTextureUsageShaderRead;
    td.storageMode = MTLStorageModeShared;
    self.whiteTexture = [self.device newTextureWithDescriptor:td];
    if (!self.whiteTexture) return;
    const uint8_t white[4] = { 255, 255, 255, 255 };
    [self.whiteTexture replaceRegion:MTLRegionMake2D(0, 0, 1, 1)
                         mipmapLevel:0
                           withBytes:white
                         bytesPerRow:4];
}

- (instancetype)initWithDevice:(id<MTLDevice>)device
                   pixelFormat:(MTLPixelFormat)pixelFormat {
    self = [super init];
    if (!self) return nil;
    self.device = device;
    self.pixelFormat = pixelFormat;
    self.textScale = 1.0f;
    self.commandQueue = [device newCommandQueue];
    self.textCache = [NSMutableDictionary dictionary];
    [self fluorite_buildPipeline];
    [self fluorite_createWhiteTexture];
    return self;
}

- (FluoriteTextCacheEntry *)fluorite_textEntryForText:(const std::string &)text
                                             fontSize:(float)fontSize
                                                scale:(float)scale {
    if (!(scale > 0.0f)) scale = 1.0f;
    if (!(fontSize > 0.0f)) return nil;
    NSString *textKey = [NSString stringWithUTF8String:text.c_str()];
    if (!textKey) return nil;
    NSString *key = [NSString stringWithFormat:@"%.5f|%.5f|%@", fontSize, scale, textKey];
    FluoriteTextCacheEntry *entry = self.textCache[key];
    if (entry) return entry;

    FluoriteTextBitmap bitmap;
    if (!fluorite_coretext_rasterize(text.c_str(), fontSize, scale, &bitmap))
        return nil;
    if (bitmap.width <= 0 || bitmap.height <= 0 || bitmap.pixels.empty())
        return nil;

    MTLTextureDescriptor *td =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                           width:(NSUInteger)bitmap.width
                                                          height:(NSUInteger)bitmap.height
                                                       mipmapped:NO];
    td.usage = MTLTextureUsageShaderRead;
    td.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [self.device newTextureWithDescriptor:td];
    if (!texture) return nil;
    [texture replaceRegion:MTLRegionMake2D(0, 0, (NSUInteger)bitmap.width,
                                          (NSUInteger)bitmap.height)
               mipmapLevel:0
                 withBytes:bitmap.pixels.data()
               bytesPerRow:(NSUInteger)bitmap.width * 4];

    entry = [FluoriteTextCacheEntry new];
    entry.texture = texture;
    entry.pixelWidth = bitmap.width;
    entry.pixelHeight = bitmap.height;
    entry.pointWidth = (float)bitmap.width / scale;
    entry.pointHeight = (float)bitmap.height / scale;
    self.textCache[key] = entry;
    return entry;
}

- (void)renderDrawList:(FluoriteDrawList *)drawList
          viewportSize:(CGSize)viewportSize
          backingScale:(CGFloat)backingScale
        renderPassDesc:(MTLRenderPassDescriptor *)renderPassDesc
              drawable:(id<CAMetalDrawable>)drawable {
    if (!drawList) return;
    if (!(viewportSize.width > 0.0 && viewportSize.height > 0.0)) return;
    if (!self.device || !self.commandQueue || !self.pipelineState) return;
    float scale = (float)backingScale;
    if (!(scale > 0.0f)) scale = 1.0f;

    MTLRenderPassDescriptor *pass = renderPassDesc;
    if (!pass) {
        if (!drawable) return;
        pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = drawable.texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    } else if (pass.colorAttachments[0].texture == nil && drawable) {
        pass.colorAttachments[0].texture = drawable.texture;
    }
    if (pass.colorAttachments[0].texture == nil) return;

    std::vector<FluoriteMetalVertex> metal_vertices;
    std::vector<uint32_t> metal_indices;
    struct DrawOp {
        NSUInteger indexOffset;
        NSUInteger indexCount;
        void *texture;
    };
    std::vector<DrawOp> ops;
    void *white_tex = (__bridge void *)self.whiteTexture;

    for (const FluoriteDrawCommand &cmd : drawList->commands) {
        if (cmd.type == FluoriteDrawCommandGeometry) {
            if (cmd.index_count == 0 || cmd.vertex_count == 0) continue;
            if (cmd.vertex_start + cmd.vertex_count > drawList->vertices.size()) continue;
            if (cmd.index_start + cmd.index_count > drawList->indices.size()) continue;
            size_t base_v = metal_vertices.size();
            for (size_t i = 0; i < cmd.vertex_count; ++i) {
                const FluoriteDrawVertex &dv = drawList->vertices[cmd.vertex_start + i];
                metal_vertices.push_back(fluorite_make_metal_vertex(
                    dv.x, dv.y, dv.u, dv.v, dv.color));
            }
            NSUInteger idx_off = metal_indices.size();
            for (size_t i = 0; i < cmd.index_count; ++i) {
                uint32_t gi = drawList->indices[cmd.index_start + i];
                uint32_t rel = (gi >= (uint32_t)cmd.vertex_start)
                    ? (gi - (uint32_t)cmd.vertex_start) : 0u;
                if (rel >= cmd.vertex_count) rel = (uint32_t)(cmd.vertex_count - 1);
                metal_indices.push_back((uint32_t)base_v + rel);
            }
            DrawOp op;
            op.indexOffset = idx_off;
            op.indexCount = cmd.index_count;
            op.texture = white_tex;
            ops.push_back(op);
        } else if (cmd.type == FluoriteDrawCommandText) {
            if (cmd.text.empty() || !(cmd.font_size > 0.0f)) continue;
            FluoriteTextCacheEntry *entry =
                [self fluorite_textEntryForText:cmd.text fontSize:cmd.font_size scale:scale];
            if (!entry || !entry.texture) continue;

            float w = entry.pointWidth;
            float h = entry.pointHeight;
            float tx = cmd.x;
            float ty = cmd.y;
            switch (cmd.anchor) {
                case FluoriteTextAnchorCenterTop:
                    tx -= 0.5f * w;
                    break;
                case FluoriteTextAnchorCenterBottomPlus4:
                    tx -= 0.5f * w;
                    ty = ty - h + 4.0f;
                    break;
                case FluoriteTextAnchorTopLeft:
                default:
                    break;
            }
            uint32_t base = (uint32_t)metal_vertices.size();
            metal_vertices.push_back(fluorite_make_metal_vertex(tx, ty, 0.0f, 0.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx + w, ty, 1.0f, 0.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx + w, ty + h, 1.0f, 1.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx, ty + h, 0.0f, 1.0f, cmd.color));
            NSUInteger idx_off = metal_indices.size();
            metal_indices.push_back(base + 0);
            metal_indices.push_back(base + 1);
            metal_indices.push_back(base + 2);
            metal_indices.push_back(base + 0);
            metal_indices.push_back(base + 2);
            metal_indices.push_back(base + 3);
            DrawOp op;
            op.indexOffset = idx_off;
            op.indexCount = 6;
            op.texture = (__bridge void *)entry.texture;
            ops.push_back(op);
        }
    }

    const float W = (float)viewportSize.width;
    const float H = (float)viewportSize.height;
    // Column-major orthographic projection: top-left (0,0) -> NDC(-1,+1),
    // bottom-right (W,H) -> NDC(+1,-1).
    const float proj[16] = {
        2.0f / W, 0.0f,      0.0f, 0.0f,
        0.0f,     -2.0f / H, 0.0f, 0.0f,
        0.0f,     0.0f,      1.0f, 0.0f,
        -1.0f,    1.0f,      0.0f, 1.0f
    };

    id<MTLCommandBuffer> commandBuffer = [self.commandQueue commandBuffer];
    if (!commandBuffer) return;
    id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!encoder) return;

    MTLViewport vp;
    vp.originX = 0.0;
    vp.originY = 0.0;
    vp.width = (double)viewportSize.width * (double)backingScale;
    vp.height = (double)viewportSize.height * (double)backingScale;
    if (!(vp.width > 0.0)) vp.width = (double)pass.colorAttachments[0].texture.width;
    if (!(vp.height > 0.0)) vp.height = (double)pass.colorAttachments[0].texture.height;
    vp.znear = 0.0;
    vp.zfar = 1.0;
    [encoder setViewport:vp];

    if (!metal_vertices.empty() && !metal_indices.empty() && !ops.empty()) {
        id<MTLBuffer> vb = [self.device newBufferWithBytes:metal_vertices.data()
                                                   length:metal_vertices.size() * sizeof(FluoriteMetalVertex)
                                                  options:MTLResourceStorageModeShared];
        id<MTLBuffer> ib = [self.device newBufferWithBytes:metal_indices.data()
                                                   length:metal_indices.size() * sizeof(uint32_t)
                                                  options:MTLResourceStorageModeShared];
        if (vb && ib) {
            [encoder setRenderPipelineState:self.pipelineState];
            [encoder setVertexBuffer:vb offset:0 atIndex:0];
            [encoder setVertexBytes:proj length:sizeof(proj) atIndex:1];
            for (const DrawOp &op : ops) {
                if (!op.texture) continue;
                id<MTLTexture> tex = (__bridge id<MTLTexture>)op.texture;
                [encoder setFragmentTexture:tex atIndex:0];
                [encoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                                    indexCount:op.indexCount
                                     indexType:MTLIndexTypeUInt32
                                   indexBuffer:ib
                             indexBufferOffset:op.indexOffset * sizeof(uint32_t)];
            }
        }
    }
    [encoder endEncoding];
    if (drawable) [commandBuffer presentDrawable:drawable];
    [commandBuffer commit];
}

- (void)encodeDrawList:(FluoriteDrawList *)drawList
          viewportSize:(CGSize)viewportSize
          backingScale:(CGFloat)backingScale
     intoCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               texture:(id<MTLTexture>)texture {
    if (!drawList || !commandBuffer || !texture) return;
    if (!(viewportSize.width > 0.0 && viewportSize.height > 0.0)) return;
    if (!self.device || !self.pipelineState) return;
    float scale = (float)backingScale;
    if (!(scale > 0.0f)) scale = 1.0f;

    std::vector<FluoriteMetalVertex> metal_vertices;
    std::vector<uint32_t> metal_indices;
    struct DrawOp {
        NSUInteger indexOffset;
        NSUInteger indexCount;
        void *texture;
    };
    std::vector<DrawOp> ops;
    void *white_tex = (__bridge void *)self.whiteTexture;

    for (const FluoriteDrawCommand &cmd : drawList->commands) {
        if (cmd.type == FluoriteDrawCommandGeometry) {
            if (cmd.index_count == 0 || cmd.vertex_count == 0) continue;
            if (cmd.vertex_start + cmd.vertex_count > drawList->vertices.size()) continue;
            if (cmd.index_start + cmd.index_count > drawList->indices.size()) continue;
            size_t base_v = metal_vertices.size();
            for (size_t i = 0; i < cmd.vertex_count; ++i) {
                const FluoriteDrawVertex &dv = drawList->vertices[cmd.vertex_start + i];
                metal_vertices.push_back(fluorite_make_metal_vertex(
                    dv.x, dv.y, dv.u, dv.v, dv.color));
            }
            NSUInteger idx_off = metal_indices.size();
            for (size_t i = 0; i < cmd.index_count; ++i) {
                uint32_t gi = drawList->indices[cmd.index_start + i];
                uint32_t rel = (gi >= (uint32_t)cmd.vertex_start)
                    ? (gi - (uint32_t)cmd.vertex_start) : 0u;
                if (rel >= cmd.vertex_count) rel = (uint32_t)(cmd.vertex_count - 1);
                metal_indices.push_back((uint32_t)base_v + rel);
            }
            DrawOp op;
            op.indexOffset = idx_off;
            op.indexCount = cmd.index_count;
            op.texture = white_tex;
            ops.push_back(op);
        } else if (cmd.type == FluoriteDrawCommandText) {
            if (cmd.text.empty() || !(cmd.font_size > 0.0f)) continue;
            FluoriteTextCacheEntry *entry =
                [self fluorite_textEntryForText:cmd.text fontSize:cmd.font_size scale:scale];
            if (!entry || !entry.texture) continue;

            float w = entry.pointWidth;
            float h = entry.pointHeight;
            float tx = cmd.x;
            float ty = cmd.y;
            switch (cmd.anchor) {
                case FluoriteTextAnchorCenterTop:
                    tx -= 0.5f * w;
                    break;
                case FluoriteTextAnchorCenterBottomPlus4:
                    tx -= 0.5f * w;
                    ty = ty - h + 4.0f;
                    break;
                case FluoriteTextAnchorTopLeft:
                default:
                    break;
            }
            uint32_t base = (uint32_t)metal_vertices.size();
            metal_vertices.push_back(fluorite_make_metal_vertex(tx, ty, 0.0f, 0.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx + w, ty, 1.0f, 0.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx + w, ty + h, 1.0f, 1.0f, cmd.color));
            metal_vertices.push_back(fluorite_make_metal_vertex(tx, ty + h, 0.0f, 1.0f, cmd.color));
            NSUInteger idx_off = metal_indices.size();
            metal_indices.push_back(base + 0);
            metal_indices.push_back(base + 1);
            metal_indices.push_back(base + 2);
            metal_indices.push_back(base + 0);
            metal_indices.push_back(base + 2);
            metal_indices.push_back(base + 3);
            DrawOp op;
            op.indexOffset = idx_off;
            op.indexCount = 6;
            op.texture = (__bridge void *)entry.texture;
            ops.push_back(op);
        }
    }

    if (metal_vertices.empty() || metal_indices.empty() || ops.empty()) return;

    const float W = (float)viewportSize.width;
    const float H = (float)viewportSize.height;
    const float proj[16] = {
        2.0f / W, 0.0f,      0.0f, 0.0f,
        0.0f,     -2.0f / H, 0.0f, 0.0f,
        0.0f,     0.0f,      1.0f, 0.0f,
        -1.0f,    1.0f,      0.0f, 1.0f
    };

    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;

    id<MTLRenderCommandEncoder> encoder = [commandBuffer renderCommandEncoderWithDescriptor:pass];
    if (!encoder) return;

    MTLViewport vp;
    vp.originX = 0.0;
    vp.originY = 0.0;
    vp.width = (double)viewportSize.width * (double)backingScale;
    vp.height = (double)viewportSize.height * (double)backingScale;
    if (!(vp.width > 0.0)) vp.width = (double)texture.width;
    if (!(vp.height > 0.0)) vp.height = (double)texture.height;
    vp.znear = 0.0;
    vp.zfar = 1.0;
    [encoder setViewport:vp];

    id<MTLBuffer> vb = [self.device newBufferWithBytes:metal_vertices.data()
                                               length:metal_vertices.size() * sizeof(FluoriteMetalVertex)
                                              options:MTLResourceStorageModeShared];
    id<MTLBuffer> ib = [self.device newBufferWithBytes:metal_indices.data()
                                               length:metal_indices.size() * sizeof(uint32_t)
                                              options:MTLResourceStorageModeShared];
    if (vb && ib) {
        [encoder setRenderPipelineState:self.pipelineState];
        [encoder setVertexBuffer:vb offset:0 atIndex:0];
        [encoder setVertexBytes:proj length:sizeof(proj) atIndex:1];
        for (const DrawOp &op : ops) {
            if (!op.texture) continue;
            id<MTLTexture> tex = (__bridge id<MTLTexture>)op.texture;
            [encoder setFragmentTexture:tex atIndex:0];
            [encoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
                                indexCount:op.indexCount
                                 indexType:MTLIndexTypeUInt32
                               indexBuffer:ib
                         indexBufferOffset:op.indexOffset * sizeof(uint32_t)];
        }
    }
    [encoder endEncoding];
}

@end

@interface FluoriteMTKViewDelegate ()
@property (nonatomic, strong, readwrite) FluoriteEspRenderer *renderer;
@end

@implementation FluoriteMTKViewDelegate

- (instancetype)initWithHost:(FluoriteEspHost *)host device:(id<MTLDevice>)device {
    self = [super init];
    if (!self) return nil;
    self.host = host;
    self.frameCallbacks = NULL;
    self.renderer = [[FluoriteEspRenderer alloc] initWithDevice:device
                                                   pixelFormat:MTLPixelFormatBGRA8Unorm];
    return self;
}

- (void)drawInMTKView:(MTKView *)view {
    FluoriteEspHost *host = self.host;
    if (!host || !view) return;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    if (!drawable || !pass) return;

    MTLPixelFormat format = view.colorPixelFormat;
    if (!self.renderer || self.renderer.pixelFormat != format) {
        self.renderer = [[FluoriteEspRenderer alloc] initWithDevice:view.device
                                                       pixelFormat:format];
    }
    if (!self.renderer) return;

    CGSize bounds = view.bounds.size;
    if (!(bounds.width > 0.0) || !(bounds.height > 0.0)) {
        bounds = view.drawableSize;
    }
    if (!(bounds.width > 0.0) || !(bounds.height > 0.0)) return;

    // 0x376d84 metrics setup.
    if (host->bridge.getScreenMetrics)
        host->bridge.getScreenMetrics(host->bridge.user, &host->metrics);
    host->metrics.width = (float)bounds.width;
    host->metrics.height = (float)bounds.height;
    NSInteger fps = view.preferredFramesPerSecond;
    if (fps <= 0) fps = 60;
    host->metrics.frame_time = 1.0f / (float)fps;
    host->metrics.safe_area_48 = 0.0f;
    host->metrics.safe_area_4c = 0.0f;

    fluorite_esp_apply_render_scale(host, host->metrics.width, host->metrics.height);

    CGSize drawableSize = view.drawableSize;
    CGFloat backingScale = 1.0;
    if (bounds.width > 0.0) backingScale = drawableSize.width / bounds.width;
    else if (bounds.height > 0.0) backingScale = drawableSize.height / bounds.height;
    if (!(backingScale > 0.0)) backingScale = (CGFloat)view.contentScaleFactor;
    if (!(backingScale > 0.0)) backingScale = 1.0;
    self.renderer.textScale = (float)backingScale;

    FluoriteFrameContext frame;
    std::memset(&frame, 0, sizeof(frame));
    frame.first_frame = (host->frame_index == 0) ? 1u : 0u;
    frame.width = (float)bounds.width;
    frame.height = (float)bounds.height;
    frame.ui_scale = host->ui_scale;

    FluoriteDrawList *dl = fluorite_drawlist_create();
    if (!dl) return;
    fluorite_esp_build_frame(host, dl, self.frameCallbacks, &frame);

    [self.renderer renderDrawList:dl
                     viewportSize:CGSizeMake((CGFloat)frame.width, (CGFloat)frame.height)
                     backingScale:backingScale
                   renderPassDesc:pass
                         drawable:drawable];
    fluorite_drawlist_destroy(dl);
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    (void)view;
    (void)size;
}

@end

// -----------------------------------------------------------------------------
// 9. Render scale (RVA 0x376d84 portion), HUD frame (0x36fa30), skeleton
//    (0x35eb98), and FOV circle (0x362e28)
// -----------------------------------------------------------------------------
extern "C" void fluorite_esp_apply_render_scale(FluoriteEspHost *host, float width, float height) {
    if (!host) return;
    float refW = host->reference_width;
    float refH = host->reference_height;
    if (!(refW > 0.0f) || !(refH > 0.0f)) {
        host->metrics.ui_scale_ratio = 1.0f;
        return;
    }
    float s8 = 480.0f / refW;
    float width_term = (width > 0.0f ? width * 0.94f : 329.0f) / refW;
    float height_term = (height > 0.0f ? height * 0.85f : 680.0f) / refH;
    float scale = fminf(s8, fminf(width_term, height_term));
    if (scale < 0.45f) scale = 0.45f;
    if (fabsf(scale - host->ui_scale) > 0.01f) {
        host->ui_scale = scale;
        if (host->bridge.onUiScaleChanged)
            host->bridge.onUiScaleChanged(host->bridge.user);
    }
    host->metrics.ui_scale_ratio = host->ui_scale / s8;
}

// Pure-Metal replacement for the legacy ImGui HUD/status/menu frame 0x36fa30.
// It keeps the six-callback contract and draws the one rounded rect + two HUD
// lines using the same draw-list primitives, without any ImGui dependency.
extern "C" void fluorite_esp_hud_frame(FluoriteEspHost *host, FluoriteDrawList *dl,
                                       const FluoriteFrameCallbacks *callbacks,
                                       const FluoriteFrameContext *frame) {
    if (!host || !dl) return;
    FluoriteEspConfig *cfg = host->config;
    if (!cfg) return;

    FluoriteFrameContext ctx;
    std::memset(&ctx, 0, sizeof(ctx));
    if (frame) {
        ctx = *frame;
    } else {
        FluoriteEspMetrics m;
        fluorite_host_metrics(host, &m);
        ctx.width = m.width;
        ctx.height = m.height;
        ctx.first_frame = (host->frame_index == 0) ? 1u : 0u;
        ctx.ui_scale = host->ui_scale;
    }

    float ui = (ctx.ui_scale > 0.0f) ? ctx.ui_scale : host->ui_scale;
    if (!(ui > 0.0f)) ui = 1.0f;
    float viewW = ctx.width;
    float viewH = ctx.height;
    if (!(viewW > 0.0f) || !(viewH > 0.0f)) {
        FluoriteEspMetrics m;
        fluorite_host_metrics(host, &m);
        if (!(viewW > 0.0f)) viewW = m.width;
        if (!(viewH > 0.0f)) viewH = m.height;
    }

    uint32_t accent = fluorite_esp_color_pack_v4(cfg->accent_color);
    if ((accent >> 24) != 0) {
        float x0 = 12.0f * ui;
        float y0 = 12.0f * ui;
        float x1 = std::min(viewW > 0.0f ? viewW - x0 : x0 + 228.0f * ui,
                            x0 + 228.0f * ui);
        float y1 = y0 + 28.0f * ui;
        if (x1 > x0 + 8.0f * ui && y1 > y0 + 8.0f * ui) {
            // One rounded rect (0x36ff0c in original): 0x397878 with flags 0.
            fluorite_drawlist_rect_fill(dl, FluoriteVec2{ x0, y0 },
                                        FluoriteVec2{ x1, y1 }, accent,
                                        7.0f * ui, 0);
            // Two HUD lines (0x3706a0 / 0x37134c in original): 0x397638.
            uint32_t white = fluorite_esp_color_pack(1.0f, 1.0f, 1.0f, 1.0f);
            float ly1 = y0 + 9.5f * ui;
            float ly2 = y0 + 19.5f * ui;
            fluorite_drawlist_line(dl,
                                   FluoriteVec2{ x0 + 5.0f * ui, ly1 },
                                   FluoriteVec2{ x1 - 5.0f * ui, ly1 },
                                   white, 1.0f * ui);
            fluorite_drawlist_line(dl,
                                   FluoriteVec2{ x0 + 5.0f * ui, ly2 },
                                   FluoriteVec2{ x0 + (x1 - x0) * 0.62f, ly2 },
                                   accent, 1.5f * ui);
        }
    }

    if (callbacks) {
        for (int i = 0; i < 6; ++i) {
            if (!callbacks->callbacks[i]) continue;
            uint64_t arg = 0;
            if (i == 3 || i == 4) arg = (uint64_t)(uintptr_t)cfg;
            callbacks->callbacks[i](callbacks->user, &ctx, arg);
        }
    }
}

// RVA 0x35eb98: 13 fixed bone queries + pelvis offsets (+-0.095 on world X),
// 14 segments drawn twice (shadow then main).  Optional runtime dynamic bone
// pairs through g_5f1198 -> 0x3146cc; when absent it contributes nothing.
extern "C" void fluorite_esp_skeleton_draw(FluoriteEspHost *host, uint64_t entity,
                                           FluoriteDrawList *dl) {
    if (!host || !dl || !entity || !host->config) return;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled) return;
    FluoriteEspConfig *cfg = host->config;

    uint64_t bone_fns[13] = {
        (uint64_t)rt->slot_a8,
        (uint64_t)rt->bone_slot_b8,
        (uint64_t)rt->bone_slot_b0,
        (uint64_t)rt->bone_slot_c0,
        (uint64_t)rt->bone_slot_c8,
        (uint64_t)rt->bone_slot_98,
        (uint64_t)rt->bone_slot_a0,
        (uint64_t)(uintptr_t)rt->slot_f0,
        (uint64_t)(uintptr_t)rt->slot_f8,
        (uint64_t)rt->bone_slot_d0,
        (uint64_t)rt->bone_slot_d8,
        (uint64_t)rt->bone_slot_e0,
        (uint64_t)rt->bone_slot_e8
    };

    FluoriteVec3 world[15];
    FluoriteVec2 screen[15];
    for (int i = 0; i < 15; ++i) {
        world[i] = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
        screen[i] = FluoriteVec2{ 0.0f, 0.0f };
    }

    for (int i = 0; i < 13; ++i) {
        world[i] = fluorite_get_bone_with_fn(host, entity, bone_fns[i]);
    }
    world[13] = fluorite_vec3_make(world[2].x - 0.095f, world[2].y, world[2].z);
    world[14] = fluorite_vec3_make(world[2].x + 0.095f, world[2].y, world[2].z);

    for (int i = 0; i < 15; ++i) {
        uint8_t flag = 0;
        screen[i] = fluorite_project_world_flag(host, world[i], &flag);
    }

    // Skeleton color (0x35eb98): slot_60 != 0 => red; else if team check is off
    // or 0x318660(entity) != 0 => green; else red.
    uint32_t slot60 = fluorite_host_slot60(host, entity);
    FluoriteVec4 color;
    if (slot60 != 0) {
        color = cfg->skeleton_red;
    } else if (cfg->team_check == 0 || fluorite_host_is_team_flag(host, entity) != 0) {
        color = cfg->skeleton_green;
    } else {
        color = cfg->skeleton_red;
    }

    static const int segments[14][2] = {
        { 0, 1 },   // head - chest
        { 1, 2 },   // chest - pelvis
        { 1, 3 },   // chest - left shoulder
        { 3, 5 },   // left shoulder - left elbow
        { 5, 7 },   // left elbow - left hand
        { 1, 4 },   // chest - right shoulder
        { 4, 6 },   // right shoulder - right elbow
        { 6, 8 },   // right elbow - right hand
        { 13, 2 },  // left pelvis offset - pelvis
        { 2, 14 },  // pelvis - right pelvis offset
        { 13, 9 },  // left pelvis offset - left knee
        { 9, 11 },  // left knee - left foot
        { 14, 10 }, // right pelvis offset - right knee
        { 10, 12 }  // right knee - right foot
    };

    float base_thickness = (cfg->skeleton_thickness > 0.1f) ? cfg->skeleton_thickness : 1.5f;
    int shadow_alpha = (int)(color.w * 140.0f);
    if (shadow_alpha < 0) shadow_alpha = 0;
    if (shadow_alpha > 255) shadow_alpha = 255;
    uint32_t shadow_color = ((uint32_t)shadow_alpha) << 24;
    uint32_t main_color = fluorite_esp_color_pack_v4(color);

    // Shadow pass: 14 lines at base+1.0 thickness.
    for (int i = 0; i < 14; ++i) {
        int a = segments[i][0], b = segments[i][1];
        fluorite_drawlist_line(dl, screen[a], screen[b], shadow_color,
                               base_thickness + 1.0f);
    }
    // Main pass: 14 lines at base thickness.
    for (int i = 0; i < 14; ++i) {
        int a = segments[i][0], b = segments[i][1];
        fluorite_drawlist_line(dl, screen[a], screen[b], main_color, base_thickness);
    }
}

// RVA 0x362e28: FOV circle.
extern "C" void fluorite_esp_fov_circle(FluoriteEspHost *host, FluoriteDrawList *dl) {
    if (!host || !dl || !host->config) return;
    FluoriteEspConfig *cfg = host->config;
    if (cfg->fov_gate_491 != 0) return;
    if (cfg->gateway == 0) return;
    if (!(cfg->fov_radius > 0.0f)) return;
    if (host->visible_count < 1) return;
    if (fluorite_host_context(host) == 0) return;

    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    FluoriteVec2 center = { m.width * 0.5f, m.height * 0.5f };
    uint32_t color = fluorite_esp_color_pack_v4(cfg->preset_color);
    fluorite_drawlist_circle(dl, center, color, 100, cfg->fov_radius, 1.0f);
}

// -----------------------------------------------------------------------------
// 10. Aim math: LookRotation (0x316a94) and slerp (0x3331e4)
// -----------------------------------------------------------------------------
static inline FluoriteQuat fluorite_quat_raw_normalize(float x, float y, float z, float w) {
    // Original final normalization: sqrt(((x*x + y*y) + z*z) + w*w), then divide.
    float n = std::sqrt(((x * x + y * y) + z * z) + w * w);
    FluoriteQuat q;
    q.x = x / n;
    q.y = y / n;
    q.z = z / n;
    q.w = w / n;
    return q;
}

// 0x316a94: forward = target - local; up = (0,1,0).
// right = normalize(cross(up, forward)), falling back to (1,0,0) when that
// cross product has zero squared length; up' = cross(forward, right); then
// convert the column matrix [right, up', forward] to a unit quaternion.
extern "C" FluoriteQuat fluorite_aim_look_rotation(FluoriteVec3 local, FluoriteVec3 target) {
    float fx = target.x - local.x;
    float fy = target.y - local.y;
    float fz = target.z - local.z;

    float len2 = fx * fx + fy * fy + fz * fz;
    if (len2 == 0.0f) {
        return FluoriteQuat{ 0.0f, 0.0f, 0.0f, 1.0f };
    }
    float inv_len = 1.0f / std::sqrt(len2);
    fx *= inv_len;
    fy *= inv_len;
    fz *= inv_len;

    // cross((0,1,0), forward) = (fz, 0, -fx).
    float rx = fz;
    float ry = 0.0f;
    float rz = -fx;
    float cross2 = rx * rx + ry * ry + rz * rz;
    if (cross2 == 0.0f) {
        rx = 1.0f;
        ry = 0.0f;
        rz = 0.0f;
    } else {
        float inv_cross = 1.0f / std::sqrt(cross2);
        rx *= inv_cross;
        ry *= inv_cross;
        rz *= inv_cross;
    }

    // up' = cross(forward, right)
    float ux = fy * rz - fz * ry;
    float uy = fz * rx - fx * rz;
    float uz = fx * ry - fy * rx;

    // Matrix columns are right, up', forward.
    float m00 = rx, m01 = ux, m02 = fx;
    float m10 = ry, m11 = uy, m12 = fy;
    float m20 = rz, m21 = uz, m22 = fz;

    float trace = m00 + m11 + m22;
    float qx, qy, qz, qw;
    if (trace > 0.0f) {
        float s = std::sqrt(trace + 1.0f) * 2.0f;
        qw = 0.25f * s;
        qx = (m21 - m12) / s;
        qy = (m02 - m20) / s;
        qz = (m10 - m01) / s;
    } else if (m00 > m11 && m00 > m22) {
        float s = std::sqrt(1.0f + m00 - (m11 + m22)) * 2.0f;
        qw = (m21 - m12) / s;
        qx = 0.25f * s;
        qy = (m01 + m10) / s;
        qz = (m02 + m20) / s;
    } else if (m11 > m22) {
        float s = std::sqrt(1.0f + m11 - (m00 + m22)) * 2.0f;
        qw = (m02 - m20) / s;
        qx = (m01 + m10) / s;
        qy = 0.25f * s;
        qz = (m12 + m21) / s;
    } else {
        float s = std::sqrt(1.0f + m22 - (m00 + m11)) * 2.0f;
        qw = (m10 - m01) / s;
        qx = (m02 + m20) / s;
        qy = (m12 + m21) / s;
        qz = 0.25f * s;
    }
    return fluorite_quat_raw_normalize(qx, qy, qz, qw);
}

// 0x3331e4: q0=(s0..s3), q1=(s4..s7), t=s8.
// Inputs are NOT pre-normalized for interpolation.  Dot is raw float;
// abs(dot) vs double 0.999999 selects lerp-weight/shortest-path weighting.
extern "C" FluoriteQuat fluorite_aim_slerp(FluoriteQuat q0, FluoriteQuat q1, float t) {
    if (t < 0.0f)
        return fluorite_quat_raw_normalize(q0.x, q0.y, q0.z, q0.w);
    if (t > 1.0f)
        return fluorite_quat_raw_normalize(q1.x, q1.y, q1.z, q1.w);

    float dot = ((q0.x * q1.x + q0.y * q1.y) + q0.z * q1.z) + q0.w * q1.w;
    bool negative = dot < 0.0f;
    float abs_dot = fabsf(dot);

    float w0, w1;
    if ((double)abs_dot > 0.999999) {
        w0 = 1.0f - t;
        w1 = negative ? -t : t;
    } else {
        float theta = acosf(abs_dot);
        float inv_sin = 1.0f / sinf(theta);
        w0 = sinf((1.0f - t) * theta) * inv_sin;
        float w1s = sinf(t * theta) * inv_sin;
        w1 = negative ? -w1s : w1s;
    }

    float x = q0.x * w0 + q1.x * w1;
    float y = q0.y * w0 + q1.y * w1;
    float z = q0.z * w0 + q1.z * w1;
    float w = q0.w * w0 + q1.w * w1;
    return fluorite_quat_raw_normalize(x, y, z, w);
}

// -----------------------------------------------------------------------------
// 11. Preset copy/apply (0x32d5a4), runtime gate (0x32cce4), selection (0x31dda4)
// -----------------------------------------------------------------------------
// Exact copy portion of 0x32df88..0x32e07c: source is presets[index], and the
// enabled byte (+0x00) / padding are deliberately not copied.
extern "C" int fluorite_aim_copy_preset(FluoriteEspConfig *cfg, int index) {
    if (!cfg || index < 0 || index > 9) return 0;
    const FluoriteEspPreset &p = cfg->presets[index];

    cfg->aim_accept = p.flag_01;                       // +0x01 <- +0x01
    cfg->aim_mode = (uint32_t)p.aim_mode;              // +0x04 <- +0x04
    cfg->gateway = p.gateway;                          // +0x0c <- +0x08
    cfg->preset_color = FluoriteVec4{
        p.preset_color[0], p.preset_color[1],
        p.preset_color[2], p.preset_color[3]            // +0x3ec <- +0x0c
    };
    cfg->team_check = p.team_check;                    // +0x285 <- +0x1c
    cfg->flag_286 = p.flag_1d;                         // +0x286 <- +0x1d
    cfg->flag_287 = p.flag_1e;                         // +0x287 <- +0x1e
    cfg->flag_284 = p.flag_1f;                         // +0x284 <- +0x1f
    cfg->bone_mode = p.bone_mode;                      // +0x27c <- +0x20
    cfg->score_mode = p.score_mode;                    // +0x280 <- +0x24
    cfg->target_mode = p.target_mode;                  // +0x278 <- +0x28
    cfg->fov_radius = p.fov_radius;                    // +0x268 <- +0x2c
    cfg->max_distance = p.max_distance;                // +0x26c <- +0x30
    cfg->smoothing = p.smoothing;                      // +0x270 <- +0x34
    cfg->prediction = p.prediction;                    // +0x274 <- +0x38
    return 1;
}

// 0x32d5a4 selector: flattened selector -> bounds 0..9 -> disabled preset
// falls back to index 0 -> exact copy.  Without a bridge selector, use the
// first enabled preset (or index 0).
extern "C" int fluorite_aim_apply_preset(FluoriteEspHost *host, uint64_t local) {
    if (!host || !host->config) return -1;
    FluoriteEspConfig *cfg = host->config;
    int index = 0;
    if (host->bridge.selectPresetIndex) {
        index = host->bridge.selectPresetIndex(host->bridge.user, local);
    } else {
        int found = 0;
        for (int i = 0; i < 10; ++i) {
            if (cfg->presets[i].enabled != 0) {
                index = i;
                found = 1;
                break;
            }
        }
        if (!found) index = 0;
    }
    if (index < 0 || index > 9) index = 0;
    if (cfg->presets[index].enabled == 0) index = 0;
    fluorite_aim_copy_preset(cfg, index);
    return index;
}

// 0x32cce4 flattened runtime/input gate.  The exact payload-slot checks stay
// behind the bridge; absent the bridge, use the documented static gates
// (non-null local, cfg[0] != 0, and a loaded runtime table when available).
extern "C" int fluorite_aim_runtime_gate(FluoriteEspHost *host, uint64_t local,
                                         uint32_t flag) {
    (void)flag;
    if (!host || !host->config || local == 0) return 0;
    if (host->config->aim_enabled == 0) return 0;
    if (host->bridge.runtimeCanAim)
        return host->bridge.runtimeCanAim(host->bridge.user, local, flag) != 0 ? 1 : 0;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (rt && !rt->enabled) return 0;
    return 1;
}

static uint64_t fluorite_host_slot18_call(FluoriteEspHost *host, uint64_t arg) {
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_18) return 0;
    return ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_18)(arg);
}

// 0x31dda4 target selection.  Projects the configured bone position of each
// filtered candidate, rejects off-FOV/out-of-range entries, and keeps the
// strict minimum score (score_mode==2 with slot_08 weights health by 100000).
extern "C" uint64_t fluorite_aim_select_target(FluoriteEspHost *host) {
    if (!host || !host->config) return 0;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_18 || !rt->slot_20) return 0;

    uint64_t ctx = fluorite_host_slot18_call(host, fluorite_host_context(host));
    uint64_t local = fluorite_host_lookup_local(host, ctx);
    if (!local) return 0;

    FluoritePtrVec vec;
    std::memset(&vec, 0, sizeof(vec));
    fluorite_host_collect_entities(host, ctx, &vec);

    FluoriteVec3 local_pos = fluorite_get_entity_pos_alt(host, local);
    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    FluoriteEspConfig *cfg = host->config;

    float fov = fmaxf(cfg->fov_radius, 0.0f);
    float fov2 = fov * fov;
    float best = std::numeric_limits<float>::infinity();
    uint64_t chosen = 0;

    if (vec.begin && vec.end) {
        for (uint64_t *it = vec.begin; it != vec.end; ++it) {
            uint64_t cand = *it;
            if (!cand) continue;

            if (!fluorite_host_filter_entity(host, local, cand)) continue;

            FluoriteVec3 bone;
            if (!fluorite_host_get_bone_position(host, cand, cfg->bone_mode, &bone))
                continue;
            if (fluorite_vec3_is_zero(bone)) continue;

            FluoriteVec3 d = fluorite_vec3_sub(bone, local_pos);
            float dist = std::sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
            if (!fluorite_finite_f(dist)) continue;
            if (dist > 0.0f && dist > cfg->max_distance) continue;

            uint8_t proj_flag = 0;
            FluoriteVec2 sp = fluorite_project_world_flag(host, bone, &proj_flag);
            if (!proj_flag) continue;

            float dx = sp.x - m.width * 0.5f;
            float dy = sp.y - m.height * 0.5f;
            float sq = dx * dx + dy * dy;
            if (!fluorite_finite_f(sq)) continue;

            if (fov > 0.0f && sq > fov2) continue;
            if (cfg->team_check != 0) {
                if ((fluorite_host_is_team_flag(host, cand) & 1u) == 0) continue;
            }

            float score = sq;
            if (cfg->score_mode == 2 && rt->slot_08) {
                int32_t state = (int32_t)fluorite_host_slot08(host, cand);
                score = (float)state * 100000.0f + fminf(sq, 99999.0f);
            }
            if (score < best) {
                best = score;
                chosen = cand;
            }
        }
    }

    if (vec.begin || vec.end || vec.cap)
        fluorite_host_free_entities(host, &vec);
    return chosen;
}

// -----------------------------------------------------------------------------
// 12. Aim tick (0x32e080), entry wrapper (0x32ed60), and solver (0x3317b4)
// -----------------------------------------------------------------------------
// 0x32e080 call order (validated by tick_cases.py):
//   local=0x319bf8(slot_18(ctx));
//   local==0 or slot_60(local)!=0 -> featureTick(0,0) only
//   cfg[0]==0 -> featureTick(local,0) only
//   cfg[1]==0 -> apply_preset -> featureTick(local,0)
//   else apply_preset -> select_target -> runtime_gate(local,1)
//        -> solve when gate!=0 && cfg+4==0 (even when target==0)
//        -> featureTick(local,target)
// The runtime-only global pair 0x5f1ac0/0x5f1ac8 and the payload-resolved
// callback stay behind the bridge (featureTick / runtimeCanAim).
extern "C" void fluorite_aim_tick(FluoriteEspHost *host) {
    if (!host || !host->config) return;
    FluoriteEspConfig *cfg = host->config;

    uint64_t ctx = fluorite_host_slot18_call(host, fluorite_host_context(host));
    uint64_t local = fluorite_host_lookup_local(host, ctx);
    if (!local || fluorite_host_slot60(host, local) != 0) {
        fluorite_host_feature_tick(host, 0, 0);
        return;
    }
    if (cfg->aim_enabled == 0) {
        fluorite_host_feature_tick(host, local, 0);
        return;
    }
    if (cfg->aim_accept == 0) {
        fluorite_aim_apply_preset(host, local);
        fluorite_host_feature_tick(host, local, 0);
        return;
    }

    fluorite_aim_apply_preset(host, local);
    uint64_t target = fluorite_aim_select_target(host);
    int gate = fluorite_aim_runtime_gate(host, local, 1);
    if (gate != 0 && cfg->aim_mode == 0) {
        fluorite_aim_solve(host, local, target);
    }
    fluorite_host_feature_tick(host, local, target);
}

// 0x32ed60 is a direct tail branch to 0x32e080.
extern "C" void fluorite_aim_tick_wrapper(FluoriteEspHost *host) {
    fluorite_aim_tick(host);
}

// 0x3317b4 rotation solver:
//  - bone position for target (cfg->bone_mode), target y +0.03 when bone_mode==0
//  - local position via 0x316374
//  - 0x5fd2e0..0x5fd308 tracking state with velocity blend 0.6/0.4,
//    dt gate (>0.001 && <0.15), speed^2 reset above 324.0f, dt>=0.15 reset
//  - prediction scale = clamp(dt if dt<0.06 else 0.025, 0.016, 0.04)
//  - smoothing alpha = 1 - powf(1-smoothing, 60*frame_dt); <=0.0001 snaps
//  - current rotation: local reader -> transform reader -> identity
//  - output: slerp(current, LookRotation(local_pos, predicted), alpha), written
//    through slot_78(local, q, 1)
extern "C" void fluorite_aim_solve(FluoriteEspHost *host, uint64_t local,
                                   uint64_t target) {
    if (!host || !host->config || !local) return;
    FluoriteEspConfig *cfg = host->config;
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);

    FluoriteVec3 zero = fluorite_vec3_make(0.0f, 0.0f, 0.0f);
    FluoriteVec3 raw_target = zero;
    if (!fluorite_host_get_bone_position(host, target, cfg->bone_mode, &raw_target))
        raw_target = zero;
    FluoriteVec3 local_pos = fluorite_aim_read_position(host, local);

    float adjusted_y = raw_target.y;
    if (cfg->bone_mode == 0) adjusted_y = raw_target.y + 0.03f;
    FluoriteVec3 adjusted = fluorite_vec3_make(raw_target.x, adjusted_y, raw_target.z);

    double now = fluorite_host_time(host);
    double dt = now - host->track.timestamp;
    bool reset = (!host->track_initialized) ||
                 (host->track.target != target) ||
                 !(dt < 0.15);

    if (reset) {
        host->track.target = target;
        host->track.target_position = adjusted;
        host->track.velocity = zero;
        host->track.timestamp = now;
        host->track_initialized = 1;
    } else if (dt > 0.001 && dt < 0.15) {
        float fdt = (float)dt;
        FluoriteVec3 raw_vel = fluorite_vec3_make(
            (adjusted.x - host->track.target_position.x) / fdt,
            (adjusted.y - host->track.target_position.y) / fdt,
            (adjusted.z - host->track.target_position.z) / fdt);
        float speed2 = ((raw_vel.x * raw_vel.x + raw_vel.y * raw_vel.y) +
                        raw_vel.z * raw_vel.z);
        if (!fluorite_finite_f(speed2) || speed2 > 324.0f) {
            host->track.velocity = zero;
        } else {
            host->track.velocity.x =
                0.6f * raw_vel.x + 0.4f * host->track.velocity.x;
            host->track.velocity.y =
                0.6f * raw_vel.y + 0.4f * host->track.velocity.y;
            host->track.velocity.z =
                0.6f * raw_vel.z + 0.4f * host->track.velocity.z;
        }
        host->track.target_position = adjusted;
        host->track.timestamp = now;
    }
    // dt <= 0.001: keep previous velocity and timestamp, predict with it.

    float pred_scale;
    if (dt > 0.001 && dt < 0.15 && dt < 0.06) pred_scale = (float)dt;
    else pred_scale = 0.025f;
    if (pred_scale > 0.04f) pred_scale = 0.04f;
    if (pred_scale < 0.016f) pred_scale = 0.016f;

    FluoriteVec3 predicted = fluorite_vec3_make(
        adjusted.x + host->track.velocity.x * pred_scale,
        adjusted.y + host->track.velocity.y * pred_scale,
        adjusted.z + host->track.velocity.z * pred_scale);

    // Current rotation: local reader -> transform reader -> identity.
    FluoriteQuat current = FluoriteQuat{ 0.0f, 0.0f, 0.0f, 1.0f };
    bool have_current = false;
    if (host->bridge.readRotationLocal) {
        FluoriteQuat q;
        if (host->bridge.readRotationLocal(host->bridge.user, local, &q) != 0) {
            current = q;
            have_current = true;
        }
    }
    if (!have_current) {
        uint64_t tf = 0;
        if (rt && rt->enabled && rt->slot_38) {
            tf = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_38)(local);
        }
        if (tf != 0 && host->bridge.readRotationTransform) {
            FluoriteQuat q;
            if (host->bridge.readRotationTransform(host->bridge.user, tf, &q) != 0) {
                current = q;
                have_current = true;
            }
        }
    }
    if (!have_current) current = FluoriteQuat{ 0.0f, 0.0f, 0.0f, 1.0f };

    FluoriteQuat look = fluorite_aim_look_rotation(local_pos, predicted);

    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    float frame_dt = fminf(m.frame_time, 0.1f);
    bool frame_dt_positive = frame_dt > 0.0f;

    float s_raw = cfg->smoothing;
    // 0x3330d4: min(smoothing, 1.0f) via fcsel, then fmaxnm(..., 0.0f).
    float smoothing = (s_raw < 1.0f) ? s_raw : 1.0f;
    smoothing = fmaxf(smoothing, 0.0f);

    FluoriteQuat out;
    if (smoothing <= 0.0001f) {
        // 0x332ce0: snap directly to the LookRotation result.
        out = look;
    } else {
        float exponent = 60.0f * (frame_dt_positive ? frame_dt : 0.0f);
        float t = 1.0f - powf(1.0f - smoothing, exponent);
        out = fluorite_aim_slerp(current, look, t);
    }

    if (rt && rt->enabled && rt->slot_78) {
        ((void (*)(uint64_t, FluoriteQuat, uint32_t))(uintptr_t)rt->slot_78)(
            local, out, 1u);
    }
}

// -----------------------------------------------------------------------------
// 13. ESP overlay (0x363144)
// -----------------------------------------------------------------------------
extern "C" void fluorite_esp_overlay_render(FluoriteEspHost *host, FluoriteDrawList *dl) {
    if (!host) return;
    // 0x36318c: atomic visible counter reset at entry, before every gate.
    host->visible_count = 0;
    if (!dl) return;

    uint64_t ctx = fluorite_host_context(host);
    if (ctx == 0) return;

    FluoriteEspConfig *cfg = host->config;
    if (!cfg) return;
    if (cfg->fov_gate_491 != 0 || cfg->overlay_enable == 0) return;

    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled || !rt->slot_18 || !rt->slot_20) return;

    uint64_t obj = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_18)(ctx);
    if (!obj) return;
    uint64_t local = fluorite_host_lookup_local(host, obj);
    if (!local) return;

    if (!rt->slot_40 || !rt->slot_38) return;
    uint64_t cam = ((uint64_t (*)(void))(uintptr_t)rt->slot_40)();
    if (!cam) return;
    uint64_t cam_tf = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_38)(cam);
    if (!cam_tf) return;

    FluoritePtrVec vec;
    std::memset(&vec, 0, sizeof(vec));
    fluorite_host_collect_entities(host, obj, &vec);

    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    const float screen_w = m.width;
    const float screen_h = m.height;
    const float half_w = screen_w * 0.5f;
    int32_t local_count = 0;

    const FluoriteVec4 red = FluoriteVec4{ 1.0f, 0.0f, 0.0f, 1.0f };
    const float inv255 = fluorite_bits_to_float(0x3b808081u); // 1/255 reciprocal constant
    const FluoriteVec4 health_bg = FluoriteVec4{
        0.0f, 0.0f, 0.0f, fluorite_bits_to_float(0x3f169697u)
    };

    if (vec.begin && vec.end) {
        for (uint64_t *it = vec.begin; it != vec.end; ++it) {
            uint64_t cand = *it;
            if (!cand || cand == local) continue;

            if (!fluorite_host_filter_overlay_candidate(host, cand)) continue;

            uint64_t cand_tf = ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_38)(cand);
            (void)cand_tf;
            if (!cand_tf) continue;

            if (rt->slot_68 && fluorite_host_slot68(host, cand) == 0) continue;
            if (rt->slot_58 && (fluorite_host_slot58(host, cand) & 1u) != 0) continue;

            // 0x3633a8: pos = 0x315ac8(cand); reference position is slot_30(cam_tf)
            // overridden by 0x315ac8(local) when slot_38(local) is nonzero
            // (recomputed per candidate at 0x3633bc).
            FluoriteVec3 pos = fluorite_get_entity_pos(host, cand);
            FluoriteVec3 ref_pos = fluorite_slot30_vec3(rt, cam_tf);
            if (rt->slot_38 && ((uint64_t (*)(uint64_t))(uintptr_t)rt->slot_38)(local) != 0) {
                ref_pos = fluorite_get_entity_pos(host, local);
            }

            FluoriteVec3 delta = fluorite_vec3_sub(pos, ref_pos);
            float dist = std::sqrt(delta.x * delta.x + delta.y * delta.y +
                                   delta.z * delta.z);
            if (dist > 400.0f) continue;

            // 0x36342c: slot_60 state flag (0 when the slot is null).
            uint32_t slot60 = 0;
            if (rt->slot_60) {
                slot60 = ((uint32_t (*)(uint64_t))(uintptr_t)rt->slot_60)(cand);
            }

            // 0x36344c: optional dynamic validity predicate bit0 rejects.
            if (cfg->flag_287 != 0) {
                uint32_t flags = fluorite_host_dynamic_flags(host, 0, cand);
                if ((flags & 1u) != 0) continue;
            }

            FluoriteVec4 box_color = cfg->box_color;
            if (slot60 != 0) box_color = red;

            // Head = 0x315e8c(cand) + (0, 0.15, 0), projected via 0x314d84.
            FluoriteVec3 head_world = fluorite_get_entity_pos_alt(host, cand);
            head_world.y += 0.15f;
            FluoriteVec2 head_screen = fluorite_project_world(host, head_world);
            // Feet = 0x315ac8(cand) projected via 0x314d84.
            FluoriteVec2 feet_screen = fluorite_project_world(host, pos);

            // 0x3151b4(pos,&flag) then 0x3151b4(pos+(0,0.75,0),&flag): the
            // second call overwrites the flag.
            uint8_t on_screen_flag = 0;
            FluoriteVec2 feet_w2s = fluorite_project_world_flag(host, pos, &on_screen_flag);
            FluoriteVec3 pos_above = pos;
            pos_above.y += 0.75f;
            (void)fluorite_project_world_flag(host, pos_above, &on_screen_flag);

            float box_h = feet_screen.y - head_screen.y;
            float left = feet_screen.x - 0.25f * box_h;
            float right = feet_screen.x + 0.25f * box_h;
            float top = head_screen.y;
            float bottom = feet_screen.y;

            bool screen_visible = false;
            if (on_screen_flag != 0) {
                screen_visible = (feet_w2s.x >= 0.0f && feet_w2s.x <= screen_w &&
                                  feet_w2s.y >= 0.0f && feet_w2s.y <= screen_h);
            }

            bool invalid = (!std::isfinite(dist)) || (dist <= 0.0f) ||
                           (cfg->max_distance < dist);
            if (screen_visible) {
                if (!invalid) {
                    host->visible_count += 1;
                    local_count += 1;
                }
            } else {
                if (!invalid) {
                    float limit = fminf(cfg->max_distance, 30.0f);
                    if (dist <= limit) {
                        host->visible_count += 1;
                        local_count += 1;
                    }
                }
            }
            if (!screen_visible) continue;

            // Draw order: snapline -> outline -> name -> health -> distance -> skeleton.
            if (cfg->draw_snapline != 0) {
                uint32_t color = fluorite_esp_color_pack_v4(box_color);
                float mid_x = (left + right) * 0.5f;
                FluoriteVec2 p1 = { half_w, 0.0f };
                FluoriteVec2 p2 = { mid_x, top };
                fluorite_drawlist_line(dl, p1, p2, color, 1.0f);
            }

            if (cfg->draw_box != 0) {
                FluoriteVec4 outline;
                if (cfg->team_check != 0) {
                    uint32_t team_flag = fluorite_host_is_team_flag(host, cand);
                    if (slot60 != 0) outline = red;
                    else if (team_flag == 0) outline = cfg->outline_color_a;
                    else outline = cfg->outline_color_b;
                } else {
                    if (slot60 != 0) outline = red;
                    else outline = cfg->outline_color_b;
                }
                uint32_t color = fluorite_esp_color_pack_v4(outline);
                FluoriteVec2 pmin = { left, top };
                FluoriteVec2 pmax = { right, bottom };
                fluorite_drawlist_rect_stroke(dl, pmin, pmax, color, 0.0f, 1.0f, 0);
            }

            if (cfg->draw_name != 0) {
                char name_buffer[512];
                const char *name = fluorite_host_entity_name(
                    host, cand, name_buffer, sizeof(name_buffer));
                if (!name || !name[0]) name = "Player";
                float font_size = (cfg->name_font_size > 1.0f)
                                      ? cfg->name_font_size : 14.0f;
                float center_x = (right - left) * 0.5f + left;
                fluorite_drawlist_text(dl, name, center_x, top - 2.0f, font_size,
                                       cfg->name_color.x, cfg->name_color.y,
                                       cfg->name_color.z, cfg->name_color.w);
            }

            if (cfg->draw_health != 0) {
                int32_t current = (int32_t)fluorite_host_slot08(host, cand);
                int32_t v = 1;
                if (rt->slot_68) v = (int32_t)fluorite_host_slot68(host, cand);
                int32_t denom = (v > 1) ? v : 1;
                float raw = (float)current / (float)denom;
                float ratio = fminf(raw, 1.0f);
                if (raw < 0.0f) ratio = 0.0f;

                uint32_t bg_color = fluorite_esp_color_pack_v4(health_bg);
                FluoriteVec2 bg_min = { left - 5.0f, top };
                FluoriteVec2 bg_max = { left - 1.0f, bottom };
                fluorite_drawlist_rect_fill(dl, bg_min, bg_max, bg_color, 0.0f, 0);

                // fcvtzs: signed truncation to integer then multiply by 1/255.
                float fill_r = (float)(int32_t)((1.0f - ratio) * 255.0f) * inv255;
                float fill_g = (float)(int32_t)(ratio * 255.0f) * inv255;
                uint32_t fill_color = fluorite_esp_color_pack(fill_r, fill_g, 0.0f, 1.0f);
                float fill_top = bottom - (bottom - top) * ratio;
                FluoriteVec2 fill_min = { left - 4.0f, fill_top };
                FluoriteVec2 fill_max = { left - 2.0f, bottom };
                fluorite_drawlist_rect_fill(dl, fill_min, fill_max, fill_color, 0.0f, 0);
            }

            if (cfg->draw_distance != 0) {
                char distance_text[64];
                std::snprintf(distance_text, sizeof(distance_text), "[%dM]", (int)dist);
                float font_size = (cfg->distance_font_size > 1.0f)
                                      ? cfg->distance_font_size : 14.0f;
                float text_w = 0.0f, text_h = 0.0f;
                fluorite_drawlist_measure_text(distance_text, font_size, &text_w, &text_h);
                float center_x = (right - left) * 0.5f + left;
                float tx = center_x - text_w * 0.5f;
                float ty = bottom + 4.0f;
                uint32_t color = fluorite_esp_color_pack_v4(cfg->distance_color);
                fluorite_drawlist_text_top_left(dl, distance_text, tx, ty,
                                                font_size, color);
            }

            if (cfg->draw_skeleton != 0) {
                fluorite_esp_skeleton_draw(host, cand, dl);
            }
        }
    }

    if (cfg->draw_footer != 0 && local_count > 0) {
        char footer_text[64];
        std::snprintf(footer_text, sizeof(footer_text), "Enemies: %d", local_count);
        float font_size = fmaxf(cfg->footer_font_size, 15.0f);
        float text_w = 0.0f, text_h = 0.0f;
        fluorite_drawlist_measure_text(footer_text, font_size, &text_w, &text_h);
        float tx = (screen_w - text_w) * 0.5f;
        uint32_t color = fluorite_esp_color_pack_v4(cfg->footer_color);
        fluorite_drawlist_text_top_left(dl, footer_text, tx, 35.0f,
                                        font_size, color);
    }

    if (vec.begin || vec.end || vec.cap)
        fluorite_host_free_entities(host, &vec);
}

// -----------------------------------------------------------------------------
// 14. Frame flow (0x376d84 post-metrics / post-frame portion)
// -----------------------------------------------------------------------------
// Normalized ordering from -[_V8h5zVc drawInMTKView:] 0x376ed8..0x377314:
//   metrics -> render scale (0x36f9cc on change) -> HUD (0x36fa30)
//   -> pre-frame (0x31a4ec) -> atomic visible-counter clear (0x6031a8)
//   -> runtime table gate (0x6031a0; retry 0x310c18 when disabled)
//      -> overlay (0x363144) -> aim tick wrapper (0x32ed60)
//      -> local lookup 0x319bf8 -> postTick 0x33f020
//      -> local lookup 0x319bf8 -> FOV circle 0x362e28 when local != 0
//   -> beforePresent (0x38bcb0) -> presentHelper (0x38350c)
extern "C" void fluorite_esp_build_frame(FluoriteEspHost *host, FluoriteDrawList *dl,
                                         const FluoriteFrameCallbacks *callbacks,
                                         const FluoriteFrameContext *frame) {
    if (!host) return;

    // 0x376ee0: refresh screen metrics, then overwrite width/height from the
    // view bounds and frame time from the preferred frame cadence.
    FluoriteEspMetrics m;
    fluorite_host_metrics(host, &m);
    if (frame) {
        if (frame->width > 0.0f) m.width = frame->width;
        if (frame->height > 0.0f) m.height = frame->height;
    }
    if (!(m.frame_time > 0.0f)) m.frame_time = 1.0f / 60.0f;
    host->metrics = m;

    const float width = m.width;
    const float height = m.height;

    // 0x376f..0x377138: reference-scale/ui-scale update, invoking
    // 0x36f9cc (onUiScaleChanged) when the scale delta exceeds 0.01.
    fluorite_esp_apply_render_scale(host, width, height);

    FluoriteFrameContext ctx;
    std::memset(&ctx, 0, sizeof(ctx));
    if (frame) {
        ctx = *frame;
    } else {
        ctx.width = width;
        ctx.height = height;
        ctx.ui_scale = host->ui_scale;
    }
    ctx.first_frame = (host->frame_index == 0) ? 1u : 0u;
    if (ctx.width <= 0.0f) ctx.width = width;
    if (ctx.height <= 0.0f) ctx.height = height;
    ctx.ui_scale = host->ui_scale;

    if (dl) {
        // 0x3771ac: legacy HUD/menu frame (six-callback contract, Metal-only).
        fluorite_esp_hud_frame(host, dl, callbacks, &ctx);
    }

    // 0x377208: pre-frame callback (0x31a4ec), followed by the visible counter
    // clear at 0x6031a8 when the global hold flag is not set.
    if (host->bridge.preFrame) host->bridge.preFrame(host->bridge.user);
    host->visible_count = 0;

    // Runtime retry/init (0x377254..0x3773e8 / 0x310c18).
    bool runtime_ready = true;
    if (host->bridge.ensureRuntimeReady) {
        runtime_ready = host->bridge.ensureRuntimeReady(host->bridge.user) != 0;
    }
    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!host->bridge.ensureRuntimeReady && rt && !rt->enabled &&
        host->bridge.initRuntimeTable) {
        host->bridge.initRuntimeTable(host->bridge.user, rt);
    }
    if (!rt || !rt->enabled) runtime_ready = false;

    if (runtime_ready && dl) {
        // 0x37724c: overlay -> 0x32ed60 tick wrapper.
        fluorite_esp_overlay_render(host, dl);
        fluorite_aim_tick_wrapper(host);

        // 0x377254..0x3772e8: slot_18 -> lookup local -> postTick.
        uint64_t ctx_obj = fluorite_host_context(host);
        uint64_t local = fluorite_host_lookup_local(
            host, fluorite_host_slot18_call(host, ctx_obj));
        if (host->bridge.postTick)
            host->bridge.postTick(host->bridge.user, local);

        // 0x3772e8..0x377308: slot_18 -> lookup local; FOV circle only when
        // the local object resolves.
        uint64_t local_fov = fluorite_host_lookup_local(
            host, fluorite_host_slot18_call(host, ctx_obj));
        if (local_fov != 0) {
            fluorite_esp_fov_circle(host, dl);
        }
    }

    // 0x37730c / 0x377310: present hooks.
    if (host->bridge.beforePresent)
        host->bridge.beforePresent(host->bridge.user);
    if (host->bridge.presentHelper)
        host->bridge.presentHelper(host->bridge.user);

    host->frame_index += 1;
}

// -----------------------------------------------------------------------------
// 15. LateUpdate method/vtable hook (0x33c63c / 0x33cc98 / 0x3578c4 / 0x357804)
// -----------------------------------------------------------------------------
static FluoriteEspHost *g_fluorite_active_host = nullptr;

extern "C" void fluorite_aim_set_active_host(FluoriteEspHost *host) {
    g_fluorite_active_host = host;
}

// Canonical arm64 user pointer check from 0x33c6c4..0x33c6d8 / 0x33ca6c..0x33ca80:
// high 32 bits nonzero, bits 63..47 clear, 8-byte aligned.
static inline bool fluorite_hook_is_canonical(uint64_t p) {
    return ((p >> 32) != 0) && ((p >> 47) == 0) && ((p & 7u) == 0);
}

static void fluorite_hook_clear_state(FluoriteEspHost *host) {
    host->hook_object = 0;
    host->hook_method_info = 0;
    host->hook_original = 0;
    host->hook_vtable_slot = 0;
    host->hook_vtable_original = 0;
    host->hook_installed = 0;
    host->hook_vtable_used = 0;
}

// 0x33c63c: gated by cfg+0x480.  Resets on null object, unhooks when disabled,
// validates the object and its klass as canonical pointers, then prefers the
// il2cpp_class_get_method_from_name(klass,"LateUpdate",0) MethodInfo patch and
// falls back to scanning klass+0x80..+0xc80 for the runtime-resolved slot.
extern "C" int fluorite_aim_install_late_update_hook(FluoriteEspHost *host,
                                                     uint64_t objectOrKlass) {
    if (!host) return 0;

    // x0 == 0 clears the stored hook object/flags without touching memory.
    if (objectOrKlass == 0) {
        fluorite_hook_clear_state(host);
        return 0;
    }

    FluoriteEspConfig *cfg = host->config;
    if (!cfg) return 0;

    // cfg+0x480 == 0: unhook if active, clear state.
    if (cfg->late_update_hook_enable == 0) {
        if (host->hook_installed) fluorite_aim_remove_late_update_hook(host);
        fluorite_hook_clear_state(host);
        return 0;
    }

    // If the caller switches targets, restore the previously patched entry so
    // no stale trampoline remains behind.
    if (host->hook_installed && host->hook_object != objectOrKlass) {
        fluorite_aim_remove_late_update_hook(host);
    }
    host->hook_object = objectOrKlass;

    if (!fluorite_hook_is_canonical(objectOrKlass)) return 0;

    FluoriteRuntimeTable *rt = fluorite_host_rt(host);
    if (!rt || !rt->enabled) return 0;

    // klass = [object], validated identically (0x33c6f4..0x33c714).
    uint64_t klass = fluorite_host_read_pointer(host, objectOrKlass);
    if (!fluorite_hook_is_canonical(klass)) return 0;

    // Already patched for this target: the original map lookup at 0x33c72c
    // finds the existing entry and skips re-patching.
    if (host->hook_installed) {
        if (host->hook_vtable_used && host->hook_vtable_slot &&
            host->hook_vtable_original)
            return 1;
        if (!host->hook_vtable_used && host->hook_method_info &&
            host->hook_original)
            return 1;
    }

    // MethodInfo patch path (0x33c748 guard + 0x33c960..0x33cab0): resolve
    // LateUpdate through the bridge's il2cpp lookup, validate the returned
    // MethodInfo*, then replace its code pointer [method_info].
    if (host->bridge.getLateUpdateMethod) {
        uint64_t method_info =
            host->bridge.getLateUpdateMethod(host->bridge.user, klass);
        if (method_info != 0 && fluorite_hook_is_canonical(method_info)) {
            uint64_t current = fluorite_host_read_pointer(host, method_info);
            if (current == 0) return 0;
            uint64_t trampoline =
                (uint64_t)(uintptr_t)&fluorite_aim_late_update_trampoline;
            if (current == trampoline) {
                // Already pointing at our method trampoline; nothing to patch.
                host->hook_method_info = method_info;
                host->hook_vtable_used = 0;
                host->hook_installed = 1;
                return 1;
            }
            if (!fluorite_host_write_pointer(host, method_info, trampoline))
                return 0;
            host->hook_method_info = method_info;
            host->hook_original = current;
            host->hook_vtable_used = 0;
            host->hook_installed = 1;
            return 1;
        }
    }

    // Fallback vtable path (0x33c818..0x33c8f0): resolve the method pointer via
    // the payload global pair, find it in klass+0x80..klass+0xc80 (step 8),
    // then patch that slot to the slot trampoline.
    if (host->bridge.getLateUpdateFallbackMethod) {
        uint64_t resolved = host->bridge.getLateUpdateFallbackMethod(
            host->bridge.user, objectOrKlass);
        if (resolved == 0) return 0;
        for (uint64_t off = 0x80; off < 0xc80; off += 8) {
            uint64_t slot_addr = klass + off;
            uint64_t slot_val = fluorite_host_read_pointer(host, slot_addr);
            if (slot_val != resolved) continue;
            uint64_t trampoline =
                (uint64_t)(uintptr_t)&fluorite_aim_late_update_slot_trampoline;
            if (!fluorite_host_write_pointer(host, slot_addr, trampoline))
                return 0;
            host->hook_vtable_slot = slot_addr;
            host->hook_vtable_original = resolved;
            host->hook_method_info = 0;
            host->hook_original = 0;
            host->hook_vtable_used = 1;
            host->hook_installed = 1;
            return 1;
        }
    }
    return 0;
}

// 0x33cc98: restore whichever patch is active and clear hook state.
extern "C" void fluorite_aim_remove_late_update_hook(FluoriteEspHost *host) {
    if (!host) return;
    if (host->hook_vtable_slot != 0 && host->hook_vtable_original != 0) {
        fluorite_host_write_pointer(host, host->hook_vtable_slot,
                                    host->hook_vtable_original);
    }
    if (host->hook_method_info != 0 && host->hook_original != 0) {
        fluorite_host_write_pointer(host, host->hook_method_info,
                                    host->hook_original);
    }
    fluorite_hook_clear_state(host);
}

// 0x3578c4: MethodInfo trampoline body.  The bridge receives the original
// invocation context (this/MethodInfo*) and forwards to the saved original
// pointer; the active host is tracked for unhook-on-hooked-object behavior.
extern "C" void fluorite_aim_late_update_trampoline(void) {
    FluoriteEspHost *host = g_fluorite_active_host;
    if (!host) return;
    if (host->bridge.onLateUpdate) {
        host->bridge.onLateUpdate(host->bridge.user);
        return;
    }
}

// 0x357804: vtable-slot trampoline body.
extern "C" void fluorite_aim_late_update_slot_trampoline(void) {
    FluoriteEspHost *host = g_fluorite_active_host;
    if (!host) return;
    if (host->bridge.onLateUpdateSlot) {
        host->bridge.onLateUpdateSlot(host->bridge.user);
        return;
    }
}

