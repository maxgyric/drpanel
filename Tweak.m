// DRPanel — плаваюча панель для Dark Riddle (iOS, IL2CPP), лише для одиночного режиму.
// Працює через експортований il2cpp API гри: код гри не патчиться,
// тому dylib підходить для звичайного sideload без джейлбрейку.
// В онлайн-режимі (PvP, Unity Netcode) панель автоматично вимикається.

#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <string.h>

#pragma mark - il2cpp API

typedef void Il2CppDomain, Il2CppAssembly, Il2CppImage, Il2CppClass, Il2CppType,
             MethodInfo, FieldInfo, Il2CppObject, Il2CppArray, Il2CppThread;

static Il2CppDomain *(*il2cpp_domain_get)(void);
static const Il2CppAssembly **(*il2cpp_domain_get_assemblies)(const Il2CppDomain *, size_t *);
static const Il2CppImage *(*il2cpp_assembly_get_image)(const Il2CppAssembly *);
static Il2CppClass *(*il2cpp_class_from_name)(const Il2CppImage *, const char *, const char *);
static const MethodInfo *(*il2cpp_class_get_methods)(Il2CppClass *, void **);
static const MethodInfo *(*il2cpp_class_get_method_from_name)(Il2CppClass *, const char *, int);
static FieldInfo *(*il2cpp_class_get_field_from_name)(Il2CppClass *, const char *);
static void (*il2cpp_field_get_value)(Il2CppObject *, FieldInfo *, void *);
static void (*il2cpp_field_set_value)(Il2CppObject *, FieldInfo *, void *);
static Il2CppObject *(*il2cpp_runtime_invoke)(const MethodInfo *, void *, void **, Il2CppObject **);
static const Il2CppType *(*il2cpp_class_get_type)(Il2CppClass *);
static Il2CppObject *(*il2cpp_type_get_object)(const Il2CppType *);
static uint32_t (*il2cpp_method_get_param_count)(const MethodInfo *);
static const Il2CppType *(*il2cpp_method_get_param)(const MethodInfo *, uint32_t);
static const char *(*il2cpp_method_get_name)(const MethodInfo *);
static char *(*il2cpp_type_get_name)(const Il2CppType *);
static void (*il2cpp_free)(void *);
static uint32_t (*il2cpp_array_length)(Il2CppArray *);
static Il2CppClass *(*il2cpp_object_get_class)(Il2CppObject *);
static void *(*il2cpp_object_unbox)(Il2CppObject *);
static Il2CppThread *(*il2cpp_thread_attach)(Il2CppDomain *);
static const char *(*il2cpp_class_get_name)(Il2CppClass *);

#define RESOLVE(name) do { name = dlsym(RTLD_DEFAULT, #name); if (!name) return NO; } while (0)

static BOOL ResolveAPI(void) {
    RESOLVE(il2cpp_domain_get);
    RESOLVE(il2cpp_domain_get_assemblies);
    RESOLVE(il2cpp_assembly_get_image);
    RESOLVE(il2cpp_class_from_name);
    RESOLVE(il2cpp_class_get_methods);
    RESOLVE(il2cpp_class_get_method_from_name);
    RESOLVE(il2cpp_class_get_field_from_name);
    RESOLVE(il2cpp_field_get_value);
    RESOLVE(il2cpp_field_set_value);
    RESOLVE(il2cpp_runtime_invoke);
    RESOLVE(il2cpp_class_get_type);
    RESOLVE(il2cpp_type_get_object);
    RESOLVE(il2cpp_method_get_param_count);
    RESOLVE(il2cpp_method_get_param);
    RESOLVE(il2cpp_method_get_name);
    RESOLVE(il2cpp_type_get_name);
    RESOLVE(il2cpp_free);
    RESOLVE(il2cpp_array_length);
    RESOLVE(il2cpp_object_get_class);
    RESOLVE(il2cpp_object_unbox);
    RESOLVE(il2cpp_thread_attach);
    RESOLVE(il2cpp_class_get_name);
    return YES;
}

// Елементи Il2CppArray починаються після заголовка: klass, monitor, bounds, max_length.
static inline Il2CppObject **ArrayItems(Il2CppArray *arr) {
    return (Il2CppObject **)((char *)arr + 4 * sizeof(void *));
}

static Il2CppClass *FindClass(const char *ns, const char *name) {
    Il2CppDomain *domain = il2cpp_domain_get();
    if (!domain) return NULL;
    size_t count = 0;
    const Il2CppAssembly **asms = il2cpp_domain_get_assemblies(domain, &count);
    for (size_t i = 0; i < count; i++) {
        const Il2CppImage *img = il2cpp_assembly_get_image(asms[i]);
        if (!img) continue;
        Il2CppClass *k = il2cpp_class_from_name(img, ns, name);
        if (k) return k;
    }
    return NULL;
}

// Метод з першим параметром заданого типу (щоб відрізнити від generic-перевантажень).
static const MethodInfo *FindMethodWithParam(Il2CppClass *k, const char *name, uint32_t argc, const char *firstParamType) {
    void *iter = NULL;
    const MethodInfo *m;
    while ((m = il2cpp_class_get_methods(k, &iter))) {
        if (strcmp(il2cpp_method_get_name(m), name) != 0) continue;
        if (il2cpp_method_get_param_count(m) != argc) continue;
        if (!firstParamType) return m;
        char *tn = il2cpp_type_get_name(il2cpp_method_get_param(m, 0));
        BOOL ok = tn && strcmp(tn, firstParamType) == 0;
        if (tn) il2cpp_free(tn);
        if (ok) return m;
    }
    return NULL;
}

static Il2CppObject *Invoke(const MethodInfo *m, void *obj, void **args) {
    if (!m) return NULL;
    Il2CppObject *exc = NULL;
    Il2CppObject *r = il2cpp_runtime_invoke(m, obj, args, &exc);
    if (exc) { NSLog(@"[DRPanel] exception in %s", il2cpp_method_get_name(m)); return NULL; }
    return r;
}

static Il2CppObject *GetObjField(Il2CppObject *obj, const char *name) {
    if (!obj) return NULL;
    FieldInfo *f = il2cpp_class_get_field_from_name(il2cpp_object_get_class(obj), name);
    if (!f) return NULL;
    Il2CppObject *v = NULL;
    il2cpp_field_get_value(obj, f, &v);
    return v;
}

