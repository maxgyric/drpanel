// Ragdoll сусіда на фізиці Delirium (порт потрібної частини DeliriumRagdolls.cs з maxgyric/delirium-ios).
// Підключається в Tweak.m через #include: користується його il2cpp-хелперами.
// Координати: NM — Z вгору, праворукі; Unity — Y вгору, ліворукі. Точки (x, y, z) -> (x, z, y),
// повороти (x, y, z, w) -> (-x, -z, -y, w), як Nm()/Turn() у мосту.

#pragma mark - NM API

extern int nm_crash_report(const char *dir);
extern int nm_unlock(const char *exe_path);
extern int nm_init(const char *xrt_path);
extern int nm_load_task_params(const char *path);
extern void *nm_build_load(const char *path);
extern void nm_build_destroy(void *b);
extern void *nm_build_fit_sized(void *build, const float *joints, int mode);
extern float nm_build_get_scale(void *b);
extern void *nm_world_create(void);
extern void nm_world_destroy(void *w);
extern int nm_world_set_scale(void *w, float scale);
extern int nm_world_add_mesh(void *w, const float *positions, int vertices, const uint32_t *triangles, int count, const uint8_t *materials);
extern int nm_world_add_floor(void *w, float x, float y, float z, float half);
extern int nm_world_step_agents(void *w, void **agents, int count, float dt, int threads);
extern void *nm_agent_create(void *b, const float *pos, float yaw, float seed);
extern void nm_agent_destroy(void *a);
extern int nm_agent_apply_push(void *a, const float *at, const float *impulse);
extern int nm_agent_add_velocity(void *a, const float *dv);
extern float nm_agent_get_lying(void *a, float *head, int *face_up);
extern int nm_agent_should_get_up(void *a, float after);
extern int nm_msg_begin(void *a, const char *name);
extern int nm_msg_set_bool(void *a, const char *name, int v);
extern int nm_msg_send(void *a, void *w);
extern void *nm_rig_create(void *a, int bones, const int *parents, const float *rest, const int *map);
extern void nm_rig_destroy(void *r);
extern int nm_rig_pose(void *r, void *a, float *out);
extern int nm_rig_take(void *r, void *a, const float *now, const float *before, float dt);

#define NM_SIZE_REAL 0

// Обгортки Unity-об'єктів, які тримаємо між кадрами, закріплені від збирача сміття il2cpp.
static uint32_t (*il2cpp_gchandle_new)(Il2CppObject *, bool);
static void (*il2cpp_gchandle_free)(uint32_t);
static NSMutableArray<NSNumber *> *gKept;
static Il2CppObject *Keep(Il2CppObject *o) {
    if (!o) return o;
    if (!il2cpp_gchandle_new) { il2cpp_gchandle_new = dlsym(RTLD_DEFAULT, "il2cpp_gchandle_new"); il2cpp_gchandle_free = dlsym(RTLD_DEFAULT, "il2cpp_gchandle_free"); }
    if (!gKept) gKept = [NSMutableArray array];
    if (il2cpp_gchandle_new) [gKept addObject:@(il2cpp_gchandle_new(o, false))];
    return o;
}
static void FreeKept(void) {
    for (NSNumber *h in gKept) if (il2cpp_gchandle_free) il2cpp_gchandle_free(h.unsignedIntValue);
    [gKept removeAllObjects];
}
// Знищений Unity-об'єкт: його m_CachedPtr (0x10 у UnityEngine.Object) обнулюється.
static inline BOOL UAlive(Il2CppObject *o) { return o && *(void **)((char *)o + 0x10) != NULL; }

static NSString *NMError(void) {
    char e[512] = {0};
    nm_last_error(e, sizeof e);
    return @(e);
}

#pragma mark - Math

typedef struct { float x, y, z, w; } Q4;

static inline V3 v3(float x, float y, float z) { V3 r = {x, y, z}; return r; }
static inline V3 vadd(V3 a, V3 b) { return v3(a.x + b.x, a.y + b.y, a.z + b.z); }
static inline V3 vsub(V3 a, V3 b) { return v3(a.x - b.x, a.y - b.y, a.z - b.z); }
static inline V3 vmul(V3 a, float k) { return v3(a.x * k, a.y * k, a.z * k); }
static inline float vdot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline V3 vcross(V3 a, V3 b) { return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x); }
static inline float vlen(V3 a) { return sqrtf(vdot(a, a)); }
static inline V3 vnorm(V3 a) { float l = vlen(a); return l > 1e-8f ? vmul(a, 1 / l) : v3(0, 0, 0); }

static inline Q4 qmul(Q4 a, Q4 b) {
    Q4 r = { a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
             a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
             a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
             a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z };
    return r;
}
static inline Q4 qaxis(V3 axis, float ang) {
    V3 n = vnorm(axis); float s = sinf(ang / 2);
    Q4 r = { n.x * s, n.y * s, n.z * s, cosf(ang / 2) };
    return r;
}
static inline V3 qrot(Q4 q, V3 v) {
    V3 u = v3(q.x, q.y, q.z);
    V3 t = vmul(vcross(u, v), 2);
    return vadd(vadd(v, vmul(t, q.w)), vcross(u, t));
}

