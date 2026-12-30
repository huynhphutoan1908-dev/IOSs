#import "iris_standalone.h"
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach/mach.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <fcntl.h>
#import <stdarg.h>
#import <zlib.h>
#import <errno.h>
#import <dlfcn.h>
#import <math.h>
#import <string.h>

// Mirror of Flu config offsets (0x5f15d8..0x5f1ab4, size 0x4dc)
#define CFG_BASE_RVA     0x5f15d8
#define CFG_SIZE         0x500

static uint8_t g_cfgShadow[CFG_BASE_RVA + CFG_SIZE];
static BOOL g_cfgInited = NO;

static void init_default_cfg(void) {
    if (g_cfgInited) return;
    g_cfgInited = YES;
    memset(g_cfgShadow, 0, sizeof(g_cfgShadow));

    // Aimbot defaults: Master=1, 10 weapon slots * 0x3c at 0x5f15e8
    g_cfgShadow[0x5f15d8] = 1;
    for (int i = 0; i < 10; i++) {
        uintptr_t s = 0x5f15e8 + (uintptr_t)i * 0x3c;
        g_cfgShadow[s + 0x01] = 1; // Enabled
        float *fovCol = (float *)(g_cfgShadow + s + 0x0c);
        fovCol[0] = 1.0f; fovCol[1] = 1.0f; fovCol[2] = 1.0f; fovCol[3] = 1.0f;
        g_cfgShadow[s + 0x1c] = 1; // Ignore invisible
        g_cfgShadow[s + 0x1d] = 1; // Ignore knocked
        *(int32_t *)(g_cfgShadow + s + 0x20) = 0; // Head
        *(int32_t *)(g_cfgShadow + s + 0x24) = 1; // Closest to crosshair
        *(int32_t *)(g_cfgShadow + s + 0x28) = 3; // Shooting or aiming
        *(float *)(g_cfgShadow + s + 0x2c) = 160.0f; // FOV
        *(float *)(g_cfgShadow + s + 0x30) = 120.0f; // MaxDist
        *(float *)(g_cfgShadow + s + 0x34) = 0.5f;   // Smooth
        *(float *)(g_cfgShadow + s + 0x38) = 40.0f;  // Min size
    }

    // Visuals defaults (0x5f19a8..)
    g_cfgShadow[0x5f19a8] = 1; // ESP Master
    g_cfgShadow[0x5f19aa] = 1; // Box
    g_cfgShadow[0x5f19ab] = 1; // Nickname
    g_cfgShadow[0x5f19ac] = 1; // Health
    g_cfgShadow[0x5f19ad] = 1; // Distance
    g_cfgShadow[0x5f19af] = 1; // Counter
    *(float *)(g_cfgShadow + 0x5f19b0) = 1.5f; // Bone thickness

    float *lineCol = (float *)(g_cfgShadow + 0x5f19b4);
    lineCol[0] = 1.0f; lineCol[1] = 1.0f; lineCol[2] = 1.0f; lineCol[3] = 1.0f;
    float *boxVis = (float *)(g_cfgShadow + 0x5f19d4);
    boxVis[0] = 0.0f; boxVis[1] = 1.0f; boxVis[2] = 0.3f; boxVis[3] = 1.0f;
    float *boxInv = (float *)(g_cfgShadow + 0x5f19e4);
    boxInv[0] = 1.0f; boxInv[1] = 0.2f; boxInv[2] = 0.2f; boxInv[3] = 1.0f;
    float *boneVis = (float *)(g_cfgShadow + 0x5f19f4);
    boneVis[0] = 0.0f; boneVis[1] = 1.0f; boneVis[2] = 0.3f; boneVis[3] = 1.0f;
    float *boneInv = (float *)(g_cfgShadow + 0x5f1a04);
    boneInv[0] = 1.0f; boneInv[1] = 0.2f; boneInv[2] = 0.2f; boneInv[3] = 1.0f;
    float *cntCol = (float *)(g_cfgShadow + 0x5f1a14);
    cntCol[0] = 1.0f; cntCol[1] = 1.0f; cntCol[2] = 1.0f; cntCol[3] = 1.0f;
    *(float *)(g_cfgShadow + 0x5f1a24) = 24.0f;
    float *txtCol = (float *)(g_cfgShadow + 0x5f1a28);
    txtCol[0] = 1.0f; txtCol[1] = 1.0f; txtCol[2] = 1.0f; txtCol[3] = 1.0f;
    *(float *)(g_cfgShadow + 0x5f1a38) = 12.0f;

    // Misc defaults (0x5f1a50..)
    *(float *)(g_cfgShadow + 0x5f1a54) = 1.3333f;
    *(float *)(g_cfgShadow + 0x5f1a5c) = 720.0f;
    *(float *)(g_cfgShadow + 0x5f1a64) = 0.045f;

    // Settings defaults (0x5f1a68..)
    g_cfgShadow[0x5f1a68] = 1; // Streamproof
    float *acc = (float *)(g_cfgShadow + 0x5f1aa4);
    acc[0] = 0.04f; acc[1] = 0.52f; acc[2] = 1.0f; acc[3] = 1.0f;
}

uintptr_t iris_standalone_fake_base(void) {
    init_default_cfg();
    return (uintptr_t)g_cfgShadow;
}

#pragma mark - IL2CPP Dynamic Resolver (Free Fire 1.135 / OB56)

typedef struct { float x, y, z; } Vec3;
typedef struct { float x, y, z, w; } Quat;

static void *(*p_il2cpp_domain_get)(void) = NULL;
static void **(*p_il2cpp_domain_get_assemblies)(void *domain, size_t *size) = NULL;
static void *(*p_il2cpp_assembly_get_image)(void *assembly) = NULL;
static void *(*p_il2cpp_class_from_name)(void *image, const char *ns, const char *name) = NULL;
static void *(*p_il2cpp_class_get_method_from_name)(void *klass, const char *name, int argsCount) = NULL;
static void *(*p_il2cpp_class_get_fields)(void *klass, void **iter) = NULL;
static const char *(*p_il2cpp_field_get_name)(void *field) = NULL;
static size_t (*p_il2cpp_field_get_offset)(void *field) = NULL;
static void *(*p_il2cpp_object_get_class)(void *obj) = NULL;
static void *(*p_il2cpp_class_get_parent)(void *klass) = NULL;
static void *(*p_il2cpp_class_get_type)(void *klass) = NULL;
static void *(*p_il2cpp_type_get_object)(void *type) = NULL;
static void *(*p_il2cpp_runtime_invoke)(void *method, void *obj, void **params, void **exc) = NULL;
static void *(*p_il2cpp_thread_attach)(void *domain) = NULL;
static BOOL  (*p_il2cpp_method_is_instance)(void *method) = NULL;

static BOOL g_il2cppReady = NO;
static void *g_clsPlayer = NULL;
static void *g_playerSysType = NULL;
static void *g_clsPlayerMgr = NULL;
static void *(*fn_GetMergedPlayers)(void *mgr) = NULL;
static void *g_clsCam = NULL;
static void *g_camSysType = NULL;
static void *g_mFindObjectsOfType = NULL;
static void *(*fn_CurrentMatch)(void) = NULL;
static void *(*fn_CurrentLocalPlayer)(void) = NULL;
static void *(*fn_GetLocalPlayerOrObServer)(void) = NULL;
static BOOL  (*fn_FacadeIsLocalTeammate)(void *player) = NULL;

static void *(*fn_GetHeadTF)(void *player) = NULL;
static void *(*fn_GetHipTF)(void *player) = NULL;
static void *(*fn_RootTF)(void *player) = NULL;
static void *(*fn_GetLHandTF)(void *player) = NULL;
static void *(*fn_GetRHandTF)(void *player) = NULL;
static void *(*fn_GetLAnkleTF)(void *player) = NULL;
static void *(*fn_GetRAnkleTF)(void *player) = NULL;

static float (*fn_GetCurHP)(void *player) = NULL;
static float (*fn_GetMaxHP)(void *player) = NULL;
static BOOL  (*fn_GetIsDieing)(void *player) = NULL;
static BOOL  (*fn_GetIsDead)(void *player) = NULL;
static BOOL  (*fn_IsLocalPlayer)(void *player) = NULL;
static BOOL  (*fn_IsLocalTeammate)(void *player) = NULL;
static int   (*fn_GetTeamIndex)(void *player) = NULL;
static void *(*fn_GetNickName)(void *player) = NULL;
static BOOL  (*fn_IsInVehicle)(void *player) = NULL;
static BOOL  (*fn_IsVisible)(void *player) = NULL;
static BOOL  (*fn_GetIsAvatarInitialized)(void *player) = NULL;
static BOOL  (*fn_IsFiring)(void *player) = NULL;
static BOOL  (*fn_GetIsSighting)(void *player) = NULL;
static Quat  (*fn_GetAimRotation)(void *player) = NULL;
static void  (*fn_SetAimRotation)(void *player, Quat q, BOOL b) = NULL;
static void *(*fn_GetAttributes)(void *player) = NULL;

static void  (*fn_AttrSetScatterRate)(void *attrs, float v) = NULL;
static void  (*fn_AttrSetScatterRateSighting)(void *attrs, float v) = NULL;
static void  (*fn_AttrSetStreetBoyScatter)(void *attrs, float v) = NULL;
static void  (*fn_AttrSetFireIntervalScale)(void *attrs, float v) = NULL;

static void  (*fn_SetAutoFire)(BOOL enabled) = NULL;
static void  (*fn_EnableAutoPickup)(void) = NULL;
static void  (*fn_SetAutoPickupSwitch)(BOOL enabled) = NULL;
static void  (*fn_DoAutoPickUp)(void) = NULL;

static void *(*fn_CameraMain)(void) = NULL;
static void  (*fn_WorldToScreenInjected)(void *cam, Vec3 *pos, int eye, Vec3 *out) = NULL;
static void  (*fn_CameraWorldToCamInjected)(void *cam, float *outMat16) = NULL;
static void  (*fn_CameraProjInjected)(void *cam, float *outMat16) = NULL;
static void  (*fn_CameraSetAspect)(void *cam, float aspect) = NULL;
static void *(*fn_CameraCurrent)(void) = NULL;
static void *(*fn_ComponentGetTransform)(void *comp) = NULL;
static int   (*fn_ScreenGetWidth)(void) = NULL;
static int   (*fn_ScreenGetHeight)(void) = NULL;
static void  (*fn_TransformGetPosInjected)(void *tf, Vec3 *out) = NULL;
static void  (*fn_RenderSettingsSetFog)(BOOL fog) = NULL;

static void *method_ptr(void *klass, const char *name, int argsCount) {
    if (!klass || !p_il2cpp_class_get_method_from_name) return NULL;
    void *m = p_il2cpp_class_get_method_from_name(klass, name, argsCount);
    return m ? *(void **)m : NULL;
}

static void *static_method_ptr(void *klass, const char *name, int argsCount) {
    if (!klass || !p_il2cpp_class_get_method_from_name || !p_il2cpp_method_is_instance) return NULL;
    void *m = p_il2cpp_class_get_method_from_name(klass, name, argsCount);
    if (!m || p_il2cpp_method_is_instance(m)) return NULL;
    return *(void **)m;
}

static void *find_class_in_domain(const char *ns, const char *name) {
    if (!p_il2cpp_domain_get || !p_il2cpp_domain_get_assemblies) return NULL;
    void *dom = p_il2cpp_domain_get();
    if (!dom) return NULL;
    size_t count = 0;
    void **asms = p_il2cpp_domain_get_assemblies(dom, &count);
    for (size_t i = 0; i < count; i++) {
        void *img = p_il2cpp_assembly_get_image(asms[i]);
        if (!img) continue;
        void *cls = p_il2cpp_class_from_name(img, ns, name);
        if (cls) return cls;
    }
    return NULL;
}

static void *uf_dlsym(void *ufHandle, const char *sym) {
    void *p = ufHandle ? dlsym(ufHandle, sym) : NULL;
    return p ? p : dlsym(RTLD_DEFAULT, sym);
}

static inline BOOL is_unity_alive(const void *obj);
static void (*orig_MJG_LateUpdate)(void *self, void *methodInfo) = NULL;
static Quat (*orig_GetAimRotation)(void *player, void *methodInfo) = NULL;
static volatile int g_hookAimPending = 0;
static void * volatile g_hookAimLocal = NULL;
static Quat g_hookAimQuat = {0, 0, 0, 1};

static void hook_MJG_LateUpdate(void *self, void *methodInfo) {
    if (orig_MJG_LateUpdate) orig_MJG_LateUpdate(self, methodInfo);
    if (self && self == g_hookAimLocal && __atomic_load_n(&g_hookAimPending, __ATOMIC_ACQUIRE) && is_unity_alive(self) && fn_SetAimRotation) {
        fn_SetAimRotation(self, g_hookAimQuat, YES);
    }
}

static Quat hook_GetAimRotation(void *player, void *methodInfo) {
    if (__atomic_load_n(&g_hookAimPending, __ATOMIC_ACQUIRE) && player && player == g_hookAimLocal) {
        return g_hookAimQuat;
    }
    return orig_GetAimRotation ? orig_GetAimRotation(player, methodInfo) : (Quat){0, 0, 0, 1};
}

static void hook_noop_void(void *a, void *b, void *c, void *d) { (void)a; (void)b; (void)c; (void)d; }