static BOOL GetFloatField(Il2CppObject *obj, const char *name, float *out) {
    if (!obj) return NO;
    FieldInfo *f = il2cpp_class_get_field_from_name(il2cpp_object_get_class(obj), name);
    if (!f) return NO;
    il2cpp_field_get_value(obj, f, out);
    return YES;
}

static void SetFloatField(Il2CppObject *obj, const char *name, float v) {
    if (!obj) return;
    FieldInfo *f = il2cpp_class_get_field_from_name(il2cpp_object_get_class(obj), name);
    if (f) il2cpp_field_set_value(obj, f, &v);
}

#pragma mark - Game state

static BOOL gReady = NO;
static Il2CppClass *kNeighbor, *kPlayer, *kTime, *kNetworkManager;
static const MethodInfo *mFindObjectsOfType, *mSetIgnorePlayer, *mDisableNeighborAI,
                        *mStopAllEffects, *mGetTimeScale, *mSetTimeScale,
                        *mNetSingleton, *mNetIsListening;
static Il2CppObject *gNeighborType, *gPlayerType;

// Налаштування з панелі
static BOOL optInvisible = NO, optFreeze = NO, optNoEffects = NO;
static float optSpeed = 1.0f, optJump = 1.0f, optTimeScale = 1.0f;

// Що вже застосовано (щоб коректно вимикати)
static BOOL appliedInvisible = NO, appliedFreeze = NO;
static NSMutableSet<NSValue *> *gFrozenNeighbors;
static void *gLastPlayer = NULL;
static float gBaseSpeed = 0, gBaseJump = 0;
static BOOL gWasOnline = NO;

static BOOL InitGame(void) {
    static BOOL apiResolved = NO;
    if (!apiResolved) apiResolved = ResolveAPI();
    if (!apiResolved) return NO;
    Il2CppDomain *domain = il2cpp_domain_get();
    if (!domain) return NO;
    il2cpp_thread_attach(domain);

    kPlayer = FindClass("Player", "PlayerControllerNew");
    kNeighbor = FindClass("", "Neighbor");
    Il2CppClass *kObject = FindClass("UnityEngine", "Object");
    kTime = FindClass("UnityEngine", "Time");
    if (!kPlayer || !kNeighbor || !kObject || !kTime) return NO;
    kNetworkManager = FindClass("Unity.Netcode", "NetworkManager");

    mFindObjectsOfType = FindMethodWithParam(kObject, "FindObjectsOfType", 1, "System.Type");
    mSetIgnorePlayer = il2cpp_class_get_method_from_name(kNeighbor, "SetIgnorePlayer", 1);
    mDisableNeighborAI = il2cpp_class_get_method_from_name(kNeighbor, "DisableNeighborAI", 1);
    mStopAllEffects = il2cpp_class_get_method_from_name(kPlayer, "StopAllEffects", 0);
    mGetTimeScale = il2cpp_class_get_method_from_name(kTime, "get_timeScale", 0);
    mSetTimeScale = il2cpp_class_get_method_from_name(kTime, "set_timeScale", 1);
    if (kNetworkManager) {
        mNetSingleton = il2cpp_class_get_method_from_name(kNetworkManager, "get_Singleton", 0);
        mNetIsListening = il2cpp_class_get_method_from_name(kNetworkManager, "get_IsListening", 0);
    }
    if (!mFindObjectsOfType) return NO;

    gNeighborType = il2cpp_type_get_object(il2cpp_class_get_type(kNeighbor));
    gPlayerType = il2cpp_type_get_object(il2cpp_class_get_type(kPlayer));
    gFrozenNeighbors = [NSMutableSet set];
    NSLog(@"[DRPanel] il2cpp ready");
    return YES;
}

static Il2CppArray *FindAll(Il2CppObject *typeObj) {
    void *args[] = { typeObj };
    return (Il2CppArray *)Invoke(mFindObjectsOfType, NULL, args);
}

// Онлайн-режим: якщо NetworkManager слухає мережу, панель не діє.
static BOOL IsOnline(void) {
    if (!mNetSingleton || !mNetIsListening) return NO;
    Il2CppObject *nm = Invoke(mNetSingleton, NULL, NULL);
    if (!nm) return NO;
    Il2CppObject *boxed = Invoke(mNetIsListening, nm, NULL);
    return boxed ? *(bool *)il2cpp_object_unbox(boxed) : NO;
}

static float GetTimeScale(void) {
    Il2CppObject *boxed = Invoke(mGetTimeScale, NULL, NULL);
    return boxed ? *(float *)il2cpp_object_unbox(boxed) : 1.0f;
}

static void SetTimeScale(float v) {
    void *args[] = { &v };
    Invoke(mSetTimeScale, NULL, args);
}

static void ResetAll(void) {
    optInvisible = optFreeze = optNoEffects = NO;
    optSpeed = optJump = optTimeScale = 1.0f;
}

static void ApplyNeighbors(void) {
    Il2CppArray *arr = FindAll(gNeighborType);
    uint32_t n = arr ? il2cpp_array_length(arr) : 0;
    Il2CppObject **items = arr ? ArrayItems(arr) : NULL;

    // Невидимість: тримаємо увімкненою, поки стоїть галочка; один раз повертаємо при вимкненні.
    if (optInvisible || appliedInvisible) {
        bool v = optInvisible;
        for (uint32_t i = 0; i < n; i++) {
            void *args[] = { &v };
            Invoke(mSetIgnorePlayer, items[i], args);
        }
        appliedInvisible = optInvisible;
    }

    // Заморозка: викликаємо для нових сусідів і один раз при вимкненні.
    if (optFreeze) {
        for (uint32_t i = 0; i < n; i++) {
            NSValue *key = [NSValue valueWithPointer:items[i]];
            if ([gFrozenNeighbors containsObject:key]) continue;
            bool v = true;
            void *args[] = { &v };
            Invoke(mDisableNeighborAI, items[i], args);
            [gFrozenNeighbors addObject:key];
        }
        appliedFreeze = YES;
    } else if (appliedFreeze) {
        for (uint32_t i = 0; i < n; i++) {
            bool v = false;
            void *args[] = { &v };
            Invoke(mDisableNeighborAI, items[i], args);
        }
        [gFrozenNeighbors removeAllObjects];
        appliedFreeze = NO;
    }
}