// Поворот з 3x3 частини матриці (стовпці нормуються: масштаб відкидається).
static Q4 QFromM4(M4 a) {
    V3 c0 = vnorm(v3(a.m[0], a.m[1], a.m[2])), c1 = vnorm(v3(a.m[4], a.m[5], a.m[6])), c2 = vnorm(v3(a.m[8], a.m[9], a.m[10]));
    float m00 = c0.x, m10 = c0.y, m20 = c0.z, m01 = c1.x, m11 = c1.y, m21 = c1.z, m02 = c2.x, m12 = c2.y, m22 = c2.z;
    Q4 q;
    float tr = m00 + m11 + m22;
    if (tr > 0) {
        float s = sqrtf(tr + 1) * 2;
        q = (Q4){ (m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s, 0.25f * s };
    } else if (m00 > m11 && m00 > m22) {
        float s = sqrtf(1 + m00 - m11 - m22) * 2;
        q = (Q4){ 0.25f * s, (m01 + m10) / s, (m02 + m20) / s, (m21 - m12) / s };
    } else if (m11 > m22) {
        float s = sqrtf(1 + m11 - m00 - m22) * 2;
        q = (Q4){ (m01 + m10) / s, 0.25f * s, (m12 + m21) / s, (m02 - m20) / s };
    } else {
        float s = sqrtf(1 + m22 - m00 - m11) * 2;
        q = (Q4){ (m02 + m20) / s, (m12 + m21) / s, 0.25f * s, (m10 - m01) / s };
    }
    return q;
}

static inline V3 M4Pos(M4 a) { return v3(a.m[12], a.m[13], a.m[14]); }
static inline V3 M4Point(M4 a, V3 p) {
    return v3(a.m[0] * p.x + a.m[4] * p.y + a.m[8] * p.z + a.m[12],
              a.m[1] * p.x + a.m[5] * p.y + a.m[9] * p.z + a.m[13],
              a.m[2] * p.x + a.m[6] * p.y + a.m[10] * p.z + a.m[14]);
}
static inline float M4Det3(M4 a) {
    float *m = a.m;
    return m[0] * (m[5] * m[10] - m[9] * m[6]) - m[4] * (m[1] * m[10] - m[9] * m[2]) + m[8] * (m[1] * m[6] - m[5] * m[2]);
}

// Unity <-> NM
static inline void NmP(V3 v, float *o) { o[0] = v.x; o[1] = v.z; o[2] = v.y; }
static inline void NmQ(Q4 q, float *o) { o[0] = -q.x; o[1] = -q.z; o[2] = -q.y; o[3] = q.w; }
static inline V3 UnP(const float *f) { return v3(f[0], f[2], f[1]); }
static inline Q4 UnQ(const float *f) { Q4 q = { -f[0], -f[2], -f[1], f[3] }; return q; }

#pragma mark - Unity calls

static Il2CppClass *kPhysics, *kBehaviour, *kRigidbody, *kNavAgent, *kBox;
static const MethodInfo *mTrGetRot, *mTrSetRot, *mTrSetLocalRot, *mTrSetPos, *mTrSetPosRot, *mTrIsChildOf, *mTrParent,
                        *mTrW2L, *mBhSetEnabled, *mBhGetEnabled, *mRbGetKin, *mRbSetKin, *mNavSetUpdPos, *mNavSetUpdRot,
                        *mNavGetUpdPos, *mNavVel, *mNavWarp, *mOverlapSphere, *mRaycastAll, *mColRb, *mColEnabled,
                        *mBoxCenter, *mBoxSize, *mInstanceId, *mCompT;

static BOOL InitRagdollAPI(void) {
    static BOOL done = NO;
    if (done) return YES;
    if (!InitDump()) return NO;
    kPhysics = FindClass("UnityEngine", "Physics");
    kBehaviour = FindClass("UnityEngine", "Behaviour");
    kRigidbody = FindClass("UnityEngine", "Rigidbody");
    kNavAgent = FindClass("UnityEngine.AI", "NavMeshAgent");
    kBox = FindClass("UnityEngine", "BoxCollider");
    if (!kPhysics || !kBehaviour || !kRigidbody || !kBox) return NO;
    mTrGetRot = M(kTransform, "get_rotation", 0);
    mTrSetRot = M(kTransform, "set_rotation", 1);
    mTrSetLocalRot = M(kTransform, "set_localRotation", 1);
    mTrSetPos = M(kTransform, "set_position", 1);
    mTrSetPosRot = M(kTransform, "SetPositionAndRotation", 2);
    mTrIsChildOf = M(kTransform, "IsChildOf", 1);
    mTrParent = M(kTransform, "get_parent", 0);
    mTrW2L = M(kTransform, "get_worldToLocalMatrix", 0);
    mBhSetEnabled = M(kBehaviour, "set_enabled", 1);
    mBhGetEnabled = M(kBehaviour, "get_enabled", 0);
    mRbGetKin = M(kRigidbody, "get_isKinematic", 0);
    mRbSetKin = M(kRigidbody, "set_isKinematic", 1);
    mNavSetUpdPos = M(kNavAgent, "set_updatePosition", 1);
    mNavSetUpdRot = M(kNavAgent, "set_updateRotation", 1);
    mNavGetUpdPos = M(kNavAgent, "get_updatePosition", 0);
    mNavVel = M(kNavAgent, "get_velocity", 0);
    mNavWarp = M(kNavAgent, "Warp", 1);
    mOverlapSphere = FindMethodWithParam(kPhysics, "OverlapSphere", 2, "UnityEngine.Vector3");
    mRaycastAll = FindMethodWithParam(kPhysics, "RaycastAll", 5, "UnityEngine.Vector3");
    mColRb = M(kCollider, "get_attachedRigidbody", 0);
    mColEnabled = M(kCollider, "get_enabled", 0);
    mBoxCenter = M(kBox, "get_center", 0);
    mBoxSize = M(kBox, "get_size", 0);
    mInstanceId = M(kUObject, "GetInstanceID", 0);
    mCompT = mGetTransform;
    if (!mTrSetPosRot || !mTrSetLocalRot || !mTrSetRot || !mOverlapSphere || !mRaycastAll || !mTrIsChildOf) return NO;
    done = YES;
    return YES;
}

static V3 TrPos(Il2CppObject *t) { return RetV3(Invoke(mPos, t, NULL)); }
static Q4 TrRot(Il2CppObject *t) { Q4 q = {0, 0, 0, 1}; Il2CppObject *b = Invoke(mTrGetRot, t, NULL); if (b) q = *(Q4 *)il2cpp_object_unbox(b); return q; }
static void TrSetPosRot(Il2CppObject *t, V3 p, Q4 q) { void *a[] = { &p, &q }; Invoke(mTrSetPosRot, t, a); }
static void TrSetRot(Il2CppObject *t, Q4 q) { void *a[] = { &q }; Invoke(mTrSetRot, t, a); }
static void TrSetLocalRot(Il2CppObject *t, Q4 q) { void *a[] = { &q }; Invoke(mTrSetLocalRot, t, a); }
static void TrSetPos(Il2CppObject *t, V3 p) { void *a[] = { &p }; Invoke(mTrSetPos, t, a); }
static BOOL TrIsChildOf(Il2CppObject *t, Il2CppObject *parent) { void *a[] = { parent }; return RetBool(Invoke(mTrIsChildOf, t, a)); }
static void SetEnabled(Il2CppObject *beh, bool on) { void *a[] = { &on }; Invoke(mBhSetEnabled, beh, a); }

// Земля під точкою: найближче не-тригерне влучання вниз, крім колайдерів сусіда.
static float GroundUnder(V3 from, Il2CppObject *ownerTr, float fallback) {
    V3 down = v3(0, -1, 0);
    float dist = 500; int mask = -1, qti = 1;  // QueryTriggerInteraction.Ignore
    void *a[] = { &from, &down, &dist, &mask, &qti };
    Il2CppArray *hits = (Il2CppArray *)Invoke(mRaycastAll, NULL, a);
    if (!hits) return fallback;
    NSMutableSet<NSNumber *> *mine = [NSMutableSet set];
    Il2CppArray *own = ComponentsInChildren(ownerTr, kCollider);
    for (uint32_t i = 0; own && i < il2cpp_array_length(own); i++) [mine addObject:@(RetInt(Invoke(mInstanceId, ArrayItems(own)[i], NULL)))];
    float best = 1e9, y = fallback;
    char *data = (char *)ArrayItems(hits);
    for (uint32_t i = 0; i < il2cpp_array_length(hits); i++) {
        char *h = data + i * 44;  // RaycastHit: Point(0) Normal(0xC) FaceID(0x18) Distance(0x1C) UV(0x20) Collider(0x28)
        float d = *(float *)(h + 0x1C);
        int cid = *(int *)(h + 0x28);
        if ([mine containsObject:@(cid)]) continue;
        if (d < best) { best = d; y = ((V3 *)h)->y; }
    }
    return y;
}

#pragma mark - Level (бокси навколо сусіда -> трикутники NM)

typedef struct { NSMutableData *pts, *tris; } LevelMesh;

static void LvTri(LevelMesh *lm, V3 a, V3 b, V3 d) {
    uint32_t at = (uint32_t)(lm->pts.length / sizeof(float) / 3);
    float p[9]; NmP(a, p); NmP(d, p + 3); NmP(b, p + 6);  // a, d, b: дзеркалення осей обертає порядок
    [lm->pts appendBytes:p length:sizeof p];
    uint32_t t[3] = { at, at + 1, at + 2 };
    [lm->tris appendBytes:t length:sizeof t];
}

// Трикутники ширші за 4 м по горизонталі NM відкидає: ділимо найдовше ребро навпіл.
static void LvConform(LevelMesh *lm, V3 a, V3 b, V3 c, int depth) {
    float ab = fmaxf(fabsf(a.x - b.x), fabsf(a.z - b.z)), bc = fmaxf(fabsf(b.x - c.x), fabsf(b.z - c.z)), ca = fmaxf(fabsf(c.x - a.x), fabsf(c.z - a.z));
    float mx = fmaxf(ab, fmaxf(bc, ca));
    if (mx <= 4.0f || depth > 16) { LvTri(lm, a, b, c); return; }
    if (mx == ab) { V3 m = vmul(vadd(a, b), 0.5f); LvConform(lm, a, m, c, depth + 1); LvConform(lm, m, b, c, depth + 1); }
    else if (mx == bc) { V3 m = vmul(vadd(b, c), 0.5f); LvConform(lm, a, b, m, depth + 1); LvConform(lm, a, m, c, depth + 1); }
    else { V3 m = vmul(vadd(c, a), 0.5f); LvConform(lm, a, b, m, depth + 1); LvConform(lm, m, b, c, depth + 1); }
}

static int BuildLevel(void *world, V3 c, float R, Il2CppObject *ownerTr, int *boxesOut) {
    void *a[] = { &c, &R };
    Il2CppArray *cols = (Il2CppArray *)Invoke(mOverlapSphere, NULL, a);
    LevelMesh lm = { [NSMutableData data], [NSMutableData data] };
    static const int faces[6][4] = { {0, 2, 3, 1}, {4, 5, 7, 6}, {0, 1, 5, 4}, {2, 6, 7, 3}, {0, 4, 6, 2}, {1, 3, 7, 5} };
    int boxes = 0;
    for (uint32_t i = 0; cols && i < il2cpp_array_length(cols); i++) {
        Il2CppObject *col = ArrayItems(cols)[i];
        if (RetBool(Invoke(mIsTrigger, col, NULL))) continue;
        if (il2cpp_object_get_class(col) != kBox) continue;  // як у мосту: бокси (і читабельні меші, яких тут немає)
        Il2CppObject *t = Invoke(mGetTransform, col, NULL);
        if (TrIsChildOf(t, ownerTr)) continue;
        Il2CppObject *rb = Invoke(mColRb, col, NULL);
        if (rb && !RetBool(Invoke(mRbGetKin, rb, NULL))) continue;
        V3 center = RetV3(Invoke(mBoxCenter, col, NULL)), size = RetV3(Invoke(mBoxSize, col, NULL));
        M4 l2w = RetM4(Invoke(mL2W, t, NULL));
        // Бокс навколо сусіда — це об'єм (кімната, зона), а не те, на чому стоять.
        M4 w2l = MInvAffine(l2w);
        V3 in = vsub(M4Point(w2l, c), center);
        if (fabsf(in.x) < size.x / 2 && fabsf(in.y) < size.y / 2 && fabsf(in.z) < size.z / 2) continue;
        V3 k[8];
        for (int j = 0; j < 8; j++) {
            V3 s = v3(((j & 1) * 2 - 1) * size.x / 2, ((j & 2) - 1) * size.y / 2, (((j >> 1) & 2) - 1) * size.z / 2);
            k[j] = M4Point(l2w, vadd(center, s));
        }
        BOOL inward = M4Det3(l2w) < 0;
        for (int f = 0; f < 6; f++) {
            int f0 = faces[f][0], f1 = faces[f][1], f2 = faces[f][2], f3 = faces[f][3];
            if (inward) { int t1 = f1; f1 = f3; f3 = t1; }
            LvConform(&lm, k[f0], k[f1], k[f2], 0);
            LvConform(&lm, k[f0], k[f2], k[f3], 0);
        }
        boxes++;
    }
    int nt = (int)(lm.tris.length / sizeof(uint32_t) / 3);
    if (nt > 0) {
        NSMutableData *mats = [NSMutableData dataWithLength:nt];
        int nv = (int)(lm.pts.length / sizeof(float) / 3);
        if (nm_world_add_mesh(world, lm.pts.bytes, nv, lm.tris.bytes, nt, mats.bytes) < 0) NSLog(@"[DRPanel] add_mesh: %@", NMError());
    }
    if (boxesOut) *boxesOut = boxes;
    return nt;
}

#pragma mark - Delirium init (файли GTA IV)

static void *gBaseBuild = NULL;
static NSString *gDeliriumError = nil;

static NSString *DeliriumDataDir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"DRPanel-Delirium"];
}