static BOOL resolve_il2cpp(void) {
    if (g_il2cppReady) return YES;

    void *ufHandle = NULL;
    uint32_t icnt = _dyld_image_count();
    for (uint32_t i = 0; i < icnt; i++) {
        const char *iname = _dyld_get_image_name(i);
        if (iname && strstr(iname, "UnityFramework")) {
            ufHandle = dlopen(iname, RTLD_NOLOAD);
            break;
        }
    }

    p_il2cpp_domain_get = uf_dlsym(ufHandle, "il2cpp_domain_get");
    p_il2cpp_domain_get_assemblies = uf_dlsym(ufHandle, "il2cpp_domain_get_assemblies");
    p_il2cpp_assembly_get_image = uf_dlsym(ufHandle, "il2cpp_assembly_get_image");
    p_il2cpp_class_from_name = uf_dlsym(ufHandle, "il2cpp_class_from_name");
    p_il2cpp_class_get_method_from_name = uf_dlsym(ufHandle, "il2cpp_class_get_method_from_name");
    p_il2cpp_class_get_fields = uf_dlsym(ufHandle, "il2cpp_class_get_fields");
    p_il2cpp_field_get_name = uf_dlsym(ufHandle, "il2cpp_field_get_name");
    p_il2cpp_field_get_offset = uf_dlsym(ufHandle, "il2cpp_field_get_offset");
    p_il2cpp_object_get_class = uf_dlsym(ufHandle, "il2cpp_object_get_class");
    p_il2cpp_class_get_parent = uf_dlsym(ufHandle, "il2cpp_class_get_parent");
    p_il2cpp_class_get_type = uf_dlsym(ufHandle, "il2cpp_class_get_type");
    p_il2cpp_type_get_object = uf_dlsym(ufHandle, "il2cpp_type_get_object");
    p_il2cpp_runtime_invoke = uf_dlsym(ufHandle, "il2cpp_runtime_invoke");
    p_il2cpp_thread_attach = uf_dlsym(ufHandle, "il2cpp_thread_attach");
    p_il2cpp_method_is_instance = uf_dlsym(ufHandle, "il2cpp_method_is_instance");

    if (!p_il2cpp_domain_get || !p_il2cpp_class_from_name || !p_il2cpp_class_get_method_from_name) {
        return NO;
    }

    void *dom = p_il2cpp_domain_get();
    if (!dom) return NO;
    if (p_il2cpp_thread_attach) p_il2cpp_thread_attach(dom);

    void *clsFacade = find_class_in_domain("COW", "GameFacade");
    void *clsPlayer = find_class_in_domain("COW.GamePlay", "Player");
    void *clsAttrs  = find_class_in_domain("COW.GamePlay", "PlayerAttributes");
    void *clsSet    = find_class_in_domain("COW", "GameSettingData");
    void *clsPickup = find_class_in_domain("COW", "AutoPickUpHelper");
    void *clsCam    = find_class_in_domain("UnityEngine", "Camera");
    void *clsScreen = find_class_in_domain("UnityEngine", "Screen");
    void *clsObj    = find_class_in_domain("UnityEngine", "Object");
    void *clsComp   = find_class_in_domain("UnityEngine", "Component");
    void *clsTf     = find_class_in_domain("UnityEngine", "Transform");
    void *clsRS     = find_class_in_domain("UnityEngine", "RenderSettings");

    if (!clsFacade || !clsPlayer || !clsCam || !clsTf) return NO;
    g_clsPlayer = clsPlayer;
    g_clsCam = clsCam;
    g_clsPlayerMgr = find_class_in_domain("COW.GamePlay", "HGLGCJPLLHH");
    if (g_clsPlayerMgr) {
        fn_GetMergedPlayers = method_ptr(g_clsPlayerMgr, "ICECFHAFBJC", 0);
    }
    if (p_il2cpp_class_get_type && p_il2cpp_type_get_object) {
        void *t = p_il2cpp_class_get_type(clsPlayer);
        if (t) g_playerSysType = p_il2cpp_type_get_object(t);
        void *ct = p_il2cpp_class_get_type(clsCam);
        if (ct) g_camSysType = p_il2cpp_type_get_object(ct);
    }
    if (clsObj) {
        g_mFindObjectsOfType = p_il2cpp_class_get_method_from_name(clsObj, "FindObjectsOfType", 1);
    }

    fn_CurrentMatch         = method_ptr(clsFacade, "CurrentMatch", 0);
    fn_CurrentLocalPlayer   = method_ptr(clsFacade, "CurrentLocalPlayer", 0);
    fn_GetLocalPlayerOrObServer = method_ptr(clsFacade, "GetLocalPlayerOrObServer", 0);
    fn_FacadeIsLocalTeammate = static_method_ptr(clsFacade, "IsLocalTeammate", 1);

    if (!orig_MJG_LateUpdate && p_il2cpp_class_get_method_from_name) {
        void *mLate = p_il2cpp_class_get_method_from_name(clsPlayer, "LateUpdate", 0);
        if (mLate && *(void **)mLate && *(void **)mLate != (void *)hook_MJG_LateUpdate) {
            orig_MJG_LateUpdate = (void (*)(void *, void *))(*(void **)mLate);
            *(void **)mLate = (void *)hook_MJG_LateUpdate;
        }
    }

    fn_GetHeadTF            = method_ptr(clsPlayer, "GetHeadTF", 0);
    fn_GetHipTF             = method_ptr(clsPlayer, "GetHipTF", 0);
    fn_RootTF               = method_ptr(clsPlayer, "RootTF", 0);
    fn_GetLHandTF           = method_ptr(clsPlayer, "get_LeftHandTF", 0);
    fn_GetRHandTF           = method_ptr(clsPlayer, "get_RightHandTF", 0);
    fn_GetLAnkleTF          = method_ptr(clsPlayer, "GetLeftAnkleTF", 0);
    fn_GetRAnkleTF          = method_ptr(clsPlayer, "GetRightAnkleTF", 0);

    fn_GetCurHP             = method_ptr(clsPlayer, "get_CurHP", 0);
    fn_GetMaxHP             = method_ptr(clsPlayer, "get_MaxHP", 0);
    fn_GetIsDieing          = method_ptr(clsPlayer, "get_IsDieing", 0);
    fn_GetIsDead            = method_ptr(clsPlayer, "get_IsDead", 0);
    fn_IsLocalPlayer        = method_ptr(clsPlayer, "IsLocalPlayer", 0);
    fn_IsLocalTeammate      = method_ptr(clsPlayer, "IsLocalTeammate", 0);
    fn_GetTeamIndex         = method_ptr(clsPlayer, "get_TeamIndex", 0);
    fn_GetNickName          = method_ptr(clsPlayer, "get_NickName", 0);
    fn_IsInVehicle          = method_ptr(clsPlayer, "IsInVehicle", 0);
    fn_IsVisible            = method_ptr(clsPlayer, "IsVisible", 0);
    fn_GetIsAvatarInitialized = method_ptr(clsPlayer, "get_IsAvatarInitialized", 0);
    fn_IsFiring             = method_ptr(clsPlayer, "IsFiring", 0);
    fn_GetIsSighting        = method_ptr(clsPlayer, "get_IsSighting", 0);
    fn_GetAimRotation       = method_ptr(clsPlayer, "GetAimRotation", 0);
    if (!orig_GetAimRotation && p_il2cpp_class_get_method_from_name) {
        void *mGetAim = p_il2cpp_class_get_method_from_name(clsPlayer, "GetAimRotation", 0);
        if (mGetAim && *(void **)mGetAim && *(void **)mGetAim != (void *)hook_GetAimRotation) {
            orig_GetAimRotation = (Quat (*)(void *, void *))(*(void **)mGetAim);
            *(void **)mGetAim = (void *)hook_GetAimRotation;
        }
    }
    fn_SetAimRotation       = method_ptr(clsPlayer, "SetAimRotation", 2);
    fn_GetAttributes        = method_ptr(clsPlayer, "get_Attributes", 0);

    if (clsAttrs) {
        fn_AttrSetScatterRate         = method_ptr(clsAttrs, "set_SkillScatterRate", 1);
        fn_AttrSetScatterRateSighting = method_ptr(clsAttrs, "set_SkillScatterRateSighting", 1);
        fn_AttrSetStreetBoyScatter    = method_ptr(clsAttrs, "set_SkillStreetBoyScatterMaxScale", 1);
        fn_AttrSetFireIntervalScale   = method_ptr(clsAttrs, "set_FireIntervalScale", 1);
    }
    if (clsSet) {
        fn_SetAutoFire = static_method_ptr(clsSet, "SetAutoFire", 1);
    }
    if (clsPickup) {
        fn_EnableAutoPickup    = static_method_ptr(clsPickup, "EnableAutoPickupFunction", 0);
        fn_SetAutoPickupSwitch = static_method_ptr(clsPickup, "SetAutoPickupSwitch", 1);
        fn_DoAutoPickUp        = static_method_ptr(clsPickup, "DoAutoPickUp", 0);
    }

    fn_CameraMain           = method_ptr(clsCam, "get_main", 0);
    fn_CameraCurrent        = method_ptr(clsCam, "get_current", 0);
    fn_WorldToScreenInjected = method_ptr(clsCam, "WorldToScreenPoint_Injected", 3);
    fn_CameraWorldToCamInjected = method_ptr(clsCam, "get_worldToCameraMatrix_Injected", 1);
    fn_CameraProjInjected   = method_ptr(clsCam, "get_projectionMatrix_Injected", 1);
    fn_CameraSetAspect      = method_ptr(clsCam, "set_aspect", 1);
    fn_ComponentGetTransform = clsComp ? method_ptr(clsComp, "get_transform", 0) : NULL;
    if (clsScreen) {
        fn_ScreenGetWidth   = static_method_ptr(clsScreen, "get_width", 0);
        fn_ScreenGetHeight  = static_method_ptr(clsScreen, "get_height", 0);
    }
    fn_TransformGetPosInjected = method_ptr(clsTf, "get_position_Injected", 1);
    fn_RenderSettingsSetFog = clsRS ? method_ptr(clsRS, "set_fog", 1) : NULL;

    void *clsEvt = find_class_in_domain("COW", "EventLogger");
    if (clsEvt && p_il2cpp_class_get_method_from_name) {
        const char *repNames[2] = { "LogReportCheat", "LogReportCheatInHistory" };
        for (int i = 0; i < 2; i++) {
            for (int argc = 0; argc <= 12; argc++) {
                void *mRep = p_il2cpp_class_get_method_from_name(clsEvt, repNames[i], argc);
                if (mRep && *(void **)mRep && *(void **)mRep != (void *)hook_noop_void) {
                    *(void **)mRep = (void *)hook_noop_void;
                }
            }
        }
    }

    g_il2cppReady = (fn_CurrentMatch && fn_CameraMain && fn_WorldToScreenInjected && fn_TransformGetPosInjected);
    return g_il2cppReady;
}

static inline BOOL is_valid_ptr(const void *p) {
    uintptr_t v = (uintptr_t)p;
    return v > 0x100000000ULL && v < 0x800000000000ULL && (v & 7) == 0;
}

static inline BOOL safe_read_ptr(const void *addr, void **out) {
    if (!is_valid_ptr(addr)) return NO;
    vm_size_t outSz = 0;
    void *tmp = NULL;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)addr, sizeof(void *), (vm_address_t)&tmp, &outSz) != KERN_SUCCESS || outSz != sizeof(void *)) {
        return NO;
    }
    if (out) *out = tmp;
    return YES;
}

static inline BOOL safe_read_i32(const void *addr, int32_t *out) {
    uintptr_t v = (uintptr_t)addr;
    if (v <= 0x100000000ULL || v >= 0x800000000000ULL) return NO;
    vm_size_t outSz = 0;
    int32_t tmp = 0;
    if (vm_read_overwrite(mach_task_self(), (vm_address_t)addr, sizeof(int32_t), (vm_address_t)&tmp, &outSz) != KERN_SUCCESS || outSz != sizeof(int32_t)) {
        return NO;
    }
    if (out) *out = tmp;
    return YES;
}

static inline BOOL safe_read_bytes(const void *addr, void *out, size_t sz) {
    uintptr_t v = (uintptr_t)addr;
    if (v <= 0x100000000ULL || v >= 0x800000000000ULL || sz == 0) return NO;
    vm_size_t outSz = 0;
    return vm_read_overwrite(mach_task_self(), (vm_address_t)addr, (vm_size_t)sz, (vm_address_t)out, &outSz) == KERN_SUCCESS && outSz == (vm_size_t)sz;
}

static NSString *il2cpp_str_to_ns(void *strObj) {
    if (!is_valid_ptr(strObj)) return @"";
    int32_t len = 0;
    if (!safe_read_i32((const uint8_t *)strObj + 0x10, &len) || len <= 0 || len > 128) return @"";
    unichar buf[128];
    if (!safe_read_bytes((const uint8_t *)strObj + 0x14, buf, (size_t)len * sizeof(unichar))) return @"";
    return [[NSString alloc] initWithCharacters:buf length:(NSUInteger)len];
}

static inline BOOL is_unity_alive(const void *obj) {
    void *cached = NULL;
    if (!safe_read_ptr((const uint8_t *)obj + 0x10, &cached)) return NO;
    return is_valid_ptr(cached);
}

static int g_diagMatch = 0;
static int g_diagPlayers = 0;
static int g_diagCam = 0;

static inline BOOL is_player_instance(const void *p) {
    void *c = NULL;
    if (!safe_read_ptr(p, &c) || !is_valid_ptr(c)) return NO;
    if (!is_unity_alive(p)) return NO;
    while (is_valid_ptr(c)) {
        if (c == g_clsPlayer) return YES;
        c = p_il2cpp_class_get_parent ? p_il2cpp_class_get_parent(c) : NULL;
    }
    return NO;
}

static int collect_players_from_list(void *listObj, void **outPlayers, int maxPlayers) {
    if (!is_valid_ptr(listObj)) return 0;
    void *items = NULL;
    int32_t size = 0;
    if (!safe_read_ptr((const uint8_t *)listObj + 0x10, &items) || !is_valid_ptr(items)) return 0;
    if (!safe_read_i32((const uint8_t *)listObj + 0x18, &size) || size <= 0 || size > 256) return 0;
    int n = 0;
    for (int i = 0; i < size && n < maxPlayers; i++) {
        void *p = NULL;
        if (safe_read_ptr((const uint8_t *)items + 0x20 + (size_t)i * sizeof(void *), &p) && is_player_instance(p)) {
            outPlayers[n++] = p;
        }
    }
    return n;
}

static int collect_players_from_dict_stride(void *dictObj, size_t stride, size_t valOff, void **outPlayers, int maxPlayers) {
    void *entries = NULL;
    if (!safe_read_ptr((const uint8_t *)dictObj + 0x18, &entries) || !is_valid_ptr(entries)) return 0;
    int32_t count = 0;
    int32_t maxLen = 0;
    if (!safe_read_i32((const uint8_t *)dictObj + 0x20, &count) || count <= 0 || count > 256) return 0;
    if (!safe_read_i32((const uint8_t *)entries + 0x18, &maxLen) || maxLen <= 0 || maxLen > 512) return 0;
    if (count > maxLen) count = maxLen;
    uint8_t buf[256 * 40];
    size_t readSz = (size_t)count * stride;
    if (readSz > sizeof(buf)) return 0;
    if (!safe_read_bytes((const uint8_t *)entries + 0x20, buf, readSz)) return 0;
    int n = 0;
    for (int i = 0; i < count && n < maxPlayers; i++) {
        const uint8_t *ent = buf + (size_t)i * stride;
        int32_t hashCode = *(const int32_t *)(ent + 0x00);
        if (hashCode < 0) continue;
        void *p = *(void * const *)(ent + valOff);
        if (!is_player_instance(p)) continue;
        BOOL dup = NO;
        for (int j = 0; j < n; j++) {
            if (outPlayers[j] == p) { dup = YES; break; }
        }
        if (!dup) outPlayers[n++] = p;
    }
    return n;
}

static int collect_players_from_dict(void *dictObj, void **outPlayers, int maxPlayers) {
    int n = collect_players_from_dict_stride(dictObj, 0x28, 0x20, outPlayers, maxPlayers);
    if (n > 0) return n;
    return collect_players_from_dict_stride(dictObj, 0x18, 0x10, outPlayers, maxPlayers);
}

static void *s_cachedMgrMatch = NULL;
static uintptr_t s_cachedMgrOff = 0;

static int collect_players_from_mgr(void *cand, void **outPlayers, int maxPlayers) {
    void *d1 = NULL, *d2 = NULL;
    safe_read_ptr((const uint8_t *)cand + 0x128, &d1);
    safe_read_ptr((const uint8_t *)cand + 0x140, &d2);
    int n = collect_players_from_dict(d1, outPlayers, maxPlayers);
    if (n < maxPlayers) {
        void *tmp[100];
        int n2 = collect_players_from_dict(d2, tmp, 100);
        for (int i = 0; i < n2 && n < maxPlayers; i++) {
            BOOL dup = NO;
            for (int j = 0; j < n; j++) {
                if (outPlayers[j] == tmp[i]) { dup = YES; break; }
            }
            if (!dup) outPlayers[n++] = tmp[i];
        }
    }
    if (n == 0 && fn_GetMergedPlayers) {
        n = collect_players_from_list(fn_GetMergedPlayers(cand), outPlayers, maxPlayers);
    }
    return n;
}