static void ApplyPlayer(void) {
    Il2CppArray *arr = FindAll(gPlayerType);
    if (!arr || il2cpp_array_length(arr) == 0) { gLastPlayer = NULL; return; }
    Il2CppObject *player = ArrayItems(arr)[0];

    Il2CppObject *settings = GetObjField(player, "playerMovementSettings");
    Il2CppObject *movement = GetObjField(player, "_movement");
    Il2CppObject *jump = GetObjField(movement, "_playerMovementJump");

    if (player != gLastPlayer) {  // новий рівень — запам'ятовуємо стандартні значення
        gLastPlayer = player;
        if (!GetFloatField(settings, "speed", &gBaseSpeed)) gBaseSpeed = 0;
        if (!GetFloatField(jump, "_maxJumpHeight", &gBaseJump)) gBaseJump = 0;
    }
    if (gBaseSpeed > 0) SetFloatField(settings, "speed", gBaseSpeed * optSpeed);
    if (gBaseJump > 0) SetFloatField(jump, "_maxJumpHeight", gBaseJump * optJump);

    if (optNoEffects) Invoke(mStopAllEffects, player, NULL);
}

static void ApplyTimeScale(void) {
    float cur = GetTimeScale();
    // 0 означає паузу/меню гри — не чіпаємо.
    if (cur > 0.0f && fabsf(cur - optTimeScale) > 0.01f) SetTimeScale(optTimeScale);
}

#pragma mark - Delirium (libdelirium_ios.a, GPL-3.0, з maxgyric/delirium-ios)

extern int nm_version(void);
extern int nm_rig_check(int bones, const int *parents, const float *rest, const int *map, char *buf, int len);
extern int nm_rig_joints(int bones, const int *parents, const float *rest, int *map, float *joints);
extern int nm_last_error(char *buf, int len);

// Кістки Biped сусіда -> частини тіла Delirium (0 hips … 20 right hand). Решта кісток: -1.
static int BipedPart(NSString *n) {
    static NSDictionary<NSString *, NSNumber *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{ @"BipSpine": @0,
                 @"BipLThigh": @1, @"BipLCalf": @2, @"BipLFoot": @3,
                 @"BipRThigh": @4, @"BipRCalf": @5, @"BipRFoot": @6,
                 @"BipSpine2": @7, @"BipSpine3": @8, @"BipSpine4": @10,
                 @"BipNeck": @11, @"BipHead": @12, @"BipHeadSkin": @12,
                 @"BipLClavicle": @13, @"BipLUpperArm": @14, @"BipLForearm": @15, @"BipLHand": @16,
                 @"BipRClavicle": @17, @"BipRUpperArm": @18, @"BipRForearm": @19, @"BipRHand": @20 };
    });
    NSNumber *p = map[n];
    return p ? p.intValue : -1;
}

#pragma mark - Diagnostics dump (скелет сусіда + колайдери рівня, для порту Delirium)

typedef struct { float x, y, z; } V3;
typedef struct { V3 center, extents; } Bounds3;

static Il2CppClass *kComponent, *kTransform, *kAnimator, *kSMR, *kCollider, *kMeshCollider, *kMesh, *kGameObject, *kUObject;
static const MethodInfo *mGetName, *mGetTransform, *mGetGameObject, *mGetLayer, *mChildCount, *mGetChild,
                        *mLocalPos, *mPos, *mLossyScale, *mCompsInChildren, *mGetComponents, *mIsHuman, *mBoneT,
                        *mSmrBones, *mSmrRoot, *mSharedMesh, *mVertCount, *mReadable, *mBounds, *mIsTrigger,
                        *mL2W, *mSmrMesh, *mBindposes;

static NSString *Str(Il2CppObject *s) {
    if (!s) return @"(null)";
    int32_t len = *(int32_t *)((char *)s + 2 * sizeof(void *));
    if (len < 0 || len > 4096) return @"(?)";
    return [NSString stringWithCharacters:(const unichar *)((char *)s + 2 * sizeof(void *) + 4) length:len];
}
static NSString *Name(Il2CppObject *o) { return o ? Str(Invoke(mGetName, o, NULL)) : @"(null)"; }
static NSString *ClassName(Il2CppObject *o) { return o ? @(il2cpp_class_get_name(il2cpp_object_get_class(o))) : @"(null)"; }
static V3 RetV3(Il2CppObject *b) { V3 v = {0, 0, 0}; if (b) v = *(V3 *)il2cpp_object_unbox(b); return v; }
static int RetInt(Il2CppObject *b) { return b ? *(int32_t *)il2cpp_object_unbox(b) : 0; }
static BOOL RetBool(Il2CppObject *b) { return b ? *(bool *)il2cpp_object_unbox(b) : NO; }
static Il2CppObject *TypeOf(Il2CppClass *k) { return k ? il2cpp_type_get_object(il2cpp_class_get_type(k)) : NULL; }
static const MethodInfo *M(Il2CppClass *k, const char *n, int argc) { return k ? il2cpp_class_get_method_from_name(k, n, argc) : NULL; }