static NSString *XexKeyFile(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/delirium/xex.key"];
}

static NSString *GameExeIn(NSString *dir) {
    for (NSString *n in @[@"GTAIV.exe", @"default.xex"]) {
        NSString *p = [dir stringByAppendingPathComponent:n];
        if ([NSFileManager.defaultManager fileExistsAtPath:p]) return p;
    }
    return nil;
}

static BOOL NeedsXexKey(NSString *exe) {
    if (![exe.lastPathComponent isEqualToString:@"default.xex"]) return NO;
    if ([NSFileManager.defaultManager fileExistsAtPath:XexKeyFile()]) return NO;
    NSFileHandle *h = [NSFileHandle fileHandleForReadingAtPath:exe];
    NSData *head = [h readDataOfLength:4];
    [h closeFile];
    return head.length == 4 && memcmp(head.bytes, "XEX2", 4) == 0;
}

// Як у Delirium-ios (Game.cs FetchKeyThenLaunch): ключ, що відкриває default.xex, береться один раз з джерел Xenia.
static void FetchXexKey(void (^done)(NSString *error)) {
    NSURL *u = [NSURL URLWithString:@"https://raw.githubusercontent.com/xenia-project/xenia/95a5c3ee250f80c3b9d139658649d9ffb6db3eec/src/xenia/cpu/xex_module.cc"];
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        NSString *err = nil;
        NSString *src = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSRange at = src ? [src rangeOfString:@"xe_xex2_retail_key[16] = {"] : NSMakeRange(NSNotFound, 0);
        if (at.location == NSNotFound) err = e ? e.localizedDescription : @"ключа немає на сторінці";
        else {
            NSString *rest = [src substringFromIndex:NSMaxRange(at)];
            NSString *body = [rest substringToIndex:[rest rangeOfString:@"}"].location];
            NSMutableData *key = [NSMutableData data];
            for (NSString *part in [body componentsSeparatedByString:@","]) {
                NSString *s = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (s.length == 0) continue;
                unsigned v = 0;
                [[NSScanner scannerWithString:s] scanHexInt:&v];
                uint8_t b = (uint8_t)v;
                [key appendBytes:&b length:1];
            }
            if (key.length != 16) err = @"ключ не прочитався";
            else {
                [NSFileManager.defaultManager createDirectoryAtPath:XexKeyFile().stringByDeletingLastPathComponent
                                        withIntermediateDirectories:YES attributes:nil error:nil];
                [key writeToFile:XexKeyFile() atomically:YES];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(err); });
    }] resume];
}

