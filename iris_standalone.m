#import "iris_standalone.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach/mach.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <unistd.h>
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
static void *(*p_il2cpp_thread_attach)(void *domain) = NULL;

static BOOL g_il2cppReady = NO;
static void *g_clsPlayer = NULL;
static void *(*fn_CurrentMatch)(void) = NULL;
static void *(*fn_CurrentLocalPlayer)(void) = NULL;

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
static BOOL  (*fn_IsLocalPlayer)(void *player) = NULL;
static BOOL  (*fn_IsLocalTeammate)(void *player) = NULL;
static int   (*fn_GetTeamIndex)(void *player) = NULL;
static void *(*fn_GetNickName)(void *player) = NULL;
static BOOL  (*fn_IsInVehicle)(void *player) = NULL;
static BOOL  (*fn_IsVisible)(void *player) = NULL;
static void  (*fn_SetAimRotation)(void *player, Quat q, BOOL b) = NULL;

static void *(*fn_CameraMain)(void) = NULL;
static void  (*fn_WorldToScreenInjected)(void *cam, Vec3 *pos, int eye, Vec3 *out) = NULL;
static void  (*fn_CameraSetAspect)(void *cam, float aspect) = NULL;
static void  (*fn_TransformGetPosInjected)(void *tf, Vec3 *out) = NULL;
static void  (*fn_RenderSettingsSetFog)(BOOL fog) = NULL;