static BOOL InitDump(void) {
    static BOOL done = NO;
    if (done) return YES;
    kUObject = FindClass("UnityEngine", "Object");
    kComponent = FindClass("UnityEngine", "Component");
    kTransform = FindClass("UnityEngine", "Transform");
    kGameObject = FindClass("UnityEngine", "GameObject");
    kAnimator = FindClass("UnityEngine", "Animator");
    kSMR = FindClass("UnityEngine", "SkinnedMeshRenderer");
    kCollider = FindClass("UnityEngine", "Collider");
    kMeshCollider = FindClass("UnityEngine", "MeshCollider");
    kMesh = FindClass("UnityEngine", "Mesh");
    if (!kUObject || !kComponent || !kTransform) return NO;
    mGetName = M(kUObject, "get_name", 0);
    mGetTransform = M(kComponent, "get_transform", 0);
    mGetGameObject = M(kComponent, "get_gameObject", 0);
    mGetLayer = M(kGameObject, "get_layer", 0);
    mChildCount = M(kTransform, "get_childCount", 0);
    mGetChild = M(kTransform, "GetChild", 1);
    mLocalPos = M(kTransform, "get_localPosition", 0);
    mPos = M(kTransform, "get_position", 0);
    mLossyScale = M(kTransform, "get_lossyScale", 0);
    mCompsInChildren = FindMethodWithParam(kComponent, "GetComponentsInChildren", 2, "System.Type");
    mGetComponents = FindMethodWithParam(kComponent, "GetComponents", 1, "System.Type");
    mIsHuman = M(kAnimator, "get_isHuman", 0);
    mBoneT = M(kAnimator, "GetBoneTransform", 1);
    mSmrBones = M(kSMR, "get_bones", 0);
    mSmrRoot = M(kSMR, "get_rootBone", 0);
    mSharedMesh = M(kMeshCollider, "get_sharedMesh", 0);
    mVertCount = M(kMesh, "get_vertexCount", 0);
    mReadable = M(kMesh, "get_isReadable", 0);
    mBounds = M(kCollider, "get_bounds", 0);
    mIsTrigger = M(kCollider, "get_isTrigger", 0);
    mL2W = M(kTransform, "get_localToWorldMatrix", 0);
    mSmrMesh = M(kSMR, "get_sharedMesh", 0);
    mBindposes = M(kMesh, "get_bindposes", 0);
    done = YES;
    return YES;
}

static Il2CppArray *ComponentsInChildren(Il2CppObject *comp, Il2CppClass *k) {
    if (!comp || !k || !mCompsInChildren) return NULL;
    bool inactive = true;
    void *args[] = { TypeOf(k), &inactive };
    return (Il2CppArray *)Invoke(mCompsInChildren, comp, args);
}