// Запуск бібліотеки з файлів у DeliriumDataDir(): GTAIV.exe / default.xex + character.xrt, build.txt, taskparams.txt.
static BOOL StartDelirium(void) {
    if (gBaseBuild) return YES;
    NSString *dir = DeliriumDataDir();
    NSString *exe = GameExeIn(dir);
    NSString *xrt = [dir stringByAppendingPathComponent:@"character.xrt"];
    NSString *build = [dir stringByAppendingPathComponent:@"build.txt"];
    NSString *tasks = [dir stringByAppendingPathComponent:@"taskparams.txt"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (!exe) { gDeliriumError = @"Немає GTAIV.exe чи default.xex"; return NO; }
    if (![fm fileExistsAtPath:xrt]) { gDeliriumError = @"Немає character.xrt"; return NO; }
    if (![fm fileExistsAtPath:build]) { gDeliriumError = @"Немає build.txt"; return NO; }
    nm_crash_report(dir.fileSystemRepresentation);
    if (nm_unlock(exe.fileSystemRepresentation) < 0) { gDeliriumError = [@"unlock: " stringByAppendingString:NMError()]; return NO; }
    if (nm_init(xrt.fileSystemRepresentation) < 0) { gDeliriumError = [@"init: " stringByAppendingString:NMError()]; return NO; }
    if ([fm fileExistsAtPath:tasks] && nm_load_task_params(tasks.fileSystemRepresentation) < 0)
        NSLog(@"[DRPanel] taskparams: %@", NMError());
    gBaseBuild = nm_build_load(build.fileSystemRepresentation);
    if (!gBaseBuild) { gDeliriumError = [@"build: " stringByAppendingString:NMError()]; return NO; }
    gDeliriumError = nil;
    return YES;
}

// Копіює потрібні файли з вибраної папки (або з окремих вибраних файлів) у DeliriumDataDir().
static NSString *ImportGTAFiles(NSArray<NSURL *> *urls) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *dst = DeliriumDataDir();
    [fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:nil];
    NSArray *wanted = @[@"GTAIV.exe", @"default.xex", @"character.xrt", @"build.txt", @"taskparams.txt"];
    NSMutableArray *got = [NSMutableArray array];
    for (NSURL *u in urls) {
        BOOL scoped = [u startAccessingSecurityScopedResource];
        BOOL isDir = NO;
        [fm fileExistsAtPath:u.path isDirectory:&isDir];
        NSArray<NSURL *> *items = isDir ? [fm contentsOfDirectoryAtURL:u includingPropertiesForKeys:nil options:0 error:nil] : @[u];
        for (NSURL *f in items) {
            NSString *match = nil;
            for (NSString *w in wanted) if ([f.lastPathComponent caseInsensitiveCompare:w] == NSOrderedSame) match = w;
            if (!match) continue;
            NSString *to = [dst stringByAppendingPathComponent:match];
            [fm removeItemAtPath:to error:nil];
            NSError *e = nil;
            if ([fm copyItemAtURL:f toURL:[NSURL fileURLWithPath:to] error:&e]) [got addObject:match];
            else NSLog(@"[DRPanel] copy %@: %@", match, e);
        }
        if (scoped) [u stopAccessingSecurityScopedResource];
    }
    return [got componentsJoinedByString:@", "];
}