static void *method_ptr(void *klass, const char *name, int argsCount) {
    if (!klass || !p_il2cpp_class_get_method_from_name) return NULL;
    void *m = p_il2cpp_class_get_method_from_name(klass, name, argsCount);
    return m ? *(void **)m : NULL;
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

static BOOL resolve_il2cpp(void) {
    if (g_il2cppReady) return YES;

    p_il2cpp_domain_get = dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    p_il2cpp_domain_get_assemblies = dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    p_il2cpp_assembly_get_image = dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    p_il2cpp_class_from_name = dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    p_il2cpp_class_get_method_from_name = dlsym(RTLD_DEFAULT, "il2cpp_class_get_method_from_name");
    p_il2cpp_class_get_fields = dlsym(RTLD_DEFAULT, "il2cpp_class_get_fields");
    p_il2cpp_field_get_name = dlsym(RTLD_DEFAULT, "il2cpp_field_get_name");
    p_il2cpp_field_get_offset = dlsym(RTLD_DEFAULT, "il2cpp_field_get_offset");
    p_il2cpp_object_get_class = dlsym(RTLD_DEFAULT, "il2cpp_object_get_class");
    p_il2cpp_thread_attach = dlsym(RTLD_DEFAULT, "il2cpp_thread_attach");

    if (!p_il2cpp_domain_get || !p_il2cpp_class_from_name || !p_il2cpp_class_get_method_from_name) {
        return NO;
    }

    void *dom = p_il2cpp_domain_get();
    if (!dom) return NO;
    if (p_il2cpp_thread_attach) p_il2cpp_thread_attach(dom);

    void *clsFacade = find_class_in_domain("COW", "GameFacade");
    void *clsPlayer = find_class_in_domain("COW.GamePlay", "Player");
    void *clsCam    = find_class_in_domain("UnityEngine", "Camera");
    void *clsTf     = find_class_in_domain("UnityEngine", "Transform");
    void *clsRS     = find_class_in_domain("UnityEngine", "RenderSettings");

    if (!clsFacade || !clsPlayer || !clsCam || !clsTf) return NO;
    g_clsPlayer = clsPlayer;

    fn_CurrentMatch         = method_ptr(clsFacade, "CurrentMatch", 0);
    fn_CurrentLocalPlayer   = method_ptr(clsFacade, "CurrentLocalPlayer", 0);

    fn_GetHeadTF            = method_ptr(clsPlayer, "GetHeadTF", 0);
    fn_GetHipTF             = method_ptr(clsPlayer, "GetHipTF", 0);
    fn_RootTF               = method_ptr(clsPlayer, "RootTF", 0);
    fn_GetLHandTF           = method_ptr(clsPlayer, "get_LeftHandTF", 0);
    fn_GetRHandTF           = method_ptr(clsPlayer, "get_RightHandTF", 0);
    fn_GetLAnkleTF          = method_ptr(clsPlayer, "get_LeftAnkleTF", 0);
    fn_GetRAnkleTF          = method_ptr(clsPlayer, "get_RightAnkleTF", 0);

    fn_GetCurHP             = method_ptr(clsPlayer, "get_CurHP", 0);
    fn_GetMaxHP             = method_ptr(clsPlayer, "get_MaxHP", 0);
    fn_GetIsDieing          = method_ptr(clsPlayer, "get_IsDieing", 0);
    fn_IsLocalPlayer        = method_ptr(clsPlayer, "IsLocalPlayer", 0);
    fn_IsLocalTeammate      = method_ptr(clsPlayer, "IsLocalTeammate", 0);
    fn_GetTeamIndex         = method_ptr(clsPlayer, "get_TeamIndex", 0);
    fn_GetNickName          = method_ptr(clsPlayer, "get_NickName", 0);
    fn_IsInVehicle          = method_ptr(clsPlayer, "IsInVehicle", 0);
    fn_IsVisible            = method_ptr(clsPlayer, "IsVisible", 0);
    fn_SetAimRotation       = method_ptr(clsPlayer, "SetAimRotation", 2);

    fn_CameraMain           = method_ptr(clsCam, "get_main", 0);
    fn_WorldToScreenInjected = method_ptr(clsCam, "WorldToScreenPoint_Injected", 3);
    fn_CameraSetAspect      = method_ptr(clsCam, "set_aspect", 1);
    fn_TransformGetPosInjected = method_ptr(clsTf, "get_position_Injected", 2);
    fn_RenderSettingsSetFog = clsRS ? method_ptr(clsRS, "set_fog", 1) : NULL;

    g_il2cppReady = (fn_CurrentMatch && fn_CameraMain && fn_WorldToScreenInjected && fn_TransformGetPosInjected);
    return g_il2cppReady;
}

static NSString *il2cpp_str_to_ns(void *strObj) {
    if (!strObj) return @"";
    int32_t len = *(int32_t *)((uint8_t *)strObj + 0x10);
    if (len <= 0 || len > 128) return @"";
    const unichar *chars = (const unichar *)((uint8_t *)strObj + 0x14);
    return [[NSString alloc] initWithCharacters:chars length:(NSUInteger)len];
}

// Finds Dictionary<uint, Player> or List<Player> on Match dynamically
static size_t g_playersFieldOff = 0;
static BOOL g_playersFieldChecked = NO;

static int collect_players_from_match(void *match, void **outPlayers, int maxPlayers) {
    if (!match || !p_il2cpp_object_get_class || !p_il2cpp_class_get_fields) return 0;
    if (!g_playersFieldChecked) {
        g_playersFieldChecked = YES;
        void *mCls = p_il2cpp_object_get_class(match);
        void *iter = NULL;
        void *f = NULL;
        while ((f = p_il2cpp_class_get_fields(mCls, &iter)) != NULL) {
            const char *fn = p_il2cpp_field_get_name(f);
            if (fn && (strstr(fn, "Player") || strstr(fn, "player") || strstr(fn, "Dict") || strstr(fn, "Entities"))) {
                size_t off = p_il2cpp_field_get_offset(f);
                void *val = *(void **)((uint8_t *)match + off);
                if (val && (uintptr_t)val > 0x100000) {
                    // Check Dictionary entries array at +0x18 (64-bit IL2CPP)
                    void *entries = *(void **)((uint8_t *)val + 0x18);
                    int32_t cnt = *(int32_t *)((uint8_t *)val + 0x20);
                    if (entries && cnt > 0 && cnt < 200) {
                        g_playersFieldOff = off;
                        break;
                    }
                }
            }
        }
    }
    if (!g_playersFieldOff) return 0;
    void *dict = *(void **)((uint8_t *)match + g_playersFieldOff);
    if (!dict) return 0;
    void *entries = *(void **)((uint8_t *)dict + 0x18);
    int32_t count = *(int32_t *)((uint8_t *)dict + 0x20);
    if (!entries || count <= 0) return 0;
    int32_t arrLen = *(int32_t *)((uint8_t *)entries + 0x18);
    if (arrLen <= 0 || arrLen > 256) return 0;

    int n = 0;
    // Standard IL2CPP Dictionary<TKey, TValue>.Entry stride = 0x18 (hashCode:4, next:4, key:8, value:8) or 0x18 bytes from +0x20
    uint8_t *base = (uint8_t *)entries + 0x20;
    for (int i = 0; i < arrLen && n < maxPlayers; i++) {
        int32_t hash = *(int32_t *)(base + i * 0x18);
        if (hash >= 0) {
            void *p = *(void **)(base + i * 0x18 + 0x10);
            if (p && (uintptr_t)p > 0x100000 && p_il2cpp_object_get_class(p) == g_clsPlayer) {
                outPlayers[n++] = p;
            }
        }
    }
    return n;
}

#pragma mark - Anti-Ban Layer (Standalone Mach-O GOT Rebinding + ObjC Swizzle)

static BOOL is_hidden_path_or_dylib(const char *p) {
    if (!p) return NO;
    return (strstr(p, "iriskeygate") != NULL ||
            strstr(p, "libsubstrate") != NULL ||
            strstr(p, "ellekit") != NULL ||
            strstr(p, "MobileSubstrate") != NULL ||
            strstr(p, "/var/jb") != NULL ||
            strstr(p, "Cydia.app") != NULL ||
            strstr(p, "Sileo.app") != NULL ||
            strstr(p, "/usr/sbin/sshd") != NULL);
}

static const char *(*orig_dyld_get_image_name)(uint32_t image_index) = NULL;
static const char *hook_dyld_get_image_name(uint32_t image_index) {
    const char *n = orig_dyld_get_image_name ? orig_dyld_get_image_name(image_index) : NULL;
    if (is_hidden_path_or_dylib(n)) {
        return "/usr/lib/libSystem.B.dylib";
    }
    return n;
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
    return orig_access ? orig_access(path, amode) : -1;
}

static int (*orig_stat)(const char *path, struct stat *buf) = NULL;
static int hook_stat(const char *path, struct stat *buf) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_stat ? orig_stat(path, buf) : -1;
}