static void DumpTree(NSMutableString *out, Il2CppObject *t, int depth, int *lines) {
    if (!t || *lines > 700 || depth > 16) return;
    V3 p = RetV3(Invoke(mLocalPos, t, NULL));
    [out appendFormat:@"%@%@  (%.3f, %.3f, %.3f)\n", [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
                      Name(t), p.x, p.y, p.z];
    (*lines)++;
    int n = RetInt(Invoke(mChildCount, t, NULL));
    for (int i = 0; i < n; i++) {
        void *args[] = { &i };
        DumpTree(out, Invoke(mGetChild, t, args), depth + 1, lines);
    }
}

// Matrix4x4 у пам'яті Unity: 16 float по стовпцях (m[col*4 + row]).
typedef struct { float m[16]; } M4;

static M4 MMul(M4 a, M4 b) {
    M4 r;
    for (int c = 0; c < 4; c++)
        for (int w = 0; w < 4; w++) {
            float s = 0;
            for (int k = 0; k < 4; k++) s += a.m[k * 4 + w] * b.m[c * 4 + k];
            r.m[c * 4 + w] = s;
        }
    return r;
}

// Обернена до афінної матриці (3x3 + зсув).
static M4 MInvAffine(M4 a) {
    float *m = a.m;
    float a00 = m[0], a10 = m[1], a20 = m[2], a01 = m[4], a11 = m[5], a21 = m[6], a02 = m[8], a12 = m[9], a22 = m[10];
    float det = a00 * (a11 * a22 - a12 * a21) - a01 * (a10 * a22 - a12 * a20) + a02 * (a10 * a21 - a11 * a20);
    M4 r = {{0}};
    if (fabsf(det) < 1e-12f) { r.m[0] = r.m[5] = r.m[10] = r.m[15] = 1; return r; }
    float id = 1.0f / det;
    float i00 = (a11 * a22 - a12 * a21) * id, i01 = (a02 * a21 - a01 * a22) * id, i02 = (a01 * a12 - a02 * a11) * id;
    float i10 = (a12 * a20 - a10 * a22) * id, i11 = (a00 * a22 - a02 * a20) * id, i12 = (a02 * a10 - a00 * a12) * id;
    float i20 = (a10 * a21 - a11 * a20) * id, i21 = (a01 * a20 - a00 * a21) * id, i22 = (a00 * a11 - a01 * a10) * id;
    float tx = m[12], ty = m[13], tz = m[14];
    r.m[0] = i00; r.m[1] = i10; r.m[2] = i20;
    r.m[4] = i01; r.m[5] = i11; r.m[6] = i21;
    r.m[8] = i02; r.m[9] = i12; r.m[10] = i22;
    r.m[12] = -(i00 * tx + i01 * ty + i02 * tz);
    r.m[13] = -(i10 * tx + i11 * ty + i12 * tz);
    r.m[14] = -(i20 * tx + i21 * ty + i22 * tz);
    r.m[15] = 1;
    return r;
}

static M4 RetM4(Il2CppObject *b) { M4 r = {{0}}; if (b) r = *(M4 *)il2cpp_object_unbox(b); return r; }

// Перевірка карти кісток самою бібліотекою Delirium (nm_rig_check / nm_rig_joints) на bind pose сусіда.
static void AppendRigReport(NSMutableString *o, Il2CppObject *neighbor) {
    [o appendFormat:@"\n\n=== Delirium rig check (lib v%d)\n", nm_version()];
    Il2CppArray *smrs = ComponentsInChildren(neighbor, kSMR);
    if (!smrs || il2cpp_array_length(smrs) == 0) { [o appendString:@"no SkinnedMeshRenderer\n"]; return; }
    Il2CppObject *smr = ArrayItems(smrs)[0];
    Il2CppArray *smrBones = (Il2CppArray *)Invoke(mSmrBones, smr, NULL);
    Il2CppObject *mesh = Invoke(mSmrMesh, smr, NULL);
    Il2CppArray *poses = mesh ? (Il2CppArray *)Invoke(mBindposes, mesh, NULL) : NULL;
    if (!smrBones || !poses) { [o appendString:@"no bones or bindposes\n"]; return; }
    M4 smrL2W = RetM4(Invoke(mL2W, Invoke(mGetTransform, smr, NULL), NULL));
    M4 *poseData = (M4 *)ArrayItems(poses);
    uint32_t np = il2cpp_array_length(poses), nb = il2cpp_array_length(smrBones);

    // Hips = BipSpine; кістки під ним у порядку обходу в глибину (батьки перед дітьми), як у мосту Delirium.
    Il2CppObject *hips = NULL;
    for (uint32_t i = 0; i < nb; i++)
        if ([Name(ArrayItems(smrBones)[i]) isEqualToString:@"BipSpine"]) { hips = ArrayItems(smrBones)[i]; break; }
    if (!hips) { [o appendString:@"BipSpine not found\n"]; return; }
    Il2CppArray *tr = ComponentsInChildren(hips, kTransform);
    uint32_t n = tr ? il2cpp_array_length(tr) : 0;
    if (n == 0) return;
    Il2CppObject **bones = ArrayItems(tr);

    Il2CppObject *parentOf = NULL;
    const MethodInfo *mParent = M(kTransform, "get_parent", 0);
    int *parents = calloc(n, sizeof(int)), *parts = calloc(n, sizeof(int));
    float *places = calloc(n * 3, sizeof(float));
    int bindFound = 0;
    for (uint32_t b = 0; b < n; b++) {
        parentOf = Invoke(mParent, bones[b], NULL);
        parents[b] = -1;
        if (b > 0) for (uint32_t q = 0; q < b; q++) if (bones[q] == parentOf) { parents[b] = (int)q; break; }
        parts[b] = BipedPart(Name(bones[b]));
        // Bind pose: SMR.localToWorld * inverse(bindpose[i]); інакше — поточна поза.
        M4 w = RetM4(Invoke(mL2W, bones[b], NULL));
        for (uint32_t i = 0; i < nb && i < np; i++)
            if (ArrayItems(smrBones)[i] == bones[b]) { w = MMul(smrL2W, MInvAffine(poseData[i])); bindFound++; break; }
        places[b * 3] = w.m[12]; places[b * 3 + 1] = w.m[14]; places[b * 3 + 2] = w.m[13];  // Unity -> NM: (x, z, y)
    }
    [o appendFormat:@"bones under hips: %u (bind pose found for %d)\nmap:", n, bindFound];
    for (uint32_t b = 0; b < n; b++) if (parts[b] >= 0) [o appendFormat:@" %@=%d", Name(bones[b]), parts[b]];

    char report[2048] = {0};
    int issues = nm_rig_check((int)n, parents, places, parts, report, sizeof report);
    [o appendFormat:@"\nnm_rig_check: %d issue(s)\n%s\n", issues, report];
    float joints[63] = {0};
    if (nm_rig_joints((int)n, parents, places, parts, joints) < 0) {
        char err[512] = {0};
        nm_last_error(err, sizeof err);
        [o appendFormat:@"nm_rig_joints error: %s\n", err];
    } else {
        [o appendString:@"21 joints (NM space, m):\n"];
        for (int k = 0; k < 21; k++) [o appendFormat:@"  %2d (%.3f, %.3f, %.3f)\n", k, joints[k * 3], joints[k * 3 + 1], joints[k * 3 + 2]];
    }
    free(parents); free(parts); free(places);
}

static NSString *BuildDump(void) {
    if (!gReady || !InitDump()) return nil;
    NSMutableString *o = [NSMutableString stringWithString:@"DRPanel dump (Dark Riddle)\n\n"];

    Il2CppArray *ns = FindAll(gNeighborType);
    uint32_t nn = ns ? il2cpp_array_length(ns) : 0;
    [o appendFormat:@"Neighbors: %u\n", nn];
    for (uint32_t i = 0; i < nn && i < 3; i++) {
        Il2CppObject *nb = ArrayItems(ns)[i];
        Il2CppObject *tr = Invoke(mGetTransform, nb, NULL);
        V3 pos = RetV3(Invoke(mPos, tr, NULL)), sc = RetV3(Invoke(mLossyScale, tr, NULL));
        [o appendFormat:@"\n=== Neighbor #%u: %@ (class %@) level=%@\npos (%.2f, %.2f, %.2f) scale (%.3f, %.3f, %.3f)\n",
                        i, Name(nb), ClassName(nb), Str(GetObjField(nb, "_currentLevelName")),
                        pos.x, pos.y, pos.z, sc.x, sc.y, sc.z];

        void *a1[] = { TypeOf(kComponent) };
        Il2CppArray *comps = (Il2CppArray *)Invoke(mGetComponents, nb, a1);
        [o appendString:@"Components on root:"];
        for (uint32_t c = 0; comps && c < il2cpp_array_length(comps); c++) [o appendFormat:@" %@", ClassName(ArrayItems(comps)[c])];

        Il2CppArray *anims = ComponentsInChildren(nb, kAnimator);
        for (uint32_t a = 0; anims && a < il2cpp_array_length(anims); a++) {
            Il2CppObject *an = ArrayItems(anims)[a];
            BOOL human = RetBool(Invoke(mIsHuman, an, NULL));
            [o appendFormat:@"\n\nAnimator '%@' humanoid=%d\n", Name(Invoke(mGetGameObject, an, NULL)), human];
            if (!human) continue;
            int ids[] = {0,1,2,3,4,5,6,7,8,54,9,10,11,12,13,14,15,16,17,18,19,20};
            const char *names[] = {"Hips","LUpperLeg","RUpperLeg","LLowerLeg","RLowerLeg","LFoot","RFoot","Spine","Chest",
                                   "UpperChest","Neck","Head","LShoulder","RShoulder","LUpperArm","RUpperArm","LLowerArm",
                                   "RLowerArm","LHand","RHand","LToes","RToes"};
            for (int b = 0; b < 22; b++) {
                int id = ids[b];
                void *args[] = { &id };
                Il2CppObject *bt = Invoke(mBoneT, an, args);
                [o appendFormat:@"  %-10s -> %@\n", names[b], bt ? Name(bt) : @"-"];
            }
        }

        Il2CppArray *smrs = ComponentsInChildren(nb, kSMR);
        for (uint32_t s = 0; smrs && s < il2cpp_array_length(smrs); s++) {
            Il2CppObject *smr = ArrayItems(smrs)[s];
            Il2CppArray *bones = (Il2CppArray *)Invoke(mSmrBones, smr, NULL);
            uint32_t bc = bones ? il2cpp_array_length(bones) : 0;
            [o appendFormat:@"\nSkinnedMeshRenderer '%@' root=%@ bones=%u:", Name(smr), Name(Invoke(mSmrRoot, smr, NULL)), bc];
            for (uint32_t b = 0; b < bc; b++) [o appendFormat:@"%@%@", b % 6 ? @", " : @"\n  ", Name(ArrayItems(bones)[b])];
        }

        Il2CppArray *cols = ComponentsInChildren(nb, kCollider);
        [o appendString:@"\n\nColliders on neighbor:"];
        for (uint32_t c = 0; cols && c < il2cpp_array_length(cols); c++) {
            Il2CppObject *col = ArrayItems(cols)[c];
            [o appendFormat:@"\n  %@ on %@ trigger=%d", ClassName(col), Name(col), RetBool(Invoke(mIsTrigger, col, NULL))];
        }

        [o appendString:@"\n\nHierarchy (local positions):\n"];
        int lines = 0;
        DumpTree(o, tr, 0, &lines);
        AppendRigReport(o, nb);
    }

    // Рівень: скільки колайдерів, яких типів, чи читаються меші (Delirium потрібні трикутники)
    Il2CppArray *all = FindAll(TypeOf(kCollider));
    uint32_t ac = all ? il2cpp_array_length(all) : 0;
    NSMutableDictionary<NSString *, NSNumber *> *byType = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *byLayer = [NSMutableDictionary dictionary];
    long verts = 0; int readable = 0, unreadable = 0, triggers = 0;
    V3 mn = {1e9, 1e9, 1e9}, mx = {-1e9, -1e9, -1e9};
    for (uint32_t i = 0; i < ac; i++) {
        Il2CppObject *col = ArrayItems(all)[i];
        NSString *cn = ClassName(col);
        byType[cn] = @(byType[cn].intValue + 1);
        if (RetBool(Invoke(mIsTrigger, col, NULL))) { triggers++; continue; }
        NSNumber *layer = @(RetInt(Invoke(mGetLayer, Invoke(mGetGameObject, col, NULL), NULL)));
        byLayer[layer] = @(byLayer[layer].intValue + 1);
        Il2CppObject *bb = Invoke(mBounds, col, NULL);
        if (bb) {
            Bounds3 b = *(Bounds3 *)il2cpp_object_unbox(bb);
            mn.x = fminf(mn.x, b.center.x - b.extents.x); mx.x = fmaxf(mx.x, b.center.x + b.extents.x);
            mn.y = fminf(mn.y, b.center.y - b.extents.y); mx.y = fmaxf(mx.y, b.center.y + b.extents.y);
            mn.z = fminf(mn.z, b.center.z - b.extents.z); mx.z = fmaxf(mx.z, b.center.z + b.extents.z);
        }
        if ([cn isEqualToString:@"MeshCollider"]) {
            Il2CppObject *mesh = Invoke(mSharedMesh, col, NULL);
            if (mesh) {
                verts += RetInt(Invoke(mVertCount, mesh, NULL));
                if (RetBool(Invoke(mReadable, mesh, NULL))) readable++; else unreadable++;
            }
        }
    }
    [o appendFormat:@"\n\n=== Level colliders: %u (triggers %d)\nBy type: %@\nBy layer (solid): %@\n"
                     "MeshCollider meshes: readable %d, not readable %d, vertices %ld\n"
                     "Solid bounds: min (%.1f, %.1f, %.1f) max (%.1f, %.1f, %.1f)\n",
                     ac, triggers, byType, byLayer, readable, unreadable, verts, mn.x, mn.y, mn.z, mx.x, mx.y, mx.z];

    Il2CppArray *players = FindAll(gPlayerType);
    if (players && il2cpp_array_length(players) > 0) {
        V3 pp = RetV3(Invoke(mPos, Invoke(mGetTransform, ArrayItems(players)[0], NULL), NULL));
        [o appendFormat:@"Player pos (%.2f, %.2f, %.2f)\n", pp.x, pp.y, pp.z];
    }
    return o;
}

#include "Ragdoll.inc.m"

#pragma mark - UI

@interface DRPassWindow : UIWindow @end
@implementation DRPassWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

@interface DRRootVC : UIViewController @end
@implementation DRRootVC
- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

@interface DRPanel : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, strong) DRPassWindow *window;
@property (nonatomic, strong) UIButton *bubble;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) NSMutableArray<UIControl *> *controls;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) UIButton *ragdollButton;
@property (nonatomic) CFTimeInterval lastFrame;
@end