static int collect_players_safe(void *match, void **outPlayers, int maxPlayers, BOOL allowFallback) {
    int n = 0;
    if (is_valid_ptr(match) && g_clsPlayerMgr) {
        if (match == s_cachedMgrMatch && s_cachedMgrOff != 0) {
            void *cand = NULL, *klass = NULL;
            if (safe_read_ptr((const uint8_t *)match + s_cachedMgrOff, &cand) &&
                safe_read_ptr(cand, &klass) && klass == g_clsPlayerMgr) {
                n = collect_players_from_mgr(cand, outPlayers, maxPlayers);
            } else {
                s_cachedMgrOff = 0;
            }
        }
        if (n == 0 && s_cachedMgrOff == 0) {
            for (uintptr_t off = 0x10; off <= 0x200; off += 8) {
                void *cand = NULL, *klass = NULL;
                if (!safe_read_ptr((const uint8_t *)match + off, &cand)) continue;
                if (!safe_read_ptr(cand, &klass) || klass != g_clsPlayerMgr) continue;
                s_cachedMgrMatch = match;
                s_cachedMgrOff = off;
                n = collect_players_from_mgr(cand, outPlayers, maxPlayers);
                break;
            }
        }
    }
    if (n > 0 || !allowFallback || !g_mFindObjectsOfType || !g_playerSysType || !p_il2cpp_runtime_invoke) return n;
    void *args[1] = { g_playerSysType };
    void *exc = NULL;
    void *arr = p_il2cpp_runtime_invoke(g_mFindObjectsOfType, NULL, args, &exc);
    if (exc || !is_valid_ptr(arr)) return n;
    int32_t arrLen = 0;
    if (!safe_read_i32((const uint8_t *)arr + 0x18, &arrLen) || arrLen <= 0 || arrLen > 256) return n;
    for (int i = 0; i < arrLen && n < maxPlayers; i++) {
        void *p = NULL;
        if (!safe_read_ptr((const uint8_t *)arr + 0x20 + (size_t)i * sizeof(void *), &p)) continue;
        if (!is_player_instance(p)) continue;
        BOOL dup = NO;
        for (int j = 0; j < n; j++) {
            if (outPlayers[j] == p) { dup = YES; break; }
        }
        if (!dup) outPlayers[n++] = p;
    }
    return n;
}

static void *resolve_camera_safe(BOOL allowFallback) {
    void *cam = fn_CameraMain ? fn_CameraMain() : NULL;
    if (is_unity_alive(cam)) return cam;
    cam = fn_CameraCurrent ? fn_CameraCurrent() : NULL;
    if (is_unity_alive(cam)) return cam;
    if (allowFallback && g_mFindObjectsOfType && g_camSysType && p_il2cpp_runtime_invoke) {
        void *args[1] = { g_camSysType };
        void *exc = NULL;
        void *arr = p_il2cpp_runtime_invoke(g_mFindObjectsOfType, NULL, args, &exc);
        if (!exc && is_valid_ptr(arr)) {
            int32_t arrLen = 0;
            if (safe_read_i32((const uint8_t *)arr + 0x18, &arrLen) && arrLen > 0 && arrLen <= 64) {
                for (int i = 0; i < arrLen; i++) {
                    void *c = NULL, *klass = NULL;
                    if (safe_read_ptr((const uint8_t *)arr + 0x20 + (size_t)i * sizeof(void *), &c) &&
                        is_unity_alive(c) && safe_read_ptr(c, &klass) && klass == g_clsCam) {
                        return c;
                    }
                }
            }
        }
    }
    return NULL;
}

NSString *iris_standalone_status(void) {
    return [NSString stringWithFormat:@"IL2CPP:%@ Match:%@ Players:%d Cam:%@",
            g_il2cppReady ? @"OK" : @"NO",
            g_diagMatch ? @"OK" : @"NO",
            g_diagPlayers,
            g_diagCam ? @"OK" : @"NO"];
}

BOOL iris_reset_guest_account(void) {
    if (!resolve_il2cpp() && !p_il2cpp_runtime_invoke) return NO;
    if (!p_il2cpp_runtime_invoke) return NO;
    void *clsMSDK = find_class_in_domain("GarenaMSDK", "GarenaMSDKMgr");
    if (!clsMSDK) return NO;
    void *mInst = p_il2cpp_class_get_method_from_name(clsMSDK, "get_Instance", 0);
    void *mReset = p_il2cpp_class_get_method_from_name(clsMSDK, "ResetGuest", 0);
    if (!mInst || !mReset) return NO;
    void *exc = NULL;
    void *inst = p_il2cpp_runtime_invoke(mInst, NULL, NULL, &exc);
    if (exc || !inst) return NO;
    exc = NULL;
    p_il2cpp_runtime_invoke(mReset, inst, NULL, &exc);
    return (exc == NULL);
}

#pragma mark - Anti-Ban Layer (Standalone Mach-O GOT Rebinding + ObjC Swizzle)

static char g_bundleRoot[1024] = {0};
static size_t g_bundleRootLen = 0;
static char g_cleanRoot[1024] = {0};
static size_t g_cleanRootLen = 0;
static BOOL g_cleanStaged = NO;

static BOOL is_hidden_path_or_dylib(const char *p) {
    if (!p) return NO;
    return (strstr(p, "iriskeygate") != NULL ||
            strstr(p, "fluorite.zip") != NULL ||
            strstr(p, "libFluorite") != NULL ||
            strstr(p, "libsubstrate") != NULL ||
            strstr(p, "ellekit") != NULL ||
            strstr(p, "MobileSubstrate") != NULL ||
            strstr(p, "CydiaSubstrate") != NULL ||
            strstr(p, "SignedByEsign") != NULL ||
            strstr(p, "/var/jb") != NULL ||
            strstr(p, "Cydia.app") != NULL ||
            strstr(p, "Sileo.app") != NULL ||
            strstr(p, "/usr/sbin/sshd") != NULL);
}

static const char *redirect_clean_path(const char *p, char *buf, size_t bufSz) {
    if (!p || !g_cleanStaged || g_bundleRootLen == 0 || g_cleanRootLen == 0) return p;
    if (strncmp(p, g_bundleRoot, g_bundleRootLen) != 0) return p;
    const char *rel = p + g_bundleRootLen;
    if (*rel == '/') rel++;
    if (strcmp(rel, "FreeFire") == 0 ||
        strcmp(rel, "Info.plist") == 0 ||
        strcmp(rel, "_CodeSignature/CodeResources") == 0 ||
        strcmp(rel, "Frameworks/DataDomeSDK.framework/DataDomeSDK") == 0 ||
        strcmp(rel, "Frameworks/UnityFramework.framework/UnityFramework") == 0) {
        snprintf(buf, bufSz, "%s/%s", g_cleanRoot, rel);
        return buf;
    }
    return p;
}

static BOOL write_zip_entry(FILE *zf, uint32_t lfh_off, uint16_t method, uint32_t comp_sz, uint32_t uncomp_sz, NSString *dstPath) {
    if (fseeko(zf, (off_t)lfh_off, SEEK_SET) != 0) return NO;
    uint8_t lfh[30];
    if (fread(lfh, 1, 30, zf) != 30 || memcmp(lfh, "PK\x03\x04", 4) != 0) return NO;
    uint16_t nlen = *(uint16_t *)(lfh + 26);
    uint16_t xlen = *(uint16_t *)(lfh + 28);
    if (fseeko(zf, (off_t)(nlen + xlen), SEEK_CUR) != 0) return NO;

    [[NSFileManager defaultManager] createDirectoryAtPath:[dstPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    FILE *out = fopen(dstPath.UTF8String, "wb");
    if (!out) return NO;

    BOOL ok = YES;
    if (method == 0) {
        uint8_t buf[65536];
        uint32_t rem = uncomp_sz;
        while (rem > 0) {
            size_t chunk = rem > sizeof(buf) ? sizeof(buf) : rem;
            if (fread(buf, 1, chunk, zf) != chunk || fwrite(buf, 1, chunk, out) != chunk) { ok = NO; break; }
            rem -= (uint32_t)chunk;
        }
    } else if (method == 8) {
        z_stream zs;
        memset(&zs, 0, sizeof(zs));
        if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) { fclose(out); return NO; }
        uint8_t inb[65536], outb[65536];
        uint32_t rem = comp_sz;
        int ret = Z_OK;
        while (rem > 0 && ret != Z_STREAM_END) {
            size_t chunk = rem > sizeof(inb) ? sizeof(inb) : rem;
            if (fread(inb, 1, chunk, zf) != chunk) { ok = NO; break; }
            rem -= (uint32_t)chunk;
            zs.next_in = inb;
            zs.avail_in = (uInt)chunk;
            do {
                zs.next_out = outb;
                zs.avail_out = sizeof(outb);
                ret = inflate(&zs, Z_NO_FLUSH);
                if (ret == Z_STREAM_ERROR || ret == Z_DATA_ERROR || ret == Z_MEM_ERROR) { ok = NO; break; }
                size_t have = sizeof(outb) - zs.avail_out;
                if (have > 0 && fwrite(outb, 1, have, out) != have) { ok = NO; break; }
            } while (zs.avail_out == 0 && ok);
            if (!ok) break;
        }
        inflateEnd(&zs);
    } else {
        ok = NO;
    }
    fclose(out);
    return ok;
}

static void iris_stage_fluorite_zip(void) {
    NSString *bPath = [NSBundle mainBundle].bundlePath;
    if (bPath.length > 0) {
        strlcpy(g_bundleRoot, bPath.UTF8String, sizeof(g_bundleRoot));
        g_bundleRootLen = strlen(g_bundleRoot);
    }
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (!caches) return;
    NSString *cleanDir = [caches stringByAppendingPathComponent:@"iris_clean"];
    strlcpy(g_cleanRoot, cleanDir.UTF8String, sizeof(g_cleanRoot));
    g_cleanRootLen = strlen(g_cleanRoot);

    NSString *marker = [cleanDir stringByAppendingPathComponent:@".staged_v1"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:marker]) {
        g_cleanStaged = YES;
        return;
    }
    NSString *zipPath = [bPath stringByAppendingPathComponent:@"fluorite.zip"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:zipPath]) return;

    static BOOL s_stagingScheduled = NO;
    if (s_stagingScheduled) return;
    s_stagingScheduled = YES;

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        static BOOL s_started = NO;
        if (s_started) return;
        s_started = YES;

        UIWindow *w = nil;
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *cand in ((UIWindowScene *)s).windows) {
                    if (cand.isKeyWindow) { w = cand; break; }
                }
                if (!w) w = ((UIWindowScene *)s).windows.firstObject;
                if (w) break;
            }
        }
        UILabel *toast = nil;
        if (w) {
            toast = [[UILabel alloc] initWithFrame:CGRectMake((w.bounds.size.width - 280) * 0.5, (w.bounds.size.height - 64) * 0.5, 280, 64)];
            toast.backgroundColor = [UIColor colorWithRed:0.14 green:0.15 blue:0.17 alpha:0.96];
            toast.textColor = [UIColor whiteColor];
            toast.textAlignment = NSTextAlignmentCenter;
            toast.numberOfLines = 2;
            toast.layer.cornerRadius = 14;
            toast.clipsToBounds = YES;
            toast.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
            toast.text = @"Setup\nStaging anti-ban...";
            [w addSubview:toast];
            [w bringSubviewToFront:toast];
        }

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            FILE *zf = fopen(zipPath.UTF8String, "rb");
            if (!zf) return;
            fseeko(zf, 0, SEEK_END);
            off_t fsz = ftello(zf);
            off_t searchStart = fsz > 65557 ? fsz - 65557 : 0;
            fseeko(zf, searchStart, SEEK_SET);
            size_t tailSz = (size_t)(fsz - searchStart);
            uint8_t *tail = (uint8_t *)malloc(tailSz);
            if (!tail || fread(tail, 1, tailSz, zf) != tailSz) { free(tail); fclose(zf); return; }

            off_t eocdOff = -1;
            for (ssize_t i = (ssize_t)tailSz - 22; i >= 0; i--) {
                if (memcmp(tail + i, "PK\x05\x06", 4) == 0) { eocdOff = i; break; }
            }
            if (eocdOff < 0) { free(tail); fclose(zf); return; }
            uint32_t cdSize = *(uint32_t *)(tail + eocdOff + 12);
            uint32_t cdOffset = *(uint32_t *)(tail + eocdOff + 16);
            free(tail);

            uint8_t *cd = (uint8_t *)malloc(cdSize);
            if (!cd || fseeko(zf, (off_t)cdOffset, SEEK_SET) != 0 || fread(cd, 1, cdSize, zf) != cdSize) {
                free(cd); fclose(zf); return;
            }

            const char *targets[5] = {
                "FreeFire",
                "Info.plist",
                "_CodeSignature/CodeResources",
                "Frameworks/DataDomeSDK.framework/DataDomeSDK",
                "Frameworks/UnityFramework.framework/UnityFramework"
            };
            int extracted = 0;
            uint32_t pos = 0;
            while (pos + 46 <= cdSize) {
                if (memcmp(cd + pos, "PK\x01\x02", 4) != 0) break;
                uint16_t method = *(uint16_t *)(cd + pos + 10);
                uint32_t compSz = *(uint32_t *)(cd + pos + 20);
                uint32_t uncompSz = *(uint32_t *)(cd + pos + 24);
                uint16_t nlen = *(uint16_t *)(cd + pos + 28);
                uint16_t xlen = *(uint16_t *)(cd + pos + 30);
                uint16_t clen = *(uint16_t *)(cd + pos + 32);
                uint32_t lfhOff = *(uint32_t *)(cd + pos + 42);
                if (pos + 46 + nlen <= cdSize) {
                    char nameBuf[512];
                    size_t copyLen = nlen < sizeof(nameBuf) - 1 ? nlen : sizeof(nameBuf) - 1;
                    memcpy(nameBuf, cd + pos + 46, copyLen);
                    nameBuf[copyLen] = '\0';
                    for (int t = 0; t < 5; t++) {
                        if (strcmp(nameBuf, targets[t]) == 0) {
                            NSString *dst = [cleanDir stringByAppendingPathComponent:[NSString stringWithUTF8String:targets[t]]];
                            if (write_zip_entry(zf, lfhOff, method, compSz, uncompSz, dst)) extracted++;
                            break;
                        }
                    }
                }
                pos += 46 + nlen + xlen + clen;
            }
            free(cd);
            fclose(zf);

            if (extracted == 5) {
                [@"1" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
                g_cleanStaged = YES;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (toast) {
                        toast.text = @"Setup\nStaging complete — reopen the app.";
                        [toast.superview bringSubviewToFront:toast];
                    }
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        exit(0);
                    });
                });
            }
        });
    }];
}

static uint32_t (*orig_dyld_image_count)(void) = NULL;
static const char *(*orig_dyld_get_image_name)(uint32_t image_index) = NULL;
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t image_index) = NULL;
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t image_index) = NULL;
static void (*orig_dyld_register_func_for_add_image)(void (*func)(const struct mach_header *, intptr_t)) = NULL;
static int (*orig_dladdr)(const void *addr, Dl_info *info) = NULL;
static int (*orig_sysctlbyname)(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) = NULL;
static int (*orig_openat)(int fd, const char *path, int oflag, ...) = NULL;

static uint32_t map_dyld_index(uint32_t logical_idx) {
    uint32_t total = orig_dyld_image_count ? orig_dyld_image_count() : _dyld_image_count();
    uint32_t seen = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : _dyld_get_image_name(i);
        if (is_hidden_path_or_dylib(n)) continue;
        if (seen == logical_idx) return i;
        seen++;
    }
    return UINT32_MAX;
}