#pragma mark - Doll

typedef struct {
    BOOL active;
    Il2CppObject *neighbor, *ownerTr;
    int n, hipsIndex;
    Il2CppObject **bones;
    void *build, *agent, *rig, *world;
    float *pose;
    V3 pinPos; Q4 pinRot;
    NSMutableArray<NSValue *> *pausedAnimators, *frozenBodies, *walkers;
    float clock;
} Doll;

static Doll gDoll;
static CADisplayLink *gLink;

static void ReleaseDoll(BOOL alive) {
    if (!gDoll.active) return;
    if (alive) {
        for (NSValue *v in gDoll.pausedAnimators) SetEnabled(v.pointerValue, true);
        for (NSValue *v in gDoll.frozenBodies) { bool k = false; void *a[] = { &k }; Invoke(mRbSetKin, v.pointerValue, a); }
        V3 at = TrPos(gDoll.ownerTr);
        for (NSValue *v in gDoll.walkers) {
            void *wa[] = { &at };
            Invoke(mNavWarp, v.pointerValue, wa);
            bool on = true; void *a[] = { &on };
            Invoke(mNavSetUpdPos, v.pointerValue, a);
            Invoke(mNavSetUpdRot, v.pointerValue, a);
        }
        bool keepFrozen = optFreeze;  // «Заморозити сусіда» з панелі лишається в силі
        void *a[] = { &keepFrozen };
        Invoke(mDisableNeighborAI, gDoll.neighbor, a);
    }
    if (gDoll.rig) nm_rig_destroy(gDoll.rig);
    if (gDoll.agent) nm_agent_destroy(gDoll.agent);
    if (gDoll.build) nm_build_destroy(gDoll.build);
    if (gDoll.world) nm_world_destroy(gDoll.world);
    free(gDoll.bones); free(gDoll.pose);
    FreeKept();
    gDoll = (Doll){0};
    [gLink invalidate];
    gLink = nil;
}