@implementation DRPanel

+ (instancetype)shared { static DRPanel *s; static dispatch_once_t t; dispatch_once(&t, ^{ s = [DRPanel new]; }); return s; }

- (UIWindowScene *)scene {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive)
            return (UIWindowScene *)s;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) return (UIWindowScene *)s;
    return nil;
}

- (void)start {
    UIWindowScene *scene = [self scene];
    if (!scene) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [self start]; }); return; }

    self.controls = [NSMutableArray array];
    self.window = [[DRPassWindow alloc] initWithWindowScene:scene];
    self.window.frame = scene.coordinateSpace.bounds;
    self.window.windowLevel = UIWindowLevelAlert + 10;
    self.window.backgroundColor = UIColor.clearColor;
    DRRootVC *vc = [DRRootVC new];
    vc.view.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = vc;
    self.window.hidden = NO;

    [self buildBubble];
    [self buildPanel];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)buildBubble {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(20, 80, 52, 52);
    b.layer.cornerRadius = 26;
    b.backgroundColor = [UIColor colorWithRed:0.55 green:0.1 blue:0.1 alpha:0.85];
    b.layer.borderColor = UIColor.whiteColor.CGColor;
    b.layer.borderWidth = 1.5;
    [b setTitle:@"DR" forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [b addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [b addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.window.rootViewController.view addSubview:b];
    self.bubble = b;
}

- (void)drag:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint d = [g translationInView:v.superview];
    CGRect bounds = v.superview.bounds;
    CGPoint c = CGPointMake(v.center.x + d.x, v.center.y + d.y);
    c.x = MAX(v.bounds.size.width / 2, MIN(bounds.size.width - v.bounds.size.width / 2, c.x));
    c.y = MAX(v.bounds.size.height / 2, MIN(bounds.size.height - v.bounds.size.height / 2, c.y));
    v.center = c;
    [g setTranslation:CGPointZero inView:v.superview];
}

- (void)dragPanel:(UIPanGestureRecognizer *)g {
    UIView *v = self.panel;
    CGPoint d = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + d.x, v.center.y + d.y);
    [g setTranslation:CGPointZero inView:v.superview];
}

- (void)togglePanel { self.panel.hidden = !self.panel.hidden; }