static uint32_t hook_dyld_image_count(void) {
    uint32_t total = orig_dyld_image_count ? orig_dyld_image_count() : _dyld_image_count();
    uint32_t cnt = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : _dyld_get_image_name(i);
        if (!is_hidden_path_or_dylib(n)) cnt++;
    }
    return cnt;
}

static const char *hook_dyld_get_image_name(uint32_t image_index) {
    uint32_t real_i = map_dyld_index(image_index);
    if (real_i == UINT32_MAX) return NULL;
    return orig_dyld_get_image_name ? orig_dyld_get_image_name(real_i) : NULL;
}

static const struct mach_header *hook_dyld_get_image_header(uint32_t image_index) {
    uint32_t real_i = map_dyld_index(image_index);
    if (real_i == UINT32_MAX) return NULL;
    return orig_dyld_get_image_header ? orig_dyld_get_image_header(real_i) : NULL;
}

static intptr_t hook_dyld_get_image_vmaddr_slide(uint32_t image_index) {
    uint32_t real_i = map_dyld_index(image_index);
    if (real_i == UINT32_MAX) return 0;
    return orig_dyld_get_image_vmaddr_slide ? orig_dyld_get_image_vmaddr_slide(real_i) : 0;
}

static void (*g_userAddImageCbs[16])(const struct mach_header *, intptr_t);
static int g_userAddImageCbCount = 0;
static void hook_dyld_add_image_trampoline(const struct mach_header *mh, intptr_t slide) {
    if (!mh) return;
    uint32_t total = orig_dyld_image_count ? orig_dyld_image_count() : _dyld_image_count();
    for (uint32_t i = 0; i < total; i++) {
        const struct mach_header *ih = orig_dyld_get_image_header ? orig_dyld_get_image_header(i) : _dyld_get_image_header(i);
        if (ih == mh) {
            const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : _dyld_get_image_name(i);
            if (is_hidden_path_or_dylib(n)) return;
            break;
        }
    }
    for (int k = 0; k < g_userAddImageCbCount; k++) {
        if (g_userAddImageCbs[k]) g_userAddImageCbs[k](mh, slide);
    }
}

static void hook_dyld_register_func_for_add_image(void (*func)(const struct mach_header *, intptr_t)) {
    if (!func) return;
    uint32_t total = orig_dyld_image_count ? orig_dyld_image_count() : _dyld_image_count();
    for (uint32_t i = 0; i < total; i++) {
        const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : _dyld_get_image_name(i);
        if (is_hidden_path_or_dylib(n)) continue;
        const struct mach_header *mh = orig_dyld_get_image_header ? orig_dyld_get_image_header(i) : _dyld_get_image_header(i);
        intptr_t sl = orig_dyld_get_image_vmaddr_slide ? orig_dyld_get_image_vmaddr_slide(i) : _dyld_get_image_vmaddr_slide(i);
        if (mh) func(mh, sl);
    }
    if (g_userAddImageCbCount < 16) {
        BOOL first = (g_userAddImageCbCount == 0);
        g_userAddImageCbs[g_userAddImageCbCount++] = func;
        if (first && orig_dyld_register_func_for_add_image) {
            orig_dyld_register_func_for_add_image(hook_dyld_add_image_trampoline);
        }
    }
}

static int hook_dladdr(const void *addr, Dl_info *info) {
    int r = orig_dladdr ? orig_dladdr(addr, info) : 0;
    if (r != 0 && info && info->dli_fname && is_hidden_path_or_dylib(info->dli_fname)) {
        info->dli_fname = "/usr/lib/system/libdyld.dylib";
        info->dli_sname = "_dyld_get_image_name";
    }
    return r;
}

static int hook_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctlbyname ? orig_sysctlbyname(name, oldp, oldlenp, newp, newlen) : -1;
    if (ret == 0 && name && strstr(name, "proc") && oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *kp = (struct kinfo_proc *)oldp;
        kp->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}

static int hook_openat(int fd, const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
    }
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    if (!orig_openat) return -1;
    return (oflag & O_CREAT) ? orig_openat(fd, rp, oflag, mode) : orig_openat(fd, rp, oflag);
}

static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) = NULL;
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    int ret = orig_sysctl ? orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen) : -1;
    if (ret == 0 && name && namelen >= 3 && name[0] == CTL_KERN && name[1] == KERN_PROC && name[2] == KERN_PROC_PID && oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *kp = (struct kinfo_proc *)oldp;
        kp->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}

static int (*orig_access)(const char *path, int amode) = NULL;
static int hook_access(const char *path, int amode) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    return orig_access ? orig_access(rp, amode) : -1;
}

static int (*orig_stat)(const char *path, struct stat *buf) = NULL;
static int hook_stat(const char *path, struct stat *buf) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    return orig_stat ? orig_stat(rp, buf) : -1;
}

static int (*orig_lstat)(const char *path, struct stat *buf) = NULL;
static int hook_lstat(const char *path, struct stat *buf) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    return orig_lstat ? orig_lstat(rp, buf) : -1;
}

static int (*orig_open)(const char *path, int oflag, ...) = NULL;
static int hook_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
    }
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    if (!orig_open) return -1;
    return (oflag & O_CREAT) ? orig_open(rp, oflag, mode) : orig_open(rp, oflag);
}

static FILE *(*orig_fopen)(const char *path, const char *mode) = NULL;
static FILE *hook_fopen(const char *path, const char *mode) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return NULL;
    }
    char rbuf[1024];
    const char *rp = redirect_clean_path(path, rbuf, sizeof(rbuf));
    return orig_fopen ? orig_fopen(rp, mode) : NULL;
}

typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} IrisRebind;

static void rebind_symbols_in_image(const struct mach_header *mh, intptr_t slide, IrisRebind *rebinds, size_t count) {
    if (!mh || mh->magic != MH_MAGIC_64) return;
    const struct mach_header_64 *mh64 = (const struct mach_header_64 *)mh;
    const uint8_t *cmd_ptr = (const uint8_t *)(mh64 + 1);

    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    const struct segment_command_64 *linkedit = NULL;

    for (uint32_t i = 0; i < mh64->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmd_ptr;
        if (lc->cmd == LC_SYMTAB) symtab = (const struct symtab_command *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysymtab = (const struct dysymtab_command *)lc;
        else if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit = seg;
        }
        cmd_ptr += lc->cmdsize;
    }
    if (!symtab || !dysymtab || !linkedit || dysymtab->nindirectsyms == 0) return;

    uintptr_t linkedit_base = (uintptr_t)slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *syms = (const struct nlist_64 *)(linkedit_base + symtab->symoff);
    const char *strtab = (const char *)(linkedit_base + symtab->stroff);
    const uint32_t *indirect_syms = (const uint32_t *)(linkedit_base + dysymtab->indirectsymoff);

    cmd_ptr = (const uint8_t *)(mh64 + 1);
    for (uint32_t i = 0; i < mh64->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmd_ptr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            BOOL isData = (strcmp(seg->segname, SEG_DATA) == 0);
            BOOL isDataConst = (strcmp(seg->segname, "__DATA_CONST") == 0);
            if (isData || isDataConst) {
                const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    uint32_t stype = secs[j].flags & SECTION_TYPE;
                    if (stype != S_LAZY_SYMBOL_POINTERS && stype != S_NON_LAZY_SYMBOL_POINTERS) continue;
                    if (secs[j].reserved1 + (secs[j].size / sizeof(void *)) > dysymtab->nindirectsyms) continue;

                    void **ptrs = (void **)((uintptr_t)slide + secs[j].addr);
                    uint32_t nptrs = (uint32_t)(secs[j].size / sizeof(void *));
                    if (isDataConst && nptrs > 0) {
                        vm_address_t pStart = (vm_address_t)ptrs & ~(vm_page_size - 1);
                        vm_size_t pLen = (((vm_address_t)(ptrs + nptrs) + vm_page_size - 1) & ~(vm_page_size - 1)) - pStart;
                        if (vm_protect(mach_task_self(), pStart, pLen, FALSE, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) {
                            continue;
                        }
                    }
                    for (uint32_t k = 0; k < nptrs; k++) {
                        uint32_t sym_idx = indirect_syms[secs[j].reserved1 + k];
                        if (sym_idx == INDIRECT_SYMBOL_ABS || sym_idx == INDIRECT_SYMBOL_LOCAL || sym_idx >= symtab->nsyms) continue;
                        uint32_t str_off = syms[sym_idx].n_un.n_strx;
                        if (str_off == 0) continue;
                        const char *sname = strtab + str_off;
                        if (sname[0] != '_') continue;
                        for (size_t r = 0; r < count; r++) {
                            if (strcmp(sname + 1, rebinds[r].name) == 0) {
                                if (rebinds[r].replaced && !*rebinds[r].replaced && ptrs[k] != rebinds[r].replacement) {
                                    *rebinds[r].replaced = ptrs[k];
                                }
                                ptrs[k] = rebinds[r].replacement;
                                break;
                            }
                        }
                    }
                }
            }
        }
        cmd_ptr += lc->cmdsize;
    }
}

static BOOL (*orig_fileExistsAtPath)(id self, SEL _cmd, NSString *path) = NULL;
static BOOL hook_fileExistsAtPath(id self, SEL _cmd, NSString *path) {
    if (path && is_hidden_path_or_dylib(path.UTF8String)) return NO;
    return orig_fileExistsAtPath ? orig_fileExistsAtPath(self, _cmd, path) : NO;
}

static NSArray<NSString *> *(*orig_contentsOfDir)(id self, SEL _cmd, NSString *path, NSError **err) = NULL;
static NSArray<NSString *> *hook_contentsOfDir(id self, SEL _cmd, NSString *path, NSError **err) {
    NSArray<NSString *> *res = orig_contentsOfDir ? orig_contentsOfDir(self, _cmd, path, err) : nil;
    if (!res) return nil;
    NSMutableArray<NSString *> *filtered = [NSMutableArray arrayWithCapacity:res.count];
    for (NSString *item in res) {
        if (!is_hidden_path_or_dylib(item.UTF8String)) [filtered addObject:item];
    }
    return filtered;
}

static NSDictionary *(*orig_infoDictionary)(id self, SEL _cmd) = NULL;
static NSDictionary *hook_infoDictionary(id self, SEL _cmd) {
    if (g_cleanStaged && self == [NSBundle mainBundle]) {
        NSString *cleanPlist = [NSString stringWithFormat:@"%s/Info.plist", g_cleanRoot];
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:cleanPlist];
        if (d) return d;
    }
    return orig_infoDictionary ? orig_infoDictionary(self, _cmd) : nil;
}

static NSString *(*orig_executablePath)(id self, SEL _cmd) = NULL;
static NSString *hook_executablePath(id self, SEL _cmd) {
    if (g_cleanStaged && self == [NSBundle mainBundle]) {
        return [NSString stringWithFormat:@"%s/FreeFire", g_cleanRoot];
    }
    return orig_executablePath ? orig_executablePath(self, _cmd) : nil;
}

static NSUncaughtExceptionHandler *g_prevExHandler = NULL;
static void iris_safe_exception_handler(NSException *ex) {
    if (g_prevExHandler) g_prevExHandler(ex);
}

static void iris_antiban_init(void) {
    static BOOL inited = NO;
    if (inited) return;
    inited = YES;

    iris_stage_fluorite_zip();

    g_prevExHandler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(iris_safe_exception_handler);

    Method fm = class_getInstanceMethod([NSFileManager class], @selector(fileExistsAtPath:));
    if (fm) orig_fileExistsAtPath = (BOOL (*)(id, SEL, NSString *))method_setImplementation(fm, (IMP)hook_fileExistsAtPath);
    Method fcd = class_getInstanceMethod([NSFileManager class], @selector(contentsOfDirectoryAtPath:error:));
    if (fcd) orig_contentsOfDir = (NSArray<NSString *> *(*)(id, SEL, NSString *, NSError **))method_setImplementation(fcd, (IMP)hook_contentsOfDir);
    Method bid = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
    if (bid) orig_infoDictionary = (NSDictionary *(*)(id, SEL))method_setImplementation(bid, (IMP)hook_infoDictionary);
    Method bep = class_getInstanceMethod([NSBundle class], @selector(executablePath));
    if (bep) orig_executablePath = (NSString *(*)(id, SEL))method_setImplementation(bep, (IMP)hook_executablePath);

    IrisRebind rebinds[] = {
        { "_dyld_image_count",                    (void *)hook_dyld_image_count,                    (void **)&orig_dyld_image_count },
        { "_dyld_get_image_name",                 (void *)hook_dyld_get_image_name,                 (void **)&orig_dyld_get_image_name },
        { "_dyld_get_image_header",               (void *)hook_dyld_get_image_header,               (void **)&orig_dyld_get_image_header },
        { "_dyld_get_image_vmaddr_slide",         (void *)hook_dyld_get_image_vmaddr_slide,         (void **)&orig_dyld_get_image_vmaddr_slide },
        { "_dyld_register_func_for_add_image",    (void *)hook_dyld_register_func_for_add_image,    (void **)&orig_dyld_register_func_for_add_image },
        { "dladdr",                               (void *)hook_dladdr,                               (void **)&orig_dladdr },
        { "sysctl",                               (void *)hook_sysctl,                               (void **)&orig_sysctl },
        { "sysctlbyname",                         (void *)hook_sysctlbyname,                         (void **)&orig_sysctlbyname },
        { "access",                               (void *)hook_access,                               (void **)&orig_access },
        { "stat",                                 (void *)hook_stat,                                 (void **)&orig_stat },
        { "lstat",                                (void *)hook_lstat,                                (void **)&orig_lstat },
        { "open",                                 (void *)hook_open,                                 (void **)&orig_open },
        { "openat",                               (void *)hook_openat,                               (void **)&orig_openat },
        { "fopen",                                (void *)hook_fopen,                                (void **)&orig_fopen },
    };
    uint32_t cnt = _dyld_image_count();
    for (uint32_t i = 0; i < cnt; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        if (strstr(name, "UnityFramework") || strstr(name, "DataDomeSDK") || strstr(name, "FreeFire.app/FreeFire")) {
            rebind_symbols_in_image(_dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i), rebinds, sizeof(rebinds) / sizeof(rebinds[0]));
        }
    }
}

#pragma mark - Standalone ESP Overlay & Frame Loop

#define IRIS_MTL_MAX_VERTS 32768

typedef struct __attribute__((packed)) {
    float x;
    float y;
    uint8_t r;
    uint8_t g;
    uint8_t b;
    uint8_t a;
} IrisMtlVert;

static IrisMtlVert g_snapVerts[2][IRIS_MTL_MAX_VERTS];
static uint32_t g_snapCounts[2] = {0, 0};
static volatile int g_activeSnap = 0;

static IrisMtlVert *g_writeBuf = NULL;
static uint32_t g_writeCount = 0;
static float g_writeW = 1.0f;
static float g_writeH = 1.0f;
static int g_writeBackIdx = 1;

static void mtl_begin_snapshot(float w, float h) {
    g_writeW = (w > 1.0f) ? w : 1.0f;
    g_writeH = (h > 1.0f) ? h : 1.0f;
    g_writeBackIdx = 1 - __atomic_load_n(&g_activeSnap, __ATOMIC_RELAXED);
    g_writeBuf = g_snapVerts[g_writeBackIdx];
    g_writeCount = 0;
}