// Сусід ще в сцені (новий рівень / меню знищують його).
static BOOL DollAlive(void) {
    if (!UAlive(gDoll.neighbor) || !UAlive(gDoll.ownerTr)) return NO;
    for (int b = 0; b < gDoll.n; b++) if (!UAlive(gDoll.bones[b])) return NO;
    return YES;
}

static void PoseDoll(void) {
    TrSetPosRot(gDoll.ownerTr, gDoll.pinPos, gDoll.pinRot);
    int hips = nm_rig_pose(gDoll.rig, gDoll.agent, gDoll.pose);
    if (hips < 0) return;
    TrSetRot(gDoll.bones[0], UnQ(gDoll.pose));
    for (int b = 1; b < gDoll.n; b++) TrSetLocalRot(gDoll.bones[b], UnQ(gDoll.pose + b * 4));
    TrSetPos(gDoll.bones[hips], UnP(gDoll.pose + gDoll.n * 4));
}

// Встати: корінь сусіда туди, де лежить тіло, обличчям куди треба; гра отримує його назад.
static void GetUpDoll(void) {
    float head[3] = {0};
    int up = 0;
    nm_agent_get_lying(gDoll.agent, head, &up);
    V3 facing = vmul(UnP(head), up ? -1 : 1);
    facing.y = 0;
    if (vlen(facing) < 1e-3f) facing = v3(0, 0, 1);
    facing = vnorm(facing);
    V3 hp = TrPos(gDoll.bones[0]);
    V3 root = v3(hp.x, GroundUnder(hp, gDoll.ownerTr, gDoll.pinPos.y), hp.z);
    float yaw = atan2f(facing.x, facing.z);
    Q4 rot = qaxis(v3(0, 1, 0), yaw);
    TrSetPosRot(gDoll.ownerTr, root, rot);
    ReleaseDoll(YES);
}