static int (*orig_lstat)(const char *path, struct stat *buf) = NULL;
static int hook_lstat(const char *path, struct stat *buf) {
    if (is_hidden_path_or_dylib(path)) {
        errno = ENOENT;
        return -1;
    }
    return orig_lstat ? orig_lstat(path, buf) : -1;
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
            BOOL isDataConst = (strcmp(seg->segname, SEG_DATA_CONST) == 0);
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

static NSUncaughtExceptionHandler *g_prevExHandler = NULL;
static void iris_safe_exception_handler(NSException *ex) {
    if (g_prevExHandler) g_prevExHandler(ex);
}

static void iris_antiban_init(void) {
    static BOOL inited = NO;
    if (inited) return;
    inited = YES;

    g_prevExHandler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(iris_safe_exception_handler);

    Method fm = class_getInstanceMethod([NSFileManager class], @selector(fileExistsAtPath:));
    if (fm) {
        orig_fileExistsAtPath = (BOOL (*)(id, SEL, NSString *))method_setImplementation(fm, (IMP)hook_fileExistsAtPath);
    }

    IrisRebind rebinds[] = {
        { "_dyld_get_image_name", (void *)hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name },
        { "sysctl",               (void *)hook_sysctl,               (void **)&orig_sysctl },
        { "access",               (void *)hook_access,               (void **)&orig_access },
        { "stat",                 (void *)hook_stat,                 (void **)&orig_stat },
        { "lstat",                (void *)hook_lstat,                (void **)&orig_lstat },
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

@interface IrisEspView : UIView
@property (nonatomic, strong) CAShapeLayer *boxLayer;
@property (nonatomic, strong) CAShapeLayer *lineLayer;
@property (nonatomic, strong) CAShapeLayer *boneLayer;
@property (nonatomic, strong) CAShapeLayer *fovLayer;
@property (nonatomic, strong) UILabel *counterLbl;
@end

@implementation IrisEspView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return NO; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];

        _lineLayer = [CAShapeLayer layer];
        _lineLayer.fillColor = [UIColor clearColor].CGColor;
        _lineLayer.lineWidth = 1.2;
        [self.layer addSublayer:_lineLayer];

        _boxLayer = [CAShapeLayer layer];
        _boxLayer.fillColor = [UIColor clearColor].CGColor;
        _boxLayer.lineWidth = 1.4;
        [self.layer addSublayer:_boxLayer];

        _boneLayer = [CAShapeLayer layer];
        _boneLayer.fillColor = [UIColor clearColor].CGColor;
        [self.layer addSublayer:_boneLayer];

        _fovLayer = [CAShapeLayer layer];
        _fovLayer.fillColor = [UIColor clearColor].CGColor;
        _fovLayer.lineWidth = 1.2;
        [self.layer addSublayer:_fovLayer];

        _counterLbl = [[UILabel alloc] initWithFrame:CGRectMake(0, 44, frame.size.width, 30)];
        _counterLbl.textAlignment = NSTextAlignmentCenter;
        _counterLbl.font = [UIFont boldSystemFontOfSize:22];
        _counterLbl.hidden = YES;
        [self addSubview:_counterLbl];
    }
    return self;
}
@end