static void mtl_publish_snapshot(void) {
    g_snapCounts[g_writeBackIdx] = g_writeCount;
    __atomic_store_n(&g_activeSnap, g_writeBackIdx, __ATOMIC_RELEASE);
    g_writeBuf = NULL;
}

static void mtl_clear_snapshot(void) {
    int back = 1 - __atomic_load_n(&g_activeSnap, __ATOMIC_RELAXED);
    g_snapCounts[back] = 0;
    __atomic_store_n(&g_activeSnap, back, __ATOMIC_RELEASE);
}

static CADisplayLink *g_espLink = nil;
static BOOL g_saVerified = NO;
static BOOL g_saHasFlu = NO;
static BOOL g_saStreamproof = YES;

static id<MTLDevice> g_mtlDev = nil;
static id<MTLLibrary> g_mtlLib = nil;
static id<MTLRenderPipelineState> g_mtlPipeline = nil;
static MTLPixelFormat g_mtlPixelFormat = MTLPixelFormatInvalid;
static id<MTLBuffer> g_mtlRing[3] = {nil, nil, nil};
static uint32_t g_mtlRingIdx = 0;
static __thread BOOL t_inPresent = NO;

static void (*orig_presentDrawable)(id self, SEL _cmd, id<MTLDrawable> drawable) = NULL;
static void (*orig_presentDrawableAtTime)(id self, SEL _cmd, id<MTLDrawable> drawable, CFTimeInterval t) = NULL;
static void (*orig_presentDrawableAfterMin)(id self, SEL _cmd, id<MTLDrawable> drawable, CFTimeInterval d) = NULL;

static void iris_encode_esp_on_drawable(id<MTLCommandBuffer> cb, id<MTLDrawable> drawable) {
    if (!g_saVerified || g_saHasFlu || !cb || !drawable) return;
    if (![drawable respondsToSelector:@selector(texture)]) return;
    id<MTLTexture> tex = ((id<CAMetalDrawable>)drawable).texture;
    if (!tex) return;
    if ((tex.usage & MTLTextureUsageRenderTarget) == 0) return;
    if (tex.width < 300 || tex.height < 300) return;

    int idx = __atomic_load_n(&g_activeSnap, __ATOMIC_ACQUIRE);
    uint32_t cnt = g_snapCounts[idx];
    if (cnt == 0 || cnt > IRIS_MTL_MAX_VERTS) return;

    id<MTLDevice> dev = cb.device;
    if (!dev) return;

    @synchronized([NSProcessInfo processInfo]) {
        if (g_mtlDev != dev) {
            g_mtlDev = dev;
            g_mtlLib = nil;
            g_mtlPipeline = nil;
            g_mtlPixelFormat = MTLPixelFormatInvalid;
            for (int i = 0; i < 3; i++) g_mtlRing[i] = nil;
        }
        if (!g_mtlLib) {
            NSString *src =
                @"#include <metal_stdlib>\n"
                 "using namespace metal;\n"
                 "struct VIn { float2 pos [[attribute(0)]]; float4 col [[attribute(1)]]; };\n"
                 "struct VOut { float4 pos [[position]]; float4 col; };\n"
                 "vertex VOut vs_esp(VIn in [[stage_in]]) {\n"
                 "  VOut o; o.pos = float4(in.pos, 0.0, 1.0); o.col = in.col; return o;\n"
                 "}\n"
                 "fragment float4 fs_esp(VOut in [[stage_in]]) { return in.col; }\n";
            NSError *err = nil;
            g_mtlLib = [dev newLibraryWithSource:src options:nil error:&err];
        }
        if (g_mtlLib && (!g_mtlPipeline || g_mtlPixelFormat != tex.pixelFormat)) {
            MTLVertexDescriptor *vd = [MTLVertexDescriptor vertexDescriptor];
            vd.attributes[0].format = MTLVertexFormatFloat2;
            vd.attributes[0].offset = 0;
            vd.attributes[0].bufferIndex = 0;
            vd.attributes[1].format = MTLVertexFormatUChar4Normalized;
            vd.attributes[1].offset = 8;
            vd.attributes[1].bufferIndex = 0;
            vd.layouts[0].stride = sizeof(IrisMtlVert);
            vd.layouts[0].stepFunction = MTLVertexStepFunctionPerVertex;

            MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
            pd.vertexFunction = [g_mtlLib newFunctionWithName:@"vs_esp"];
            pd.fragmentFunction = [g_mtlLib newFunctionWithName:@"fs_esp"];
            pd.vertexDescriptor = vd;
            pd.colorAttachments[0].pixelFormat = tex.pixelFormat;
            pd.colorAttachments[0].blendingEnabled = YES;
            pd.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
            pd.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
            pd.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
            pd.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
            NSError *err = nil;
            g_mtlPipeline = [dev newRenderPipelineStateWithDescriptor:pd error:&err];
            g_mtlPixelFormat = tex.pixelFormat;
        }
        if (!g_mtlPipeline) return;
        for (int i = 0; i < 3; i++) {
            if (!g_mtlRing[i]) {
                g_mtlRing[i] = [dev newBufferWithLength:IRIS_MTL_MAX_VERTS * sizeof(IrisMtlVert)
                                                options:MTLResourceStorageModeShared];
            }
        }
        uint32_t rIdx = (g_mtlRingIdx++) % 3;
        id<MTLBuffer> vbuf = g_mtlRing[rIdx];
        if (!vbuf) return;
        memcpy(vbuf.contents, g_snapVerts[idx], (size_t)cnt * sizeof(IrisMtlVert));

        MTLRenderPassDescriptor *rpd = [MTLRenderPassDescriptor renderPassDescriptor];
        rpd.colorAttachments[0].texture = tex;
        rpd.colorAttachments[0].loadAction = MTLLoadActionLoad;
        rpd.colorAttachments[0].storeAction = MTLStoreActionStore;

        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpd];
        if (enc) {
            [enc setRenderPipelineState:g_mtlPipeline];
            [enc setVertexBuffer:vbuf offset:0 atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:cnt];
            [enc endEncoding];
        }
    }
}

static void hook_presentDrawable(id self, SEL _cmd, id<MTLDrawable> drawable) {
    if (!t_inPresent) {
        t_inPresent = YES;
        iris_encode_esp_on_drawable((id<MTLCommandBuffer>)self, drawable);
        if (orig_presentDrawable) orig_presentDrawable(self, _cmd, drawable);
        t_inPresent = NO;
    } else if (orig_presentDrawable) {
        orig_presentDrawable(self, _cmd, drawable);
    }
}

static void hook_presentDrawableAtTime(id self, SEL _cmd, id<MTLDrawable> drawable, CFTimeInterval t) {
    if (!t_inPresent) {
        t_inPresent = YES;
        iris_encode_esp_on_drawable((id<MTLCommandBuffer>)self, drawable);
        if (orig_presentDrawableAtTime) orig_presentDrawableAtTime(self, _cmd, drawable, t);
        t_inPresent = NO;
    } else if (orig_presentDrawableAtTime) {
        orig_presentDrawableAtTime(self, _cmd, drawable, t);
    }
}

static void hook_presentDrawableAfterMin(id self, SEL _cmd, id<MTLDrawable> drawable, CFTimeInterval d) {
    if (!t_inPresent) {
        t_inPresent = YES;
        iris_encode_esp_on_drawable((id<MTLCommandBuffer>)self, drawable);
        if (orig_presentDrawableAfterMin) orig_presentDrawableAfterMin(self, _cmd, drawable, d);
        t_inPresent = NO;
    } else if (orig_presentDrawableAfterMin) {
        orig_presentDrawableAfterMin(self, _cmd, drawable, d);
    }
}

static void iris_metal_hook_init(void) {
    static BOOL s_hooked = NO;
    if (s_hooked) return;
    s_hooked = YES;
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if (!dev) return;
    id<MTLCommandQueue> q = [dev newCommandQueue];
    id<MTLCommandBuffer> tmp = [q commandBuffer];
    if (!tmp) return;
    Class cbCls = object_getClass(tmp);
    if (!cbCls) return;

    Method m1 = class_getInstanceMethod(cbCls, @selector(presentDrawable:));
    if (m1) orig_presentDrawable = (void (*)(id, SEL, id<MTLDrawable>))method_setImplementation(m1, (IMP)hook_presentDrawable);
    Method m2 = class_getInstanceMethod(cbCls, @selector(presentDrawable:atTime:));
    if (m2) orig_presentDrawableAtTime = (void (*)(id, SEL, id<MTLDrawable>, CFTimeInterval))method_setImplementation(m2, (IMP)hook_presentDrawableAtTime);
    Method m3 = class_getInstanceMethod(cbCls, @selector(presentDrawable:afterMinimumDuration:));
    if (m3) orig_presentDrawableAfterMin = (void (*)(id, SEL, id<MTLDrawable>, CFTimeInterval))method_setImplementation(m3, (IMP)hook_presentDrawableAfterMin);
}

// Compact 5x7 column-major bitmap font for ASCII 32..126 (5 bytes/char, bit0=top row..bit6=bottom row)
static const uint8_t kIrisFont5x7[95][5] = {
    {0x00,0x00,0x00,0x00,0x00},{0x00,0x00,0x5F,0x00,0x00},{0x00,0x07,0x00,0x07,0x00},{0x14,0x7F,0x14,0x7F,0x14},
    {0x24,0x2A,0x7F,0x2A,0x12},{0x23,0x13,0x08,0x64,0x62},{0x36,0x49,0x55,0x22,0x50},{0x00,0x05,0x03,0x00,0x00},
    {0x00,0x1C,0x22,0x41,0x00},{0x00,0x41,0x22,0x1C,0x00},{0x14,0x08,0x3E,0x08,0x14},{0x08,0x08,0x3E,0x08,0x08},
    {0x00,0x50,0x30,0x00,0x00},{0x08,0x08,0x08,0x08,0x08},{0x00,0x60,0x60,0x00,0x00},{0x20,0x10,0x08,0x04,0x02},
    {0x3E,0x51,0x49,0x45,0x3E},{0x00,0x42,0x7F,0x40,0x00},{0x42,0x61,0x51,0x49,0x46},{0x21,0x41,0x45,0x4B,0x31},
    {0x18,0x14,0x12,0x7F,0x10},{0x27,0x45,0x45,0x45,0x39},{0x3C,0x4A,0x49,0x49,0x30},{0x01,0x71,0x09,0x05,0x03},
    {0x36,0x49,0x49,0x49,0x36},{0x06,0x49,0x49,0x29,0x1E},{0x00,0x36,0x36,0x00,0x00},{0x00,0x56,0x36,0x00,0x00},
    {0x08,0x14,0x22,0x41,0x00},{0x14,0x14,0x14,0x14,0x14},{0x00,0x41,0x22,0x14,0x08},{0x02,0x01,0x51,0x09,0x06},
    {0x32,0x49,0x79,0x41,0x3E},{0x7E,0x11,0x11,0x11,0x7E},{0x7F,0x49,0x49,0x49,0x36},{0x3E,0x41,0x41,0x41,0x22},
    {0x7F,0x41,0x41,0x22,0x1C},{0x7F,0x49,0x49,0x49,0x41},{0x7F,0x09,0x09,0x09,0x01},{0x3E,0x41,0x49,0x49,0x7A},
    {0x7F,0x08,0x08,0x08,0x7F},{0x00,0x41,0x7F,0x41,0x00},{0x20,0x40,0x41,0x3F,0x01},{0x7F,0x08,0x14,0x22,0x41},
    {0x7F,0x40,0x40,0x40,0x40},{0x7F,0x02,0x0C,0x02,0x7F},{0x7F,0x04,0x08,0x10,0x7F},{0x3E,0x41,0x41,0x41,0x3E},
    {0x7F,0x09,0x09,0x09,0x06},{0x3E,0x41,0x51,0x21,0x5E},{0x7F,0x09,0x19,0x29,0x46},{0x46,0x49,0x49,0x49,0x31},
    {0x01,0x01,0x7F,0x01,0x01},{0x3F,0x40,0x40,0x40,0x3F},{0x1F,0x20,0x40,0x20,0x1F},{0x3F,0x40,0x38,0x40,0x3F},
    {0x63,0x14,0x08,0x14,0x63},{0x07,0x08,0x70,0x08,0x07},{0x61,0x51,0x49,0x45,0x43},{0x00,0x7F,0x41,0x41,0x00},
    {0x02,0x04,0x08,0x10,0x20},{0x00,0x41,0x41,0x7F,0x00},{0x04,0x02,0x01,0x02,0x04},{0x40,0x40,0x40,0x40,0x40},
    {0x00,0x01,0x02,0x04,0x00},{0x20,0x54,0x54,0x54,0x78},{0x7F,0x48,0x44,0x44,0x38},{0x38,0x44,0x44,0x44,0x20},
    {0x38,0x44,0x44,0x48,0x7F},{0x38,0x54,0x54,0x54,0x18},{0x08,0x7E,0x09,0x01,0x02},{0x0C,0x52,0x52,0x52,0x3E},
    {0x7F,0x08,0x04,0x04,0x78},{0x00,0x44,0x7D,0x40,0x00},{0x20,0x40,0x44,0x3D,0x00},{0x7F,0x10,0x28,0x44,0x00},
    {0x00,0x41,0x7F,0x40,0x00},{0x7C,0x04,0x18,0x04,0x78},{0x7C,0x08,0x04,0x04,0x78},{0x38,0x44,0x44,0x44,0x38},
    {0x7C,0x14,0x14,0x14,0x08},{0x08,0x14,0x14,0x18,0x7C},{0x7C,0x08,0x04,0x04,0x08},{0x48,0x54,0x54,0x54,0x20},
    {0x04,0x3F,0x44,0x40,0x20},{0x3C,0x40,0x40,0x20,0x7C},{0x1C,0x20,0x40,0x20,0x1C},{0x3C,0x40,0x30,0x40,0x3C},
    {0x44,0x28,0x10,0x28,0x44},{0x0C,0x50,0x50,0x50,0x3C},{0x44,0x64,0x54,0x4C,0x44},{0x00,0x08,0x36,0x41,0x00},
    {0x00,0x00,0x7F,0x00,0x00},{0x00,0x41,0x36,0x08,0x00},{0x10,0x08,0x08,0x10,0x08}
};

void iris_standalone_set_streamproof(BOOL enabled) {
    g_saStreamproof = enabled;
}

static CGFloat g_cachedScrW = 0;
static CGFloat g_cachedScrH = 0;
static float g_vpMatrix[16];
static BOOL g_hasVpMatrix = NO;

static void update_vp_matrix(void *cam) {
    g_hasVpMatrix = NO;
    if (!cam || !fn_CameraWorldToCamInjected || !fn_CameraProjInjected) return;
    float v[16], p[16];
    fn_CameraWorldToCamInjected(cam, v);
    fn_CameraProjInjected(cam, p);
    for (int col = 0; col < 4; col++) {
        for (int row = 0; row < 4; row++) {
            g_vpMatrix[col * 4 + row] =
                p[0 * 4 + row] * v[col * 4 + 0] +
                p[1 * 4 + row] * v[col * 4 + 1] +
                p[2 * 4 + row] * v[col * 4 + 2] +
                p[3 * 4 + row] * v[col * 4 + 3];
        }
    }
    g_hasVpMatrix = isfinite(g_vpMatrix[0]) && isfinite(g_vpMatrix[15]);
}