- (UILabel *)label:(NSString *)t frame:(CGRect)f size:(CGFloat)s bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.text = t;
    l.textColor = UIColor.whiteColor;
    l.font = bold ? [UIFont boldSystemFontOfSize:s] : [UIFont systemFontOfSize:s];
    l.adjustsFontSizeToFitWidth = YES;
    return l;
}

- (CGFloat)addSwitch:(NSString *)title tag:(NSInteger)tag y:(CGFloat)y to:(UIView *)p {
    [p addSubview:[self label:title frame:CGRectMake(14, y, 190, 31) size:14 bold:NO]];
    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(214, y, 51, 31)];
    sw.tag = tag;
    sw.onTintColor = [UIColor colorWithRed:0.75 green:0.15 blue:0.15 alpha:1];
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [p addSubview:sw];
    [self.controls addObject:sw];
    return y + 40;
}

- (CGFloat)addSlider:(NSString *)title tag:(NSInteger)tag min:(float)mn max:(float)mx y:(CGFloat)y to:(UIView *)p {
    UILabel *l = [self label:[NSString stringWithFormat:@"%@: x1.00", title] frame:CGRectMake(14, y, 250, 18) size:13 bold:NO];
    l.tag = 1000 + tag;
    l.accessibilityHint = title;
    [p addSubview:l];
    UISlider *s = [[UISlider alloc] initWithFrame:CGRectMake(14, y + 20, 252, 28)];
    s.minimumValue = mn; s.maximumValue = mx; s.value = 1.0;
    s.tag = tag;
    s.minimumTrackTintColor = [UIColor colorWithRed:0.75 green:0.15 blue:0.15 alpha:1];
    [s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [p addSubview:s];
    [self.controls addObject:s];
    return y + 56;
}

- (void)buildPanel {
    UIView *root = self.window.rootViewController.view;
    UIView *p = [[UIView alloc] initWithFrame:CGRectMake(90, 30, 280, 0)];
    p.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    p.layer.cornerRadius = 14;
    p.layer.borderColor = [UIColor colorWithRed:0.75 green:0.15 blue:0.15 alpha:1].CGColor;
    p.layer.borderWidth = 1;
    p.clipsToBounds = YES;

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 280, 40)];
    header.backgroundColor = [UIColor colorWithRed:0.45 green:0.08 blue:0.08 alpha:1];
    [header addSubview:[self label:@"Dark Riddle Panel" frame:CGRectMake(14, 0, 200, 40) size:16 bold:YES]];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(240, 4, 32, 32);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [close addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:close];
    [header addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragPanel:)]];
    [p addSubview:header];

    CGFloat y = 50;
    y = [self addSwitch:@"Невидимість для сусіда" tag:1 y:y to:p];
    y = [self addSwitch:@"Заморозити сусіда" tag:2 y:y to:p];
    y = [self addSwitch:@"Без оглушень і пасток" tag:3 y:y to:p];
    y = [self addSlider:@"Швидкість гравця" tag:4 min:1 max:4 y:y to:p];
    y = [self addSlider:@"Висота стрибка" tag:5 min:1 max:5 y:y to:p];
    y = [self addSlider:@"Швидкість гри" tag:6 min:0.25 max:3 y:y to:p];

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    reset.frame = CGRectMake(14, y, 252, 32);
    reset.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1];
    reset.layer.cornerRadius = 8;
    [reset setTitle:@"Скинути все" forState:UIControlStateNormal];
    [reset setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:reset];
    [self.controls addObject:reset];
    y += 40;

    self.ragdollButton = [self actionButton:@"Ragdoll сусіда" y:y action:@selector(ragdollTapped) to:p];
    self.ragdollButton.backgroundColor = [UIColor colorWithRed:0.45 green:0.08 blue:0.08 alpha:1];
    y += 40;
    [self actionButton:@"Файли GTA IV…" y:y action:@selector(gtaTapped) to:p];
    y += 40;

    UIButton *dump = [UIButton buttonWithType:UIButtonTypeSystem];
    dump.frame = CGRectMake(14, y, 252, 32);
    dump.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1];
    dump.layer.cornerRadius = 8;
    [dump setTitle:@"Зняти скелет сусіда (лог)" forState:UIControlStateNormal];
    [dump setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [dump addTarget:self action:@selector(dumpTapped) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:dump];
    [self.controls addObject:dump];
    y += 40;

    self.status = [self label:@"Очікую запуск гри…" frame:CGRectMake(14, y, 252, 20) size:12 bold:NO];
    self.status.textColor = [UIColor colorWithWhite:0.7 alpha:1];
    [p addSubview:self.status];
    y += 28;

    // Якщо панель не влазить по висоті (альбомна орієнтація), вміст під заголовком прокручується.
    CGFloat maxH = root.bounds.size.height - 40;
    if (maxH > 200 && y > maxH) {
        UIScrollView *sv = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 40, 280, maxH - 40)];
        sv.contentSize = CGSizeMake(280, y - 40);
        sv.indicatorStyle = UIScrollViewIndicatorStyleWhite;
        for (UIView *v in [p.subviews copy]) {
            if (v == header) continue;
            [v removeFromSuperview];
            v.frame = CGRectOffset(v.frame, 0, -40);
            [sv addSubview:v];
        }
        [p addSubview:sv];
        y = maxH;
    }
    CGRect f = p.frame; f.origin.y = 20; f.size.height = y; p.frame = f;
    p.hidden = YES;
    [root addSubview:p];
    self.panel = p;
    [root bringSubviewToFront:self.bubble];
}

- (void)switchChanged:(UISwitch *)s {
    if (s.tag == 1) optInvisible = s.on;
    if (s.tag == 2) optFreeze = s.on;
    if (s.tag == 3) optNoEffects = s.on;
    [self tick];
}

- (void)sliderChanged:(UISlider *)s {
    float v = roundf(s.value * 20.0f) / 20.0f;  // крок 0.05
    if (s.tag == 4) optSpeed = v;
    if (s.tag == 5) optJump = v;
    if (s.tag == 6) optTimeScale = v;
    UILabel *l = (UILabel *)[self.panel viewWithTag:1000 + s.tag];
    l.text = [NSString stringWithFormat:@"%@: x%.2f", l.accessibilityHint, v];
}