static IrisEspView *g_espView = nil;
static CADisplayLink *g_espLink = nil;
static BOOL g_saVerified = NO;
static BOOL g_saHasFlu = NO;
static BOOL g_saStreamproof = YES;

void iris_standalone_set_streamproof(BOOL enabled) {
    g_saStreamproof = enabled;
    if (g_espView) {
        // CALayer disableUpdateMask = 0x12 hides layer from screen capture/recordings
        SEL sel = NSSelectorFromString(@"setDisableUpdateMask:");
        if ([g_espView.layer respondsToSelector:sel]) {
            ((void (*)(id, SEL, uint32_t))objc_msgSend)(g_espView.layer, sel, enabled ? 0x12 : 0);
        }
    }
}

static BOOL w2s(void *cam, Vec3 world, CGFloat sw, CGFloat sh, CGPoint *outPt) {
    if (!cam || !fn_WorldToScreenInjected) return NO;
    Vec3 scr = {0, 0, 0};
    fn_WorldToScreenInjected(cam, &world, 2 /* MonoOrStereoscopicEye.Mono */, &scr);
    if (scr.z <= 0.1f) return NO;
    // Unity screen Y is bottom-up; UIKit is top-down
    CGFloat scale = [UIScreen mainScreen].scale;
    if (scale <= 0) scale = 1.0;
    outPt->x = scr.x / scale;
    outPt->y = sh - (scr.y / scale);
    return YES;
}

static Quat look_rotation(Vec3 from, Vec3 to) {
    float dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z;
    float len = sqrtf(dx*dx + dy*dy + dz*dz);
    if (len < 1e-4f) return (Quat){0, 0, 0, 1};
    dx /= len; dy /= len; dz /= len;
    float yaw = atan2f(dx, dz);
    float pitch = -asinf(fmaxf(-1.0f, fminf(1.0f, dy)));
    float cy = cosf(yaw * 0.5f), sy = sinf(yaw * 0.5f);
    float cp = cosf(pitch * 0.5f), sp = sinf(pitch * 0.5f);
    return (Quat){ sp * cy, sy * cp, -sp * sy, cp * cy };
}

@interface IrisStandaloneDriver : NSObject
+ (void)onTick:(CADisplayLink *)link;
@end