static BOOL w2s(void *cam, Vec3 world, CGFloat sw, CGFloat sh, CGPoint *outPt) {
    if (!cam) return NO;
    if (g_hasVpMatrix) {
        float cw = g_vpMatrix[3] * world.x + g_vpMatrix[7] * world.y + g_vpMatrix[11] * world.z + g_vpMatrix[15];
        if (cw <= 0.1f) return NO;
        float cx = g_vpMatrix[0] * world.x + g_vpMatrix[4] * world.y + g_vpMatrix[8]  * world.z + g_vpMatrix[12];
        float cy = g_vpMatrix[1] * world.x + g_vpMatrix[5] * world.y + g_vpMatrix[9]  * world.z + g_vpMatrix[13];
        float invW = 1.0f / cw;
        outPt->x = (cx * invW * 0.5f + 0.5f) * sw;
        outPt->y = (0.5f - cy * invW * 0.5f) * sh;
        return isfinite(outPt->x) && isfinite(outPt->y);
    }
    if (!fn_WorldToScreenInjected) return NO;
    Vec3 scr = {0, 0, 0};
    fn_WorldToScreenInjected(cam, &world, 2 /* MonoOrStereoscopicEye.Mono */, &scr);
    if (scr.z <= 0.1f) return NO;
    if (g_cachedScrW > 0 && g_cachedScrH > 0) {
        outPt->x = (scr.x / g_cachedScrW) * sw;
        outPt->y = sh - ((scr.y / g_cachedScrH) * sh);
    } else {
        CGFloat scale = [UIScreen mainScreen].scale;
        if (scale <= 0) scale = 1.0;
        outPt->x = scr.x / scale;
        outPt->y = sh - (scr.y / scale);
    }
    return YES;
}

static Quat look_rotation(Vec3 from, Vec3 to) {
    float dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z;
    float flen = sqrtf(dx*dx + dy*dy + dz*dz);
    if (flen <= 1e-6f) return (Quat){0, 0, 0, 1};
    float fx = dx / flen, fy = dy / flen, fz = dz / flen;

    float rlen = sqrtf(fx * fx + fz * fz);
    float rx, ry = 0.0f, rz;
    if (rlen <= 1e-6f) { rx = 1.0f; rz = 0.0f; }
    else { rx = fz / rlen; rz = -fx / rlen; }

    float ux = fy * rz - fz * ry;
    float uy = fz * rx - fx * rz;
    float uz = fx * ry - fy * rx;

    float m00 = rx, m01 = ry, m02 = rz;
    float m10 = ux, m11 = uy, m12 = uz;
    float m20 = fx, m21 = fy, m22 = fz;
    float trace = m00 + m11 + m22;
    Quat q;
    if (trace > 0.0f) {
        float s = sqrtf(trace + 1.0f) * 2.0f;
        q.w = 0.25f * s; q.x = (m21 - m12) / s; q.y = (m02 - m20) / s; q.z = (m10 - m01) / s;
    } else if (m00 > m11 && m00 > m22) {
        float s = sqrtf(1.0f + m00 - m11 - m22) * 2.0f;
        q.w = (m21 - m12) / s; q.x = 0.25f * s; q.y = (m01 + m10) / s; q.z = (m02 + m20) / s;
    } else if (m11 > m22) {
        float s = sqrtf(1.0f + m11 - m00 - m22) * 2.0f;
        q.w = (m02 - m20) / s; q.x = (m01 + m10) / s; q.y = 0.25f * s; q.z = (m12 + m21) / s;
    } else {
        float s = sqrtf(1.0f + m22 - m00 - m11) * 2.0f;
        q.w = (m10 - m01) / s; q.x = (m02 + m20) / s; q.y = (m12 + m21) / s; q.z = 0.25f * s;
    }
    return q;
}

static Quat quat_slerp(Quat a, Quat b, float t) {
    t = fmaxf(0.0f, fminf(1.0f, t));
    float dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    if (dot < 0.0f) {
        b.x = -b.x; b.y = -b.y; b.z = -b.z; b.w = -b.w;
        dot = -dot;
    }
    Quat res;
    if (dot > 0.9995f) {
        res.x = a.x + t * (b.x - a.x);
        res.y = a.y + t * (b.y - a.y);
        res.z = a.z + t * (b.z - a.z);
        res.w = a.w + t * (b.w - a.w);
    } else {
        float theta0 = acosf(fmaxf(-1.0f, fminf(1.0f, dot)));
        float theta = theta0 * t;
        float sinTheta = sinf(theta);
        float sinTheta0 = sinf(theta0);
        float s0 = cosf(theta) - dot * sinTheta / sinTheta0;
        float s1 = sinTheta / sinTheta0;
        res.x = s0 * a.x + s1 * b.x;
        res.y = s0 * a.y + s1 * b.y;
        res.z = s0 * a.z + s1 * b.z;
        res.w = s0 * a.w + s1 * b.w;
    }
    float norm = sqrtf(res.x*res.x + res.y*res.y + res.z*res.z + res.w*res.w);
    if (norm > 1e-6f) {
        res.x /= norm; res.y /= norm; res.z /= norm; res.w /= norm;
    } else {
        res = (Quat){0, 0, 0, 1};
    }
    return res;
}

static BOOL get_tf_pos(void *tf, Vec3 *out) {
    if (!is_valid_ptr(tf) || !fn_TransformGetPosInjected) return NO;
    fn_TransformGetPosInjected(tf, out);
    return isfinite(out->x) && isfinite(out->y) && isfinite(out->z);
}

static Vec3 resolve_hitbox_pos(void *p, int32_t hitbox, void *cam, CGFloat sw, CGFloat sh, Vec3 headW, Vec3 rootW) {
    Vec3 hipW = rootW;
    if (fn_GetHipTF) {
        void *hipTF = fn_GetHipTF(p);
        if (hipTF) get_tf_pos(hipTF, &hipW);
    }
    switch (hitbox) {
        case 0: return headW; // Head
        case 1: return (Vec3){ headW.x * 0.78f + hipW.x * 0.22f, headW.y * 0.78f + hipW.y * 0.22f, headW.z * 0.78f + hipW.z * 0.22f }; // Neck
        case 2: return hipW;  // Hips
        case 3: return (Vec3){ (headW.x + hipW.x) * 0.5f, (headW.y + hipW.y) * 0.5f, (headW.z + hipW.z) * 0.5f }; // Spine
        case 4: { // Nearest (Head / Hip / Root)
            Vec3 cands[3] = { headW, hipW, rootW };
            float best = 1e9f;
            Vec3 chosen = headW;
            for (int k = 0; k < 3; k++) {
                CGPoint pt = {0};
                if (w2s(cam, cands[k], sw, sh, &pt)) {
                    float dx = (float)(pt.x - sw * 0.5f), dy = (float)(pt.y - sh * 0.5f);
                    float d = dx * dx + dy * dy;
                    if (d < best) { best = d; chosen = cands[k]; }
                }
            }
            return chosen;
        }
        case 5: // Randomized (Head / Hip / Spine)
        case 6: { // Cycle (Head / Hip / Spine)
            static uint32_t s_cycle = 0;
            uint32_t pick = (hitbox == 5) ? (uint32_t)arc4random_uniform(3) : (s_cycle++ % 3);
            if (pick == 0) return headW;
            if (pick == 1) return hipW;
            return (Vec3){ (headW.x + hipW.x) * 0.5f, (headW.y + hipW.y) * 0.5f, (headW.z + hipW.z) * 0.5f };
        }
        case 7:  // Arm
        case 9:  // Left arm
        case 11: // Left forearm
        case 13: if (fn_GetLHandTF) { Vec3 v; if (get_tf_pos(fn_GetLHandTF(p), &v)) return v; } return hipW;
        case 10: // Right arm
        case 12: // Right forearm
        case 14: if (fn_GetRHandTF) { Vec3 v; if (get_tf_pos(fn_GetRHandTF(p), &v)) return v; } return hipW;
        case 8:  // Leg
        case 15:
        case 17: if (fn_GetLAnkleTF) { Vec3 v; if (get_tf_pos(fn_GetLAnkleTF(p), &v)) return v; } return rootW;
        case 16:
        case 18: if (fn_GetRAnkleTF) { Vec3 v; if (get_tf_pos(fn_GetRAnkleTF(p), &v)) return v; } return rootW;
        default: return rootW; // Root fallback
    }
}

static float g_spinYaw = 0.0f;
static BOOL g_lastNoFog = NO;
static BOOL g_lastNoSpread = NO;
static BOOL g_lastAutoFire = NO;
static BOOL g_lastInstLoot = NO;

@interface IrisStandaloneDriver : NSObject
+ (void)onTick:(CADisplayLink *)link;
@end