- (UIButton *)actionButton:(NSString *)title y:(CGFloat)y action:(SEL)sel to:(UIView *)p {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(14, y, 252, 32);
    b.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1];
    b.layer.cornerRadius = 8;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:b];
    [self.controls addObject:b];
    return b;
}

#pragma mark Ragdoll

- (void)updateRagdollButton {
    [self.ragdollButton setTitle:gDoll.active ? @"Підняти сусіда" : @"Ragdoll сусіда" forState:UIControlStateNormal];
}

- (void)gtaTapped {
    UIDocumentPickerViewController *pk = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeFolder, UTTypeItem] asCopy:NO];
    pk.allowsMultipleSelection = YES;
    pk.delegate = self;
    [self.window.rootViewController presentViewController:pk animated:YES completion:nil];
    self.status.text = @"Вибери папку з GTAIV.exe / default.xex і файлами Delirium";
}

- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *got = ImportGTAFiles(urls);
    self.status.text = got.length ? [@"Скопійовано: " stringByAppendingString:got] : @"Потрібних файлів там немає";
    [self prepareDelirium:nil];
}

// Ключ для default.xex (раз, з інтернету), потім запуск Delirium; then — що робити, коли готово.
- (void)prepareDelirium:(void (^)(void))then {
    NSString *exe = GameExeIn(DeliriumDataDir());
    if (exe && NeedsXexKey(exe)) {
        self.status.text = @"Беру ключ для default.xex (раз, з інтернету)…";
        FetchXexKey(^(NSString *error) {
            if (error) { self.status.text = [@"Ключ не отримано: " stringByAppendingString:error]; return; }
            [self prepareDelirium:then];
        });
        return;
    }
    if (StartDelirium()) {
        self.status.text = @"Delirium готова ✓";
        if (then) then();
    } else self.status.text = gDeliriumError;
}

- (void)ragdollTapped {
    if (!gReady) return;
    if (IsOnline()) { self.status.text = @"В онлайні ragdoll вимкнено"; return; }
    if (gDoll.active) { GetUpDoll(); [self updateRagdollButton]; return; }
    if (!gBaseBuild) {
        if (!GameExeIn(DeliriumDataDir())) { [self gtaTapped]; return; }
        [self prepareDelirium:^{ [self ragdollTapped]; }];
        return;
    }
    Il2CppArray *ns = FindAll(gNeighborType);
    if (!ns || il2cpp_array_length(ns) == 0) { self.status.text = @"Сусіда не знайдено — зайди в рівень"; return; }
    Il2CppObject *nb = ArrayItems(ns)[0];
    V3 dir = v3(0, 0, 1);
    Il2CppArray *ps = FindAll(gPlayerType);
    if (InitRagdollAPI() && ps && il2cpp_array_length(ps) > 0)
        dir = vsub(TrPos(Invoke(mGetTransform, nb, NULL)), TrPos(Invoke(mGetTransform, ArrayItems(ps)[0], NULL)));
    NSString *err = StartDoll(nb, dir);
    if (err) { self.status.text = [@"Ragdoll: " stringByAppendingString:err]; return; }
    self.lastFrame = 0;
    gLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(dollFrame:)];
    [gLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    self.status.text = @"Сусід у Delirium";
    [self updateRagdollButton];
}

- (void)dollFrame:(CADisplayLink *)link {
    CFTimeInterval dt = self.lastFrame > 0 ? link.timestamp - self.lastFrame : 1.0 / 60.0;
    self.lastFrame = link.timestamp;
    StepDoll(dt);
    if (!gDoll.active) { [self updateRagdollButton]; self.status.text = @"Сусід піднявся"; }
}

- (void)dumpTapped {
    NSString *text = BuildDump();
    if (!text) { self.status.text = @"Гра ще не готова"; return; }
    if ([text containsString:@"Neighbors: 0"]) self.status.text = @"Сусіда не знайдено — зайди в рівень";
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"drpanel-dump.txt"];
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIActivityViewController *av = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    av.popoverPresentationController.sourceView = self.panel;
    av.popoverPresentationController.sourceRect = self.panel.bounds;
    [self.window.rootViewController presentViewController:av animated:YES completion:nil];
}

- (void)resetTapped {
    ResetAll();
    [self syncControls];
    [self tick];
}

- (void)syncControls {
    for (UIControl *c in self.controls) {
        if ([c isKindOfClass:UISwitch.class]) [(UISwitch *)c setOn:NO animated:YES];
        if ([c isKindOfClass:UISlider.class]) { [(UISlider *)c setValue:1.0 animated:YES]; [self sliderChanged:(UISlider *)c]; }
    }
}

- (void)setControlsEnabled:(BOOL)en {
    for (UIControl *c in self.controls) { c.enabled = en; c.alpha = en ? 1.0 : 0.4; }
}

- (void)tick {
    if (!gReady) {
        gReady = InitGame();
        if (!gReady) { self.status.text = @"Очікую запуск гри…"; [self setControlsEnabled:NO]; return; }
    }

    if (IsOnline()) {
        if (!gWasOnline) {
            ResetAll();
            [self syncControls];
            ApplyNeighbors(); ApplyPlayer(); ApplyTimeScale();  // повертаємо стандартні значення
            gWasOnline = YES;
        }
        if (gDoll.active) { GetUpDoll(); [self updateRagdollButton]; }
        self.status.text = @"Онлайн-режим: панель вимкнена";
        [self setControlsEnabled:NO];
        return;
    }
    gWasOnline = NO;
    [self setControlsEnabled:YES];

    ApplyNeighbors();
    ApplyPlayer();
    ApplyTimeScale();
    if (gDoll.active) return;
    static int quiet = 0;  // повідомлення кнопок не перетираються одразу
    if (++quiet % 8 == 0)
        self.status.text = [NSString stringWithFormat:@"%@ · Delirium %@", gLastPlayer ? @"Працює ✓" : @"Готово. Зайди в рівень",
                                                                         gBaseBuild ? @"готова" : [NSString stringWithFormat:@"v%d", nm_version()]];
}

@end

#pragma mark - Entry

__attribute__((constructor)) static void DRPanelInit(void) {
    __block id token = [NSNotificationCenter.defaultCenter
        addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        [NSNotificationCenter.defaultCenter removeObserver:token];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [[DRPanel shared] start];
        });
    }];
}