@implementation IrisStandaloneDriver
+ (void)onTick:(CADisplayLink *)link {
    if (g_saHasFlu || !g_saVerified) {
        if (g_espView) g_espView.hidden = YES;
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

    if (!g_espView) {
        g_espView = [[IrisEspView alloc] initWithFrame:win.bounds];
        g_espView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [win insertSubview:g_espView atIndex:1];
        iris_standalone_set_streamproof(g_cfgShadow[0x5f1a68] != 0);
    }
    g_espView.hidden = NO;

    if (!resolve_il2cpp()) return;

    // Misc: NoFog & AspectRatio
    if (fn_RenderSettingsSetFog && g_cfgShadow[0x5f1a50]) {
        fn_RenderSettingsSetFog(NO);
    }
    void *cam = fn_CameraMain();
    if (!cam) return;
    if (fn_CameraSetAspect && g_cfgShadow[0x5f1a53]) {
        float ratio = *(float *)(g_cfgShadow + 0x5f1a54);
        if (ratio >= 1.0f && ratio <= 2.5f) fn_CameraSetAspect(cam, ratio);
    }

    CGFloat sw = g_espView.bounds.size.width;
    CGFloat sh = g_espView.bounds.size.height;

    void *match = fn_CurrentMatch();
    void *local = fn_CurrentLocalPlayer ? fn_CurrentLocalPlayer() : NULL;
    void *players[100];
    int pCount = collect_players_from_match(match, players, 100);

    BOOL espOn = g_cfgShadow[0x5f19a8] != 0;
    BOOL aimOn = g_cfgShadow[0x5f15d8] != 0;
    int32_t wIdx = *(int32_t *)(g_cfgShadow + 0x5f15e0);
    if (wIdx < 0 || wIdx > 9) wIdx = 0;
    uintptr_t slot = 0x5f15e8 + (uintptr_t)wIdx * 0x3c;
    if (wIdx > 0 && g_cfgShadow[slot + 0x00] == 0) slot = 0x5f15e8;

    UIBezierPath *boxPath  = [UIBezierPath bezierPath];
    UIBezierPath *linePath = [UIBezierPath bezierPath];
    UIBezierPath *bonePath = [UIBezierPath bezierPath];

    int nearby = 0;
    void *bestTarget = NULL;
    Vec3 bestBonePos = {0, 0, 0};
    float bestScore = 1e9f;
    float aimFov = *(float *)(g_cfgShadow + slot + 0x2c);
    float aimMaxDist = *(float *)(g_cfgShadow + slot + 0x30);

    Vec3 camPos = {0, 0, 0};
    if (local && fn_RootTF) {
        void *ltf = fn_RootTF(local);
        if (ltf) fn_TransformGetPosInjected(ltf, &camPos);
    }

    for (int i = 0; i < pCount; i++) {
        void *p = players[i];
        if (!p || p == local) continue;
        if (fn_IsLocalPlayer && fn_IsLocalPlayer(p)) continue;
        if (fn_IsLocalTeammate && fn_IsLocalTeammate(p)) continue;
        if (fn_GetIsDieing && fn_GetIsDieing(p)) continue;

        void *headTF = fn_GetHeadTF ? fn_GetHeadTF(p) : NULL;
        void *rootTF = fn_RootTF ? fn_RootTF(p) : NULL;
        if (!headTF || !rootTF) continue;

        Vec3 headW = {0}, rootW = {0};
        fn_TransformGetPosInjected(headTF, &headW);
        fn_TransformGetPosInjected(rootTF, &rootW);

        CGPoint headS = {0}, rootS = {0};
        if (!w2s(cam, headW, sw, sh, &headS) || !w2s(cam, rootW, sw, sh, &rootS)) continue;

        nearby++;
        float dx = rootW.x - camPos.x, dy = rootW.y - camPos.y, dz = rootW.z - camPos.z;
        float dist = sqrtf(dx*dx + dy*dy + dz*dz);

        if (espOn) {
            float bh = fabsf((float)(rootS.y - headS.y)) * 1.15f;
            float bw = bh * 0.52f;
            if (g_cfgShadow[0x5f19aa]) {
                [boxPath appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(headS.x - bw * 0.5f, headS.y - bh * 0.1f, bw, bh)]];
            }
            if (g_cfgShadow[0x5f19a9]) {
                [linePath moveToPoint:CGPointMake(sw * 0.5f, 0)];
                [linePath addLineToPoint:headS];
            }
            if (g_cfgShadow[0x5f19ae] && fn_GetHipTF) {
                void *hipTF = fn_GetHipTF(p);
                if (hipTF) {
                    Vec3 hipW = {0};
                    fn_TransformGetPosInjected(hipTF, &hipW);
                    CGPoint hipS = {0};
                    if (w2s(cam, hipW, sw, sh, &hipS)) {
                        [bonePath moveToPoint:headS];
                        [bonePath addLineToPoint:hipS];
                    }
                }
            }
        }

        if (aimOn && g_cfgShadow[slot + 0x01] && dist <= aimMaxDist) {
            if (g_cfgShadow[slot + 0x1c] && fn_IsVisible && !fn_IsVisible(p)) continue;
            if (g_cfgShadow[slot + 0x1e] && fn_IsInVehicle && fn_IsInVehicle(p)) continue;
            float cx = (float)(headS.x - sw * 0.5f), cy = (float)(headS.y - sh * 0.5f);
            float fovDist = sqrtf(cx*cx + cy*cy);
            if (fovDist <= aimFov && fovDist < bestScore) {
                bestScore = fovDist;
                bestTarget = p;
                bestBonePos = headW;
            }
        }
    }

    if (espOn) {
        float *lc = (float *)(g_cfgShadow + 0x5f19b4);
        g_espView.lineLayer.strokeColor = [UIColor colorWithRed:lc[0] green:lc[1] blue:lc[2] alpha:lc[3]].CGColor;
        g_espView.lineLayer.path = linePath.CGPath;

        float *bc = (float *)(g_cfgShadow + 0x5f19d4);
        g_espView.boxLayer.strokeColor = [UIColor colorWithRed:bc[0] green:bc[1] blue:bc[2] alpha:bc[3]].CGColor;
        g_espView.boxLayer.path = boxPath.CGPath;

        float *sc = (float *)(g_cfgShadow + 0x5f19f4);
        g_espView.boneLayer.strokeColor = [UIColor colorWithRed:sc[0] green:sc[1] blue:sc[2] alpha:sc[3]].CGColor;
        g_espView.boneLayer.lineWidth = *(float *)(g_cfgShadow + 0x5f19b0);
        g_espView.boneLayer.path = bonePath.CGPath;

        if (g_cfgShadow[0x5f19af] && nearby > 0) {
            float *cc = (float *)(g_cfgShadow + 0x5f1a14);
            g_espView.counterLbl.hidden = NO;
            g_espView.counterLbl.textColor = [UIColor colorWithRed:cc[0] green:cc[1] blue:cc[2] alpha:cc[3]];
            g_espView.counterLbl.font = [UIFont boldSystemFontOfSize:fmaxf(10.0f, *(float *)(g_cfgShadow + 0x5f1a24))];
            g_espView.counterLbl.text = [NSString stringWithFormat:@"%d", nearby];
        } else {
            g_espView.counterLbl.hidden = YES;
        }
    } else {
        g_espView.lineLayer.path = NULL;
        g_espView.boxLayer.path = NULL;
        g_espView.boneLayer.path = NULL;
        g_espView.counterLbl.hidden = YES;
    }

    if (aimOn && g_cfgShadow[slot + 0x08]) {
        float *fc = (float *)(g_cfgShadow + slot + 0x0c);
        g_espView.fovLayer.strokeColor = [UIColor colorWithRed:fc[0] green:fc[1] blue:fc[2] alpha:fc[3]].CGColor;
        g_espView.fovLayer.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(sw * 0.5f - aimFov, sh * 0.5f - aimFov, aimFov * 2.0f, aimFov * 2.0f)].CGPath;
    } else {
        g_espView.fovLayer.path = NULL;
    }

    if (bestTarget && local && fn_SetAimRotation) {
        Quat q = look_rotation(camPos, bestBonePos);
        fn_SetAimRotation(local, q, YES);
    }
}
@end

void iris_standalone_start(BOOL isVerified, BOOL hasFlu) {
    g_saVerified = isVerified;
    g_saHasFlu = hasFlu;
    init_default_cfg();
    iris_antiban_init();
    if (hasFlu) return;
    if (!g_espLink) {
        g_espLink = [CADisplayLink displayLinkWithTarget:[IrisStandaloneDriver class] selector:@selector(onTick:)];
        [g_espLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
}

void iris_standalone_set_verified(BOOL isVerified) {
    g_saVerified = isVerified;
    if (g_espView && !isVerified) g_espView.hidden = YES;
}