@implementation IrisStandaloneDriver
+ (void)onTick:(CADisplayLink *)link {
    if (g_saHasFlu || !g_saVerified) {
        __atomic_store_n(&g_hookAimPending, NO, __ATOMIC_RELEASE);
        g_hookAimLocal = NULL;
        mtl_clear_snapshot();
        return;
    }
    init_default_cfg();

    UIWindow *win = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (s.activationState == UISceneActivationStateForegroundActive && [s isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)s).windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (!win) win = ((UIWindowScene *)s).windows.firstObject;
        }
    }
    if (!win) return;

    if (!resolve_il2cpp()) return;

    // Misc: NoFog & AspectRatio
    BOOL noFogOn = g_cfgShadow[0x5f1a50] != 0;
    if (fn_RenderSettingsSetFog) {
        if (noFogOn) {
            fn_RenderSettingsSetFog(NO);
            g_lastNoFog = YES;
        } else if (g_lastNoFog) {
            fn_RenderSettingsSetFog(YES);
            g_lastNoFog = NO;
        }
    }
    static int s_camTick = 0;
    void *match = fn_CurrentMatch();
    g_diagMatch = is_valid_ptr(match);
    void *local = fn_CurrentLocalPlayer ? fn_CurrentLocalPlayer() : NULL;
    if (!is_unity_alive(local) && fn_GetLocalPlayerOrObServer) {
        local = fn_GetLocalPlayerOrObServer();
    }
    if (!is_unity_alive(local)) local = NULL;
    if (local && fn_GetIsAvatarInitialized && !fn_GetIsAvatarInitialized(local)) {
        local = NULL;
    }

    static void *s_lastGoodCam = NULL;
    static int s_camMiss = 0;
    void *cam = resolve_camera_safe(g_diagMatch && local && ((s_camTick++ % 120) == 0));
    if (cam) {
        s_lastGoodCam = cam;
        s_camMiss = 0;
    } else if (g_diagMatch && local && is_unity_alive(s_lastGoodCam) && ++s_camMiss <= 5) {
        cam = s_lastGoodCam;
    } else {
        s_lastGoodCam = NULL;
    }
    g_diagCam = (cam != NULL);
    CGFloat sw = win.bounds.size.width;
    CGFloat sh = win.bounds.size.height;
    g_cachedScrW = fn_ScreenGetWidth ? (CGFloat)fn_ScreenGetWidth() : 0;
    g_cachedScrH = fn_ScreenGetHeight ? (CGFloat)fn_ScreenGetHeight() : 0;
    static BOOL g_lastAspect = NO;
    if (cam && fn_CameraSetAspect) {
        if (g_cfgShadow[0x5f1a53]) {
            float ratio = *(float *)(g_cfgShadow + 0x5f1a54);
            if (ratio >= 1.0f && ratio <= 2.5f) {
                fn_CameraSetAspect(cam, ratio);
                g_lastAspect = YES;
            }
        } else if (g_lastAspect && sw > 0 && sh > 0) {
            fn_CameraSetAspect(cam, (float)(sw / sh));
            g_lastAspect = NO;
        }
    }

    update_vp_matrix(cam);
    static void *s_cachedPlayers[100];
    static int s_cachedPCount = 0;
    static int s_listTick = 0;
    void *players[100];
    int pCount = 0;

    static void *s_lastMatch = NULL;
    static int s_findTick = 0;
    static void *s_nickPtrs[100];
    static NSString *s_nickVals[100];
    static int s_nickCount = 0;
    static void *s_trackTarget = NULL;
    static Vec3 s_trackLastPos = {0, 0, 0};
    static double s_trackLastTime = 0.0;

    if (!g_diagMatch || !local || match != s_lastMatch) {
        s_lastMatch = match;
        s_findTick = 0;
        s_listTick = 0;
        s_cachedPCount = 0;
        s_cachedMgrMatch = NULL;
        s_cachedMgrOff = 0;
        s_trackTarget = NULL;
        for (int k = 0; k < s_nickCount; k++) s_nickVals[k] = nil;
        s_nickCount = 0;
        if (!g_diagMatch || !local) {
            __atomic_store_n(&g_hookAimPending, 0, __ATOMIC_RELEASE);
            g_hookAimLocal = NULL;
        }
    }

    BOOL espOn = g_cfgShadow[0x5f19a8] != 0;
    BOOL aimOn = g_cfgShadow[0x5f15d8] != 0;
    if (g_diagMatch && local && (espOn || aimOn)) {
        if ((s_listTick++ % 8) == 0 || s_cachedPCount == 0) {
            BOOL allowFb = ((s_findTick++ % 15) == 0);
            void *fresh[100];
            int freshN = collect_players_safe(match, fresh, 100, allowFb);
            if (freshN > 0) {
                memcpy(s_cachedPlayers, fresh, (size_t)freshN * sizeof(void *));
                s_cachedPCount = freshN;
            }
        }
        for (int i = 0; i < s_cachedPCount; i++) {
            if (is_unity_alive(s_cachedPlayers[i])) players[pCount++] = s_cachedPlayers[i];
        }
    }
    g_diagPlayers = pCount;

    // Misc: NoSpread & ShotDelay via PlayerAttributes
    BOOL noSpreadOn = g_cfgShadow[0x5f1a51] != 0;
    BOOL autoFireOn = g_cfgShadow[0x5f1a61] != 0;
    if (local && fn_GetAttributes) {
        void *attrs = fn_GetAttributes(local);
        if (attrs && (uintptr_t)attrs > 0x100000) {
            if (noSpreadOn) {
                if (fn_AttrSetScatterRate) fn_AttrSetScatterRate(attrs, 0.0f);
                if (fn_AttrSetScatterRateSighting) fn_AttrSetScatterRateSighting(attrs, 0.0f);
                if (fn_AttrSetStreetBoyScatter) fn_AttrSetStreetBoyScatter(attrs, 0.0f);
                g_lastNoSpread = YES;
            } else if (g_lastNoSpread) {
                if (fn_AttrSetScatterRate) fn_AttrSetScatterRate(attrs, 1.0f);
                if (fn_AttrSetScatterRateSighting) fn_AttrSetScatterRateSighting(attrs, 1.0f);
                if (fn_AttrSetStreetBoyScatter) fn_AttrSetStreetBoyScatter(attrs, 1.0f);
                g_lastNoSpread = NO;
            }
            if (fn_AttrSetFireIntervalScale) {
                if (autoFireOn) {
                    float shotDelay = *(float *)(g_cfgShadow + 0x5f1a64);
                    if (!isfinite(shotDelay)) shotDelay = 0.045f;
                    float scale = 1.0f + fmaxf(0.0f, fminf(0.5f, shotDelay));
                    fn_AttrSetFireIntervalScale(attrs, scale);
                } else if (g_lastAutoFire) {
                    fn_AttrSetFireIntervalScale(attrs, 1.0f);
                }
            }
        }
    }

    // Misc: AutoFire toggle (GameSettingData)
    if (fn_SetAutoFire && autoFireOn != g_lastAutoFire) {
        fn_SetAutoFire(autoFireOn);
    }
    g_lastAutoFire = autoFireOn;

    // Misc: InstantLoot (AutoPickUpHelper)
    BOOL instLootOn = g_cfgShadow[0x5f1a52] != 0;
    if (instLootOn != g_lastInstLoot) {
        g_lastInstLoot = instLootOn;
        if (instLootOn && fn_EnableAutoPickup) fn_EnableAutoPickup();
        if (fn_SetAutoPickupSwitch) fn_SetAutoPickupSwitch(instLootOn);
    }
    static int lootTick = 0;
    if (instLootOn && fn_DoAutoPickUp && (++lootTick % 10 == 0)) {
        fn_DoAutoPickUp();
    }

    // Misc: Ghost Mode (COW.GamePlay.Player + 0x88C = NBIALNHJLEI / WaitForForceSync)
    static BOOL g_lastGhost = NO;
    BOOL ghostOn = g_cfgShadow[0x5f1a62] != 0;
    if (ghostOn || g_lastGhost) {
        if (local && is_valid_ptr(local)) {
            *(uint8_t *)((uint8_t *)local + 0x88C) = ghostOn ? 1 : 0;
            g_lastGhost = ghostOn;
        } else if (!ghostOn) {
            g_lastGhost = NO;
        }
    }

    static int s_missFrames = 0;
    if (!cam || !local || !g_diagMatch) {
        if (++s_missFrames >= 5) {
            mtl_clear_snapshot();
            __atomic_store_n(&g_hookAimPending, 0, __ATOMIC_RELEASE);
            g_hookAimLocal = NULL;
        }
        return;
    }
    s_missFrames = 0;

    BOOL espBox = g_cfgShadow[0x5f19aa] != 0;
    BOOL espLine = g_cfgShadow[0x5f19a9] != 0;
    BOOL espNick = g_cfgShadow[0x5f19ab] != 0;
    BOOL espHealth = g_cfgShadow[0x5f19ac] != 0;
    BOOL espDist = g_cfgShadow[0x5f19ad] != 0;
    BOOL espBone = g_cfgShadow[0x5f19ae] != 0;

    float textSize = *(float *)(g_cfgShadow + 0x5f1a38);
    if (!isfinite(textSize) || textSize < 8.0f) textSize = 12.0f;
    if (textSize > 32.0f) textSize = 32.0f;
    float glyphScale = fmaxf(1.2f, textSize / 7.5f);

    int32_t wIdx = *(int32_t *)(g_cfgShadow + 0x5f15e0);
    if (wIdx < 0 || wIdx > 9) wIdx = 0;
    uintptr_t slot = 0x5f15e8 + (uintptr_t)wIdx * 0x3c;
    if (wIdx > 0 && g_cfgShadow[slot + 0x00] == 0) slot = 0x5f15e8;

    int32_t hitboxIdx = *(int32_t *)(g_cfgShadow + slot + 0x20);
    int32_t priorityIdx = *(int32_t *)(g_cfgShadow + slot + 0x24);
    int32_t triggerOn = *(int32_t *)(g_cfgShadow + slot + 0x28);
    float aimFov = *(float *)(g_cfgShadow + slot + 0x2c);
    float aimMaxDist = *(float *)(g_cfgShadow + slot + 0x30);
    float aimSmooth = *(float *)(g_cfgShadow + slot + 0x34);
    if (!isfinite(aimFov)) aimFov = 160.0f;
    if (!isfinite(aimMaxDist)) aimMaxDist = 120.0f;
    if (!isfinite(aimSmooth)) aimSmooth = 0.5f;
    aimSmooth = fmaxf(0.0f, fminf(1.0f, aimSmooth));

    BOOL triggerActive = YES;
    if (aimOn && g_cfgShadow[slot + 0x01] && local) {
        if (triggerOn == 1) {
            triggerActive = fn_IsFiring ? fn_IsFiring(local) : YES;
        } else if (triggerOn == 2) {
            triggerActive = fn_GetIsSighting ? fn_GetIsSighting(local) : YES;
        } else if (triggerOn == 3) {
            BOOL firing = fn_IsFiring ? fn_IsFiring(local) : NO;
            BOOL sighting = fn_GetIsSighting ? fn_GetIsSighting(local) : NO;
            triggerActive = (fn_IsFiring || fn_GetIsSighting) ? (firing || sighting) : YES;
        }
    }

    BOOL needMetal = espOn || (aimOn && g_cfgShadow[slot + 0x08]);
    if (needMetal) mtl_begin_snapshot((float)sw, (float)sh);

    #define MTL_RGBA(arr, dr, dg, db, da, rO, gO, bO, aO) do { \
        const float *_c = (const float *)(arr); \
        rO = (uint8_t)(fmaxf(0.0f, fminf(1.0f, isfinite(_c[0]) ? _c[0] : (dr))) * 255.0f); \
        gO = (uint8_t)(fmaxf(0.0f, fminf(1.0f, isfinite(_c[1]) ? _c[1] : (dg))) * 255.0f); \
        bO = (uint8_t)(fmaxf(0.0f, fminf(1.0f, isfinite(_c[2]) ? _c[2] : (db))) * 255.0f); \
        aO = (uint8_t)(fmaxf(0.0f, fminf(1.0f, isfinite(_c[3]) ? _c[3] : (da))) * 255.0f); \
    } while (0)

    #define MTL_TRI(x1,y1, x2,y2, x3,y3, rr,gg,bb,aa) do { \
        if (g_writeBuf && g_writeCount + 3 <= IRIS_MTL_MAX_VERTS) { \
            float invW = 2.0f / g_writeW, invH = 2.0f / g_writeH; \
            IrisMtlVert *vp = g_writeBuf + g_writeCount; \
            vp[0] = (IrisMtlVert){ (x1)*invW - 1.0f, 1.0f - (y1)*invH, rr, gg, bb, aa }; \
            vp[1] = (IrisMtlVert){ (x2)*invW - 1.0f, 1.0f - (y2)*invH, rr, gg, bb, aa }; \
            vp[2] = (IrisMtlVert){ (x3)*invW - 1.0f, 1.0f - (y3)*invH, rr, gg, bb, aa }; \
            g_writeCount += 3; \
        } \
    } while (0)

    #define MTL_RECT_FILL(rx,ry, rw,rh, rr,gg,bb,aa) do { \
        float _x0 = (rx), _y0 = (ry), _x1 = _x0 + (rw), _y1 = _y0 + (rh); \
        MTL_TRI(_x0,_y0, _x1,_y0, _x1,_y1, rr,gg,bb,aa); \
        MTL_TRI(_x0,_y0, _x1,_y1, _x0,_y1, rr,gg,bb,aa); \
    } while (0)

    #define MTL_LINE(ax,ay, bx,by, th, rr,gg,bb,aa) do { \
        float _dx = (bx) - (ax), _dy = (by) - (ay); \
        float _len = sqrtf(_dx*_dx + _dy*_dy); \
        if (_len > 0.25f) { \
            float _hw = ((th) * 0.5f) / _len; \
            float _nx = -_dy * _hw, _ny = _dx * _hw; \
            MTL_TRI((ax)+_nx,(ay)+_ny, (bx)+_nx,(by)+_ny, (bx)-_nx,(by)-_ny, rr,gg,bb,aa); \
            MTL_TRI((ax)+_nx,(ay)+_ny, (bx)-_nx,(by)-_ny, (ax)-_nx,(ay)-_ny, rr,gg,bb,aa); \
        } \
    } while (0)

    #define MTL_RECT_STROKE(rx,ry, rw,rh, th, rr,gg,bb,aa) do { \
        float _x0 = (rx), _y0 = (ry), _x1 = _x0 + (rw), _y1 = _y0 + (rh); \
        MTL_RECT_FILL(_x0, _y0, (rw), (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x0, _y1 - (th), (rw), (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x0, _y0, (th), (rh), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x1 - (th), _y0, (th), (rh), rr,gg,bb,aa); \
    } while (0)

    #define MTL_CORNER_BOX(rx,ry, rw,rh, th, rr,gg,bb,aa) do { \
        float _x0 = (rx), _y0 = (ry), _x1 = _x0 + (rw), _y1 = _y0 + (rh); \
        float _cw = (rw) * 0.25f, _ch = (rh) * 0.25f; \
        MTL_RECT_FILL(_x0, _y0, _cw, (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x0, _y0, (th), _ch, rr,gg,bb,aa); \
        MTL_RECT_FILL(_x1 - _cw, _y0, _cw, (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x1 - (th), _y0, (th), _ch, rr,gg,bb,aa); \
        MTL_RECT_FILL(_x0, _y1 - (th), _cw, (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x0, _y1 - _ch, (th), _ch, rr,gg,bb,aa); \
        MTL_RECT_FILL(_x1 - _cw, _y1 - (th), _cw, (th), rr,gg,bb,aa); \
        MTL_RECT_FILL(_x1 - (th), _y1 - _ch, (th), _ch, rr,gg,bb,aa); \
    } while (0)

    uint8_t lcR, lcG, lcB, lcA, bcR, bcG, bcB, bcA, bicR, bicG, bicB, bicA;
    uint8_t scR, scG, scB, scA, sicR, sicG, sicB, sicA, tcR, tcG, tcB, tcA;
    MTL_RGBA(g_cfgShadow + 0x5f19b4, 1,1,1,0.8f, lcR, lcG, lcB, lcA);
    MTL_RGBA(g_cfgShadow + 0x5f19d4, 0.2f,1,0.4f,1, bcR, bcG, bcB, bcA);
    MTL_RGBA(g_cfgShadow + 0x5f19e4, 1,0.25f,0.25f,1, bicR, bicG, bicB, bicA);
    MTL_RGBA(g_cfgShadow + 0x5f19f4, 0.2f,1,0.4f,1, scR, scG, scB, scA);
    MTL_RGBA(g_cfgShadow + 0x5f1a04, 1,0.25f,0.25f,1, sicR, sicG, sicB, sicA);
    MTL_RGBA(g_cfgShadow + 0x5f1a28, 1,1,1,1, tcR, tcG, tcB, tcA);
    float boneThick = *(float *)(g_cfgShadow + 0x5f19b0);
    if (!isfinite(boneThick) || boneThick < 0.8f) boneThick = 1.5f;

    #define MTL_TEXT(cstr, centerX, topY, sc, rr, gg, bb, aa, withPill) do { \
        const char *_s = (cstr); \
        if (_s && *_s && g_writeBuf) { \
            int _len = 0; while (_s[_len] && _len < 28) _len++; \
            float _cw = 6.0f * (sc); \
            float _tw = _len * _cw - (sc); \
            float _th = 7.0f * (sc); \
            float _x0 = (centerX) - _tw * 0.5f; \
            float _y0 = (topY); \
            if (withPill) { \
                MTL_RECT_FILL(_x0 - 3.5f, _y0 - 2.0f, _tw + 7.0f, _th + 4.0f, 10, 12, 16, 155); \
            } \
            for (int _ci = 0; _ci < _len; _ci++) { \
                unsigned char _ch = (unsigned char)_s[_ci]; \
                if (_ch < 32 || _ch > 126) _ch = '?'; \
                const uint8_t *_cols = kIrisFont5x7[_ch - 32]; \
                for (int _cx = 0; _cx < 5; _cx++) { \
                    uint8_t _bits = _cols[_cx]; \
                    if (!_bits) continue; \
                    for (int _cy = 0; _cy < 7; _cy++) { \
                        if (_bits & (1u << _cy)) { \
                            float _px = _x0 + _ci * _cw + _cx * (sc); \
                            float _py = _y0 + _cy * (sc); \
                            MTL_RECT_FILL(_px + 0.8f, _py + 0.8f, (sc), (sc), 0, 0, 0, 190); \
                            MTL_RECT_FILL(_px, _py, (sc), (sc), rr, gg, bb, aa); \
                        } \
                    } \
                } \
            } \
        } \
    } while (0)

    int nearby = 0;

    void *bestTarget = NULL;
    Vec3 bestBonePos = {0, 0, 0};
    float bestScore = 1e9f;

    Vec3 camPos = {0, 0, 0};
    BOOL hasCamPos = NO;
    if (cam && fn_ComponentGetTransform) {
        void *camTF = fn_ComponentGetTransform(cam);
        if (is_valid_ptr(camTF)) hasCamPos = get_tf_pos(camTF, &camPos);
    }
    if (!hasCamPos && local) {
        void *ltf = fn_GetHeadTF ? fn_GetHeadTF(local) : NULL;
        if (!ltf && fn_RootTF) ltf = fn_RootTF(local);
        if (ltf) get_tf_pos(ltf, &camPos);
    }

    static void *s_visPtrs[100];
    static BOOL s_visVals[100];
    static int s_visCount = 0;
    static int s_visTick = 0;
    BOOL refreshVis = ((s_visTick++ % 6) == 0);
    if (refreshVis) s_visCount = 0;

    int32_t localTeam = -1;
    if (!safe_read_i32((const uint8_t *)local + 0x4A8, &localTeam)) localTeam = -1;
    if (localTeam < 0 && local && fn_GetTeamIndex) localTeam = fn_GetTeamIndex(local);
    for (int i = 0; i < pCount; i++) {
        void *p = players[i];
        if (!p || p == local) continue;
        if (fn_IsLocalPlayer && fn_IsLocalPlayer(p)) continue;
        if (fn_IsLocalTeammate && fn_IsLocalTeammate(p)) continue;
        if (fn_FacadeIsLocalTeammate && fn_FacadeIsLocalTeammate(p)) continue;
        int32_t pTeam = -1;
        if (safe_read_i32((const uint8_t *)p + 0x4A8, &pTeam) && localTeam >= 0 && pTeam == localTeam) continue;
        if (fn_GetIsDead && fn_GetIsDead(p)) continue;

        void *headTF = fn_GetHeadTF ? fn_GetHeadTF(p) : NULL;
        void *rootTF = fn_RootTF ? fn_RootTF(p) : NULL;
        if (!headTF || !rootTF) continue;

        Vec3 headW = {0}, rootW = {0};
        if (!get_tf_pos(headTF, &headW) || !get_tf_pos(rootTF, &rootW)) continue;

        float dx = rootW.x - camPos.x, dy = rootW.y - camPos.y, dz = rootW.z - camPos.z;
        float dist = sqrtf(dx*dx + dy*dy + dz*dz);
        if (!isfinite(dist) || dist > 400.0f) continue;

        CGPoint headS = {0}, rootS = {0};
        Vec3 headEspW = headW;
        headEspW.y += 0.15f;
        if (!w2s(cam, headEspW, sw, sh, &headS) || !w2s(cam, rootW, sw, sh, &rootS)) continue;

        BOOL boxOnScreen = (rootS.x >= 0.0f && rootS.x <= sw && rootS.y >= 0.0f && rootS.y <= sh);
        if (boxOnScreen || dist <= 30.0f) nearby++;
        float curHP = 200.0f, maxHP = 200.0f;
        if ((espOn && espHealth && boxOnScreen) || aimOn) {
            curHP = fn_GetCurHP ? fn_GetCurHP(p) : 200.0f;
            maxHP = fn_GetMaxHP ? fn_GetMaxHP(p) : 200.0f;
            if (!isfinite(curHP) || curHP < 0.0f) curHP = 0.0f;
            if (!isfinite(maxHP) || maxHP <= 0.0f) maxHP = 200.0f;
        }

        BOOL isVis = YES;
        if (fn_IsVisible && ((espOn && boxOnScreen) || (aimOn && g_cfgShadow[slot + 0x1c]))) {
            BOOL foundVis = NO;
            for (int k = 0; k < s_visCount; k++) {
                if (s_visPtrs[k] == p) { isVis = s_visVals[k]; foundVis = YES; break; }
            }
            if (!foundVis) {
                isVis = fn_IsVisible(p);
                if (s_visCount < 100) {
                    s_visPtrs[s_visCount] = p;
                    s_visVals[s_visCount] = isVis;
                    s_visCount++;
                }
            }
        }

        if (espOn && boxOnScreen) {
            float bh = fabsf((float)(rootS.y - headS.y));
            if (bh < 8.0f) bh = 8.0f;
            float bw = bh * 0.5f;
            float boxX = (float)rootS.x - bw * 0.5f;
            float boxY = (float)headS.y;

            if (espBox) {
                uint8_t r = isVis ? bcR : bicR, g = isVis ? bcG : bicG, b = isVis ? bcB : bicB, a = isVis ? bcA : bicA;
                MTL_RECT_FILL(boxX, boxY, bw, bh, r, g, b, 18);
                MTL_RECT_STROKE(boxX, boxY, bw, bh, 0.8f, r, g, b, 80);
                MTL_CORNER_BOX(boxX - 0.8f, boxY - 0.8f, bw + 1.6f, bh + 1.6f, 2.5f, 0, 0, 0, 185);
                MTL_CORNER_BOX(boxX, boxY, bw, bh, 1.6f, r, g, b, a);
            }
            if (espLine) {
                float tx = boxX + bw * 0.5f, ty = boxY;
                MTL_LINE((float)(sw * 0.5f), 0.0f, tx, ty, 2.0f, 0, 0, 0, 140);
                MTL_LINE((float)(sw * 0.5f), 0.0f, tx, ty, 1.1f, lcR, lcG, lcB, lcA);
            }
            if (espBone && fn_GetHipTF) {
                void *hipTF = fn_GetHipTF(p);
                Vec3 hipW = {0};
                CGPoint headBoneS = {0}, neckS = {0}, hipS = {0};
                Vec3 neckW = {0};
                if (hipTF && get_tf_pos(hipTF, &hipW) && w2s(cam, headW, sw, sh, &headBoneS) && w2s(cam, hipW, sw, sh, &hipS)) {
                    neckW = (Vec3){ headW.x * 0.78f + hipW.x * 0.22f, headW.y * 0.78f + hipW.y * 0.22f, headW.z * 0.78f + hipW.z * 0.22f };
                    if (!w2s(cam, neckW, sw, sh, &neckS)) neckS = headBoneS;
                    uint8_t r = isVis ? scR : sicR, g = isVis ? scG : sicG, b = isVis ? scB : sicB, a = isVis ? scA : sicA;
                    float bgTh = boneThick + 1.2f;
                    MTL_LINE((float)headBoneS.x, (float)headBoneS.y, (float)neckS.x, (float)neckS.y, bgTh, 0, 0, 0, 150);
                    MTL_LINE((float)neckS.x, (float)neckS.y, (float)hipS.x, (float)hipS.y, bgTh, 0, 0, 0, 150);
                    MTL_LINE((float)headBoneS.x, (float)headBoneS.y, (float)neckS.x, (float)neckS.y, boneThick, r, g, b, a);
                    MTL_LINE((float)neckS.x, (float)neckS.y, (float)hipS.x, (float)hipS.y, boneThick, r, g, b, a);
                    void *limbTFs[4] = {
                        fn_GetLHandTF ? fn_GetLHandTF(p) : NULL,
                        fn_GetRHandTF ? fn_GetRHandTF(p) : NULL,
                        fn_GetLAnkleTF ? fn_GetLAnkleTF(p) : NULL,
                        fn_GetRAnkleTF ? fn_GetRAnkleTF(p) : NULL
                    };
                    for (int l = 0; l < 4; l++) {
                        Vec3 lw = {0};
                        CGPoint ls = {0};
                        if (limbTFs[l] && get_tf_pos(limbTFs[l], &lw) && w2s(cam, lw, sw, sh, &ls)) {
                            CGPoint originS = (l < 2) ? neckS : hipS;
                            MTL_LINE((float)originS.x, (float)originS.y, (float)ls.x, (float)ls.y, bgTh, 0, 0, 0, 150);
                            MTL_LINE((float)originS.x, (float)originS.y, (float)ls.x, (float)ls.y, boneThick, r, g, b, a);
                        }
                    }
                }
            }
            if (espHealth) {
                float hpRatio = fmaxf(0.0f, fminf(1.0f, curHP / maxHP));
                float barX = boxX - 6.0f;
                float barW = 3.0f;
                MTL_RECT_FILL(barX - 1.0f, boxY - 1.0f, barW + 2.0f, bh + 2.0f, 0, 0, 0, 200);
                MTL_RECT_FILL(barX, boxY, barW, bh, 20, 20, 24, 180);
                float fillH = bh * hpRatio;
                uint8_t hr = (hpRatio > 0.6f) ? 38 : ((hpRatio > 0.3f) ? 250 : 242);
                uint8_t hg = (hpRatio > 0.6f) ? 235 : ((hpRatio > 0.3f) ? 204 : 56);
                uint8_t hb = (hpRatio > 0.6f) ? 71 : ((hpRatio > 0.3f) ? 31 : 56);
                MTL_RECT_FILL(barX, boxY + (bh - fillH), barW, fillH, hr, hg, hb, 255);
            }
            if (espNick || espDist) {
                NSString *nick = @"";
                if (espNick && fn_GetNickName) {
                    for (int k = 0; k < s_nickCount; k++) {
                        if (s_nickPtrs[k] == p) { nick = s_nickVals[k]; break; }
                    }
                    if (nick.length == 0) {
                        nick = il2cpp_str_to_ns(fn_GetNickName(p));
                        if (nick.length > 0 && s_nickCount < 100) {
                            s_nickPtrs[s_nickCount] = p;
                            s_nickVals[s_nickCount] = nick;
                            s_nickCount++;
                        }
                    }
                }
                char lblBuf[64];
                if (espNick && espDist) {
                    if (nick.length > 0) snprintf(lblBuf, sizeof(lblBuf), "%s %.0fm", nick.UTF8String, dist);
                    else snprintf(lblBuf, sizeof(lblBuf), "%.0fm", dist);
                } else if (espNick) {
                    snprintf(lblBuf, sizeof(lblBuf), "%s", (nick.length > 0) ? nick.UTF8String : "Enemy");
                } else {
                    snprintf(lblBuf, sizeof(lblBuf), "%.0fm", dist);
                }
                MTL_TEXT(lblBuf, (float)(boxX + bw * 0.5f), boxY - (7.0f * glyphScale) - 5.0f, glyphScale, tcR, tcG, tcB, tcA, YES);
            }
        }

        if (aimOn && g_cfgShadow[slot + 0x01] && triggerActive && curHP > 0.0f && dist >= 0.5f && dist <= aimMaxDist) {
            if (g_cfgShadow[slot + 0x1c] && !isVis) continue;
            if (g_cfgShadow[slot + 0x1d] && fn_GetIsDieing && fn_GetIsDieing(p)) continue;
            if (g_cfgShadow[slot + 0x1e] && fn_IsInVehicle && fn_IsInVehicle(p)) continue;

            Vec3 targetW = resolve_hitbox_pos(p, hitboxIdx, cam, sw, sh, headW, rootW);
            CGPoint targetS = {0};
            if (!w2s(cam, targetW, sw, sh, &targetS)) continue;

            float cx = (float)(targetS.x - sw * 0.5f), cy = (float)(targetS.y - sh * 0.5f);
            float fovDist = sqrtf(cx*cx + cy*cy);
            if (fovDist > aimFov) continue;

            float score = cx*cx + cy*cy;
            if (priorityIdx == 0) score = dist;
            else if (priorityIdx == 2) score = curHP * 100000.0f + fminf(cx*cx + cy*cy, 99999.0f);
            if (g_cfgShadow[slot + 0x1f] && p == s_trackTarget) score = -1.0f;

            if (score < bestScore) {
                bestScore = score;
                bestTarget = p;
                bestBonePos = targetW;
            }
        }
    }

    if (espOn && g_cfgShadow[0x5f19af] && nearby > 0) {
        uint8_t cR, cG, cB, cA;
        MTL_RGBA(g_cfgShadow + 0x5f1a14, 1,1,1,1, cR, cG, cB, cA);
        float csz = fmaxf(10.0f, *(float *)(g_cfgShadow + 0x5f1a24));
        char cntBuf[16];
        snprintf(cntBuf, sizeof(cntBuf), "%d", nearby);
        MTL_TEXT(cntBuf, (float)(sw * 0.5f), 44.0f, fmaxf(1.8f, csz / 7.5f), cR, cG, cB, cA, YES);
    }

    if (aimOn && g_cfgShadow[slot + 0x08] && aimFov > 2.0f) {
        uint8_t fR, fG, fB, fA;
        MTL_RGBA(g_cfgShadow + slot + 0x0c, 1,1,1,0.5f, fR, fG, fB, fA);
        float cX = (float)(sw * 0.5f), cY = (float)(sh * 0.5f);
        const int segs = 48;
        float step = (float)(2.0 * M_PI / segs);
        float px = cX + aimFov, py = cY;
        for (int s = 1; s <= segs; s++) {
            float ang = s * step;
            float nx = cX + cosf(ang) * aimFov;
            float ny = cY + sinf(ang) * aimFov;
            MTL_LINE(px, py, nx, ny, 1.2f, fR, fG, fB, fA);
            px = nx; py = ny;
        }
    }

    #undef MTL_TEXT
    #undef MTL_CORNER_BOX
    #undef MTL_RGBA
    #undef MTL_TRI
    #undef MTL_RECT_FILL
    #undef MTL_LINE
    #undef MTL_RECT_STROKE

    if (needMetal) {
        mtl_publish_snapshot();
    } else {
        mtl_clear_snapshot();
    }

    int32_t aimMethod = *(int32_t *)(g_cfgShadow + slot + 0x04); // 0=Camera, 1=Silent(snap-on-fire)
    if (bestTarget && local && fn_SetAimRotation &&
        isfinite(bestBonePos.x) && isfinite(bestBonePos.y) && isfinite(bestBonePos.z) &&
        fabsf(bestBonePos.x) < 10000.0f && fabsf(bestBonePos.y) < 10000.0f && fabsf(bestBonePos.z) < 10000.0f &&
        (fabsf(bestBonePos.x) > 0.01f || fabsf(bestBonePos.y) > 0.01f || fabsf(bestBonePos.z) > 0.01f)) {
        double nowT = CFAbsoluteTimeGetCurrent();
        Vec3 aimTargetPos = bestBonePos;
        if (s_trackTarget == bestTarget) {
            double vdt = nowT - s_trackLastTime;
            if (vdt > 0.002 && vdt < 0.25) {
                float vx = (bestBonePos.x - s_trackLastPos.x) / (float)vdt;
                float vy = (bestBonePos.y - s_trackLastPos.y) / (float)vdt;
                float vz = (bestBonePos.z - s_trackLastPos.z) / (float)vdt;
                float vmag = sqrtf(vx*vx + vy*vy + vz*vz);
                if (isfinite(vmag) && vmag > 0.1f && vmag < 25.0f) {
                    aimTargetPos.x += vx * 0.035f;
                    aimTargetPos.y += vy * 0.02f;
                    aimTargetPos.z += vz * 0.035f;
                }
            }
        }
        s_trackTarget = bestTarget;
        s_trackLastPos = bestBonePos;
        s_trackLastTime = nowT;

        Vec3 aimOrigin = camPos;
        void *localHeadTF = fn_GetHeadTF ? fn_GetHeadTF(local) : NULL;
        if (is_valid_ptr(localHeadTF)) {
            Vec3 lh = {0};
            if (get_tf_pos(localHeadTF, &lh)) aimOrigin = lh;
        }
        Quat targetQ = look_rotation(aimOrigin, aimTargetPos);
        if (aimMethod == 1) {
            BOOL firing = fn_IsFiring ? fn_IsFiring(local) : NO;
            if (firing) {
                g_hookAimLocal = local;
                g_hookAimQuat = targetQ;
                __atomic_store_n(&g_hookAimPending, 1, __ATOMIC_RELEASE);
                if (is_unity_alive(local)) {
                    fn_SetAimRotation(local, targetQ, YES);
                }
            } else {
                __atomic_store_n(&g_hookAimPending, 0, __ATOMIC_RELEASE);
            }
        } else {
            float dt = (float)(link.targetTimestamp - link.timestamp);
            if (!isfinite(dt) || dt <= 0.0f || dt > 0.1f) dt = 1.0f / 30.0f;
            if (aimSmooth > 0.01f && (orig_GetAimRotation || fn_GetAimRotation)) {
                float t = 1.0f - powf(fminf(0.99f, aimSmooth), dt * 60.0f);
                Quat curQ = orig_GetAimRotation ? orig_GetAimRotation(local, NULL) : fn_GetAimRotation(local);
                targetQ = quat_slerp(curQ, targetQ, t);
            }
            g_hookAimLocal = local;
            g_hookAimQuat = targetQ;
            __atomic_store_n(&g_hookAimPending, 1, __ATOMIC_RELEASE);
            if (is_unity_alive(local)) {
                fn_SetAimRotation(local, targetQ, YES);
            }
        }
    } else if (g_cfgShadow[0x5f1a58] && local && fn_SetAimRotation) {
        s_trackTarget = NULL;
        __atomic_store_n(&g_hookAimPending, 0, __ATOMIC_RELEASE);
        // Spinbot (0x5f1a58 + SpinSpeed 0x5f1a5c in deg/s)
        float spinSpeed = *(float *)(g_cfgShadow + 0x5f1a5c);
        if (!isfinite(spinSpeed)) spinSpeed = 720.0f;
        spinSpeed = fmaxf(180.0f, fminf(2160.0f, spinSpeed));
        float dt = (float)(link.targetTimestamp - link.timestamp);
        if (!isfinite(dt) || dt <= 0.0f || dt > 0.1f) dt = 1.0f / 60.0f;
        g_spinYaw = fmodf(g_spinYaw + spinSpeed * (float)(M_PI / 180.0) * dt, (float)(2.0 * M_PI));
        Quat spinQ = { 0.0f, sinf(g_spinYaw * 0.5f), 0.0f, cosf(g_spinYaw * 0.5f) };
        fn_SetAimRotation(local, spinQ, YES);
    } else {
        __atomic_store_n(&g_hookAimPending, NO, __ATOMIC_RELEASE);
        g_hookAimLocal = NULL;
    }
}
@end

void iris_standalone_start(BOOL isVerified, BOOL hasFlu) {
    g_saVerified = isVerified;
    g_saHasFlu = hasFlu;
    init_default_cfg();
    iris_antiban_init();
    if (hasFlu) return;
    iris_metal_hook_init();
    if (!g_espLink) {
        g_espLink = [CADisplayLink displayLinkWithTarget:[IrisStandaloneDriver class] selector:@selector(onTick:)];
        g_espLink.preferredFramesPerSecond = 60;
        [g_espLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

void iris_standalone_set_verified(BOOL isVerified) {
    g_saVerified = isVerified;
    if (!isVerified) mtl_clear_snapshot();
}