static NSString *StartDoll(Il2CppObject *neighbor, V3 pushDir) {
    if (gDoll.active) return @"вже лежить";
    if (!InitRagdollAPI()) return @"Unity API не знайдено";
    if (!StartDelirium()) return gDeliriumError ?: @"Delirium не запустилась";

    FreeKept();
    Keep(neighbor);
    Il2CppObject *ownerTr = Keep(Invoke(mGetTransform, neighbor, NULL));
    Il2CppArray *smrs = ComponentsInChildren(neighbor, kSMR);
    if (!smrs || il2cpp_array_length(smrs) == 0) return @"немає скіна";
    Il2CppObject *smr = ArrayItems(smrs)[0];
    Il2CppArray *smrBones = (Il2CppArray *)Invoke(mSmrBones, smr, NULL);
    Il2CppObject *mesh = Invoke(mSmrMesh, smr, NULL);
    Il2CppArray *poses = mesh ? (Il2CppArray *)Invoke(mBindposes, mesh, NULL) : NULL;
    if (!smrBones || !poses) return @"немає bind pose";
    uint32_t nb = il2cpp_array_length(smrBones), np = il2cpp_array_length(poses);
    M4 *poseData = (M4 *)ArrayItems(poses);
    M4 smrL2W = RetM4(Invoke(mL2W, Invoke(mGetTransform, smr, NULL), NULL));

    Il2CppObject *hips = NULL;
    for (uint32_t i = 0; i < nb; i++) if (BipedPart(Name(ArrayItems(smrBones)[i])) == 0) { hips = ArrayItems(smrBones)[i]; break; }
    if (!hips) return @"немає BipSpine";
    Il2CppArray *tr = ComponentsInChildren(hips, kTransform);
    int n = tr ? (int)il2cpp_array_length(tr) : 0;
    if (n < 10) return @"замало кісток";

    Il2CppObject **bones = calloc(n, sizeof(void *));
    memcpy(bones, ArrayItems(tr), n * sizeof(void *));
    for (int b = 0; b < n; b++) Keep(bones[b]);
    int *parents = calloc(n, sizeof(int)), *parts = calloc(n, sizeof(int));
    M4 *bind = calloc(n, sizeof(M4));
    for (int b = 0; b < n; b++) {
        Il2CppObject *par = Invoke(mTrParent, bones[b], NULL);
        parents[b] = -1;
        for (int q = 0; q < b; q++) if (bones[q] == par) { parents[b] = q; break; }
        parts[b] = BipedPart(Name(bones[b]));
        int found = -1;
        for (uint32_t i = 0; i < nb && i < np; i++) if (ArrayItems(smrBones)[i] == bones[b]) { found = (int)i; break; }
        if (found >= 0) bind[b] = MMul(smrL2W, MInvAffine(poseData[found]));
        else if (parents[b] >= 0) {
            M4 rel = MMul(RetM4(Invoke(mTrW2L, bones[parents[b]], NULL)), RetM4(Invoke(mL2W, bones[b], NULL)));
            bind[b] = MMul(bind[parents[b]], rel);
        } else bind[b] = RetM4(Invoke(mL2W, bones[b], NULL));
    }

    // Розмір, у якому його малюють зараз, і стегна там, де вони зараз (Bind() у мосту).
    V3 *at = calloc(n, sizeof(V3));
    Q4 *rot = calloc(n, sizeof(Q4));
    float now = 0, then = 0;
    for (int b = 1; b < n; b++) if (parents[b] >= 0) {
        now += vlen(vsub(TrPos(bones[b]), TrPos(bones[parents[b]])));
        then += vlen(vsub(M4Pos(bind[b]), M4Pos(bind[parents[b]])));
    }
    float grow = then > 1e-4f ? now / then : 1;
    V3 hipNow = TrPos(bones[0]), hipBind = M4Pos(bind[0]);
    for (int b = 0; b < n; b++) {
        at[b] = vadd(hipNow, vmul(vsub(M4Pos(bind[b]), hipBind), grow));
        rot[b] = QFromM4(bind[b]);
    }

    // У bind pose сусіда коліна зігнуті на ~38°: Delirium хоче майже прямі. Випрямляємо гомілку (і все під нею)
    // навколо коліна до 5°.
    int calves[2][3] = { {1, 2, 3}, {4, 5, 6} };
    for (int leg = 0; leg < 2; leg++) {
        int T = -1, K = -1, F = -1;
        for (int b = 0; b < n; b++) {
            if (parts[b] == calves[leg][0] && T < 0) T = b;
            if (parts[b] == calves[leg][1] && K < 0) K = b;
            if (parts[b] == calves[leg][2] && F < 0) F = b;
        }
        if (T < 0 || K < 0 || F < 0) continue;
        V3 upper = vsub(at[K], at[T]), lower = vsub(at[F], at[K]);
        float ang = acosf(fmaxf(-1, fminf(1, vdot(vnorm(upper), vnorm(lower)))));
        float straighten = ang - 5.0f * (float)M_PI / 180.0f;
        if (straighten <= 0) continue;
        Q4 R = qaxis(vcross(lower, upper), straighten);
        V3 pivot = at[K];
        for (int b = K; b < n; b++) {
            BOOL under = (b == K);
            for (int p = parents[b]; !under && p >= 0; p = parents[p]) if (p == K) under = YES;
            if (!under) continue;
            at[b] = vadd(pivot, qrot(R, vsub(at[b], pivot)));
            rot[b] = qmul(R, rot[b]);
        }
    }

    float *rest = calloc(n * 7, sizeof(float)), *places = calloc(n * 3, sizeof(float));
    float feet = 1e9;
    for (int b = 0; b < n; b++) {
        NmP(at[b], rest + b * 7); NmQ(rot[b], rest + b * 7 + 3);
        NmP(at[b], places + b * 3);
        feet = fminf(feet, at[b].y);
    }
    float fit[63] = {0};
    NSString *err = nil;
    void *build = NULL, *world = NULL, *agent = NULL, *rig = NULL;
    if (nm_rig_joints(n, parents, places, parts, fit) < 0) err = [@"rig_joints: " stringByAppendingString:NMError()];
    if (!err && !(build = nm_build_fit_sized(gBaseBuild, fit, NM_SIZE_REAL))) err = [@"fit: " stringByAppendingString:NMError()];
    float scale = build ? nm_build_get_scale(build) : 1;
    int tris = 0, boxes = 0;
    float ground = feet;
    if (!err) {
        ground = GroundUnder(hipNow, ownerTr, feet);
        world = nm_world_create();
        nm_world_set_scale(world, scale);
        tris = BuildLevel(world, hipNow, 20.0f, ownerTr, &boxes);
        if (tris == 0) nm_world_add_floor(world, hipNow.x, hipNow.z, ground, 100.0f * scale);
        float p[3]; NmP(v3(hipNow.x, feet, hipNow.z), p);
        if (!(agent = nm_agent_create(build, p, 0, (float)arc4random_uniform(1000) / 1000.0f))) err = [@"agent: " stringByAppendingString:NMError()];
    }
    if (!err && !(rig = nm_rig_create(agent, n, parents, rest, parts))) err = [@"rig: " stringByAppendingString:NMError()];
    if (!err) {
        // Починає з пози, в якій його зараз малює анімація.
        float *frames = calloc(n * 7, sizeof(float));
        for (int b = 0; b < n; b++) { NmP(TrPos(bones[b]), frames + b * 7); NmQ(TrRot(bones[b]), frames + b * 7 + 3); }
        nm_rig_take(rig, agent, frames, NULL, 0);
        free(frames);
    }
    free(parents); free(parts); free(bind); free(at); free(rot); free(rest); free(places);
    if (err) {
        if (rig) nm_rig_destroy(rig);
        if (agent) nm_agent_destroy(agent);
        if (build) nm_build_destroy(build);
        if (world) nm_world_destroy(world);
        free(bones);
        FreeKept();
        return err;
    }

    gDoll = (Doll){0};
    gDoll.active = YES;
    gDoll.neighbor = neighbor; gDoll.ownerTr = ownerTr;
    gDoll.n = n; gDoll.bones = bones;
    gDoll.build = build; gDoll.agent = agent; gDoll.rig = rig; gDoll.world = world;
    gDoll.pose = calloc(n * 4 + 3, sizeof(float));
    gDoll.pausedAnimators = [NSMutableArray array];
    gDoll.frozenBodies = [NSMutableArray array];
    gDoll.walkers = [NSMutableArray array];

    // Його швидкість (NavMeshAgent), щоб не зупинявся як укопаний.
    Il2CppArray *navs = kNavAgent ? ComponentsInChildren(neighbor, kNavAgent) : NULL;
    for (uint32_t i = 0; navs && i < il2cpp_array_length(navs); i++) {
        Il2CppObject *nav = ArrayItems(navs)[i];
        if (i == 0) { float v[3]; NmP(RetV3(Invoke(mNavVel, nav, NULL)), v); nm_agent_add_velocity(agent, v); }
        if (RetBool(Invoke(mNavGetUpdPos, nav, NULL))) {
            bool off = false; void *a[] = { &off };
            Invoke(mNavSetUpdPos, nav, a);
            Invoke(mNavSetUpdRot, nav, a);
            [gDoll.walkers addObject:[NSValue valueWithPointer:Keep(nav)]];
        }
    }
    // Гра більше не рухає його, поки він у Delirium.
    Il2CppArray *anims = ComponentsInChildren(neighbor, kAnimator);
    for (uint32_t i = 0; anims && i < il2cpp_array_length(anims); i++) {
        Il2CppObject *an = ArrayItems(anims)[i];
        if (RetBool(Invoke(mBhGetEnabled, an, NULL))) { SetEnabled(an, false); [gDoll.pausedAnimators addObject:[NSValue valueWithPointer:Keep(an)]]; }
    }
    Il2CppArray *rbs = ComponentsInChildren(neighbor, kRigidbody);
    for (uint32_t i = 0; rbs && i < il2cpp_array_length(rbs); i++) {
        Il2CppObject *rb = ArrayItems(rbs)[i];
        if (!RetBool(Invoke(mRbGetKin, rb, NULL))) { bool k = true; void *a[] = { &k }; Invoke(mRbSetKin, rb, a); [gDoll.frozenBodies addObject:[NSValue valueWithPointer:Keep(rb)]]; }
    }
    bool dis = true; void *da[] = { &dis };
    Invoke(mDisableNeighborAI, neighbor, da);
    gDoll.pinPos = TrPos(ownerTr);
    gDoll.pinRot = TrRot(ownerTr);

    // Як ragdollKey у мосту: тримає рівновагу (bodyBalance) і отримує поштовх 60 Н·с на висоті грудей.
    nm_msg_begin(agent, "bodyBalance");
    nm_msg_set_bool(agent, "start", 1);
    nm_msg_send(agent, world);
    V3 dir = vnorm(v3(pushDir.x, 0, pushDir.z));
    float pAt[3], imp[3];
    NmP(vadd(hipNow, v3(0, 0.35f * scale, 0)), pAt);
    NmP(vmul(dir, 60.0f), imp);
    nm_agent_apply_push(agent, pAt, imp);

    NSLog(@"[DRPanel] ragdoll: %d bones, scale %.2f, %d boxes -> %d triangles, ground %.2f", n, scale, boxes, tris, ground);
    return nil;
}

// Щокадру (CADisplayLink): кроки Delirium по 1/60 с (не більше 4 за кадр), поза на кістки, підйом.
static void StepDoll(CFTimeInterval dt) {
    if (!gDoll.active) return;
    if (!DollAlive()) { ReleaseDoll(NO); return; }
    gDoll.clock = fminf(gDoll.clock + (float)dt, 4.0f / 60.0f);
    for (; gDoll.clock >= 1.0f / 60.0f; gDoll.clock -= 1.0f / 60.0f) {
        void *agents[1] = { gDoll.agent };
        nm_world_step_agents(gDoll.world, agents, 1, 1.0f / 60.0f, 0);
    }
    PoseDoll();
    if (nm_agent_should_get_up(gDoll.agent, 2.0f) == 1) GetUpDoll();
}
