// UnityDumper.m  (v2 - fuller dump)
// Runtime IL2CPP dumper for iOS with a glass-style overlay UI.
// Output (in <App>/Documents):
//   <BundleID>_dump.cs      class / interface / field / property / event / method + RVA + token
//   <BundleID>_bodies.txt   native (ARM64) bytes of every method, keyed by RVA
//
// Use only on apps you own or are permitted to analyse.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <dlfcn.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <signal.h>
#import <setjmp.h>

// ---- config ----
#define UD_DUMP_BODIES 1          // write <bid>_bodies.txt
#define UD_BODY_MAX    0x2000     // max native bytes saved per method

#pragma mark - IL2CPP API (resolved at runtime)

#define API(ret, name, ...) static ret (*name)(__VA_ARGS__)

// required
API(void *,       il2cpp_domain_get, void);
API(void *,       il2cpp_thread_attach, void *domain);
API(void **,      il2cpp_domain_get_assemblies, void *domain, size_t *size);
API(void *,       il2cpp_assembly_get_image, void *assembly);
API(const char *, il2cpp_image_get_name, void *image);
API(size_t,       il2cpp_image_get_class_count, void *image);
API(void *,       il2cpp_image_get_class, void *image, size_t index);
API(const char *, il2cpp_class_get_name, void *klass);
API(const char *, il2cpp_class_get_namespace, void *klass);
API(void *,       il2cpp_class_get_parent, void *klass);
API(void *,       il2cpp_class_get_type, void *klass);
API(void *,       il2cpp_class_get_methods, void *klass, void **iter);
API(void *,       il2cpp_class_get_fields, void *klass, void **iter);
API(uint32_t,     il2cpp_class_get_flags, void *klass);
API(bool,         il2cpp_class_is_valuetype, void *klass);
API(bool,         il2cpp_class_is_enum, void *klass);
API(const char *, il2cpp_method_get_name, void *method);
API(uint32_t,     il2cpp_method_get_param_count, void *method);
API(const char *, il2cpp_method_get_param_name, void *method, uint32_t idx);
API(void *,       il2cpp_method_get_param, void *method, uint32_t idx);
API(void *,       il2cpp_method_get_return_type, void *method);
API(uint32_t,     il2cpp_method_get_flags, void *method, uint32_t *iflags);
API(const char *, il2cpp_field_get_name, void *field);
API(void *,       il2cpp_field_get_type, void *field);
API(size_t,       il2cpp_field_get_offset, void *field);
API(int,          il2cpp_field_get_flags, void *field);
API(char *,       il2cpp_type_get_name, void *type);
API(int,          il2cpp_type_get_type, void *type);

// optional (older/newer Unity versions may not export all of them)
API(void,         il2cpp_free, void *ptr);
API(void,         il2cpp_thread_detach, void *thread);
API(void *,       il2cpp_class_get_properties, void *klass, void **iter);
API(const char *, il2cpp_property_get_name, void *prop);
API(void *,       il2cpp_property_get_get_method, void *prop);
API(void *,       il2cpp_property_get_set_method, void *prop);
API(void *,       il2cpp_class_get_events, void *klass, void **iter);
API(const char *, il2cpp_event_get_name, void *evt);
API(void *,       il2cpp_event_get_add_method, void *evt);
API(void *,       il2cpp_class_get_interfaces, void *klass, void **iter);
API(void *,       il2cpp_class_get_declaring_type, void *klass);
API(void *,       il2cpp_class_from_type, void *type);
API(void *,       il2cpp_class_enum_basetype, void *klass);
API(void,         il2cpp_field_static_get_value, void *field, void *value);
API(uint32_t,     il2cpp_method_get_token, void *method);
API(uint32_t,     il2cpp_class_get_type_token, void *klass);
API(int32_t,      il2cpp_class_instance_size, void *klass);
API(bool,         il2cpp_method_is_generic, void *method);
API(int32_t,      il2cpp_string_length, void *str);
API(uint16_t *,   il2cpp_string_chars, void *str);

static uintptr_t gBase = 0;

static BOOL UDResolve(void) {
#define R(n) do { n = (__typeof__(n))dlsym(RTLD_DEFAULT, #n); if (!n) return NO; } while (0)
#define O(n) n = (__typeof__(n))dlsym(RTLD_DEFAULT, #n)
    R(il2cpp_domain_get); R(il2cpp_thread_attach); R(il2cpp_domain_get_assemblies);
    R(il2cpp_assembly_get_image); R(il2cpp_image_get_name); R(il2cpp_image_get_class_count);
    R(il2cpp_image_get_class); R(il2cpp_class_get_name); R(il2cpp_class_get_namespace);
    R(il2cpp_class_get_parent); R(il2cpp_class_get_type); R(il2cpp_class_get_methods);
    R(il2cpp_class_get_fields); R(il2cpp_class_get_flags); R(il2cpp_class_is_valuetype);
    R(il2cpp_class_is_enum); R(il2cpp_method_get_name); R(il2cpp_method_get_param_count);
    R(il2cpp_method_get_param_name); R(il2cpp_method_get_param); R(il2cpp_method_get_return_type);
    R(il2cpp_method_get_flags); R(il2cpp_field_get_name); R(il2cpp_field_get_type);
    R(il2cpp_field_get_offset); R(il2cpp_field_get_flags); R(il2cpp_type_get_name);
    R(il2cpp_type_get_type);

    O(il2cpp_free); O(il2cpp_thread_detach);
    O(il2cpp_class_get_properties); O(il2cpp_property_get_name);
    O(il2cpp_property_get_get_method); O(il2cpp_property_get_set_method);
    O(il2cpp_class_get_events); O(il2cpp_event_get_name); O(il2cpp_event_get_add_method);
    O(il2cpp_class_get_interfaces); O(il2cpp_class_get_declaring_type);
    O(il2cpp_class_from_type); O(il2cpp_class_enum_basetype);
    O(il2cpp_field_static_get_value); O(il2cpp_method_get_token);
    O(il2cpp_class_get_type_token); O(il2cpp_class_instance_size);
    O(il2cpp_method_is_generic); O(il2cpp_string_length); O(il2cpp_string_chars);
#undef R
#undef O
    Dl_info info;
    if (dladdr((void *)il2cpp_domain_get, &info)) gBase = (uintptr_t)info.dli_fbase;
    return YES;
}

#pragma mark - Crash guard

// skip classes that fault instead of killing the game
static __thread sigjmp_buf *gJmp = NULL;
static struct sigaction gOld[32];

static void UDHandler(int sig, siginfo_t *si, void *ctx) {
    if (gJmp) siglongjmp(*gJmp, 1);
    struct sigaction *o = &gOld[sig];
    if ((o->sa_flags & SA_SIGINFO) && o->sa_sigaction) { o->sa_sigaction(sig, si, ctx); return; }
    if (o->sa_handler && o->sa_handler != SIG_DFL && o->sa_handler != SIG_IGN) { o->sa_handler(sig); return; }
    signal(sig, SIG_DFL);
    raise(sig);
}

static const int kGuardSigs[] = { SIGSEGV, SIGBUS, SIGABRT };

static void UDInstallGuard(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = UDHandler;
    sa.sa_flags = SA_SIGINFO | SA_NODEFER;
    sigemptyset(&sa.sa_mask);
    for (size_t i = 0; i < sizeof(kGuardSigs) / sizeof(int); i++)
        sigaction(kGuardSigs[i], &sa, &gOld[kGuardSigs[i]]);
}

static void UDRemoveGuard(void) {
    for (size_t i = 0; i < sizeof(kGuardSigs) / sizeof(int); i++)
        sigaction(kGuardSigs[i], &gOld[kGuardSigs[i]], NULL);
}

typedef void (*UDFn)(void *k, void *ctx);

static BOOL UDGuard(UDFn fn, void *k, void *ctx) {
    sigjmp_buf jb;
    if (sigsetjmp(jb, 1) == 0) {
        gJmp = &jb;
        fn(k, ctx);
        gJmp = NULL;
        return YES;
    }
    gJmp = NULL;
    return NO;
}

#pragma mark - Method pointer table (used to estimate body sizes)

static uintptr_t *gPtrs = NULL;
static size_t gPtrN = 0, gPtrCap = 0;

static void UDAddPtr(uintptr_t p) {
    if (gPtrN == gPtrCap) {
        gPtrCap = gPtrCap ? gPtrCap * 2 : 65536;
        gPtrs = (uintptr_t *)realloc(gPtrs, gPtrCap * sizeof(uintptr_t));
    }
    gPtrs[gPtrN++] = p;
}

static int UDCmp(const void *a, const void *b) {
    uintptr_t x = *(const uintptr_t *)a, y = *(const uintptr_t *)b;
    return x < y ? -1 : (x > y);
}

static void UDCollectClass(void *k, void *ctx) {
    void *it = NULL, *m;
    while ((m = il2cpp_class_get_methods(k, &it))) {
        void *p = *(void **)m;                    // MethodInfo->methodPointer
        if (p && (uintptr_t)p > gBase) UDAddPtr((uintptr_t)p);
    }
}

static void UDFinishPtrs(void) {
    if (!gPtrN) return;
    qsort(gPtrs, gPtrN, sizeof(uintptr_t), UDCmp);
    size_t w = 1;
    for (size_t i = 1; i < gPtrN; i++) if (gPtrs[i] != gPtrs[w - 1]) gPtrs[w++] = gPtrs[i];
    gPtrN = w;
}

// size = distance to the next known method start (capped)
static size_t UDBodySize(uintptr_t p) {
    size_t lo = 0, hi = gPtrN;
    while (lo < hi) { size_t mid = (lo + hi) / 2; if (gPtrs[mid] <= p) lo = mid + 1; else hi = mid; }
    size_t sz = (lo < gPtrN) ? (size_t)(gPtrs[lo] - p) : UD_BODY_MAX;
    return sz > UD_BODY_MAX ? UD_BODY_MAX : sz;
}

// page-wise safe read: returns bytes actually read, never faults
static size_t UDReadSafe(uintptr_t addr, uint8_t *buf, size_t n) {
    size_t got = 0;
    while (got < n) {
        size_t chunk = 0x1000 - ((addr + got) & 0xFFF);
        if (chunk > n - got) chunk = n - got;
        vm_size_t out = 0;
        if (vm_read_overwrite(mach_task_self(), (vm_address_t)(addr + got), chunk,
                              (vm_address_t)(buf + got), &out) != KERN_SUCCESS) break;
        got += chunk;
    }
    return got;
}

static void UDHexDump(FILE *b, const uint8_t *d, size_t n) {
    static const char H[] = "0123456789abcdef";
    for (size_t i = 0; i < n; i += 32) {
        size_t e = (i + 32 < n) ? i + 32 : n;
        fprintf(b, "  %04zx: ", i);
        for (size_t j = i; j < e; j++) { fputc(H[d[j] >> 4], b); fputc(H[d[j] & 15], b); }
        fputc('\n', b);
    }
}

#pragma mark - Dumper helpers (pure C so longjmp is safe)

static void UDTypeC(void *type, char *out, size_t n) {
    if (!type) { snprintf(out, n, "?"); return; }
    char *s = il2cpp_type_get_name(type);
    snprintf(out, n, "%s", s ? s : "?");
    if (s && il2cpp_free) il2cpp_free(s);
}

static void UDClassFullName(void *k, char *out, size_t n) {
    UDTypeC(il2cpp_class_get_type(k), out, n);
}

static const char *UDAccess(uint32_t f) {
    switch (f & 7) {
        case 1: return "private ";
        case 2: return "private protected ";
        case 3: return "internal ";
        case 4: return "protected ";
        case 5: return "protected internal ";
        case 6: return "public ";
        default: return "";
    }
}

static long UDRva(void *m) {
    if (!m) return -1;
    void *p = *(void **)m;
    return (p && (uintptr_t)p > gBase) ? (long)((uintptr_t)p - gBase) : -1;
}

// value of a const / enum literal field
static BOOL UDFieldConst(void *f, void *type, char *out, size_t n) {
    if (!il2cpp_field_static_get_value || !type) return NO;
    int tc = il2cpp_type_get_type(type);
    if ((tc == 0x11 || tc == 0x12) && il2cpp_class_from_type && il2cpp_class_enum_basetype) {
        void *kc = il2cpp_class_from_type(type);
        if (kc && il2cpp_class_is_enum(kc)) {
            void *bt = il2cpp_class_enum_basetype(kc);
            if (bt) tc = il2cpp_type_get_type(bt);
        }
    }
    uint8_t v[16]; memset(v, 0, sizeof(v));
    il2cpp_field_static_get_value(f, v);
    switch (tc) {
        case 2:  snprintf(out, n, "%s", v[0] ? "true" : "false"); return YES;
        case 3:  { uint16_t x; memcpy(&x, v, 2); snprintf(out, n, "%u", x); return YES; }
        case 4:  { int8_t x; memcpy(&x, v, 1); snprintf(out, n, "%d", x); return YES; }
        case 5:  snprintf(out, n, "%u", v[0]); return YES;
        case 6:  { int16_t x; memcpy(&x, v, 2); snprintf(out, n, "%d", x); return YES; }
        case 7:  { uint16_t x; memcpy(&x, v, 2); snprintf(out, n, "%u", x); return YES; }
        case 8:  { int32_t x; memcpy(&x, v, 4); snprintf(out, n, "%d", x); return YES; }
        case 9:  { uint32_t x; memcpy(&x, v, 4); snprintf(out, n, "%u", x); return YES; }
        case 10: { int64_t x; memcpy(&x, v, 8); snprintf(out, n, "%lld", (long long)x); return YES; }
        case 11: { uint64_t x; memcpy(&x, v, 8); snprintf(out, n, "%llu", (unsigned long long)x); return YES; }
        case 12: { float x; memcpy(&x, v, 4); snprintf(out, n, "%g", x); return YES; }
        case 13: { double x; memcpy(&x, v, 8); snprintf(out, n, "%g", x); return YES; }
        case 14: {
            void *s; memcpy(&s, v, sizeof(s));
            if (!s) { snprintf(out, n, "null"); return YES; }
            if (!il2cpp_string_chars || !il2cpp_string_length) return NO;
            int32_t len = il2cpp_string_length(s);
            uint16_t *ch = il2cpp_string_chars(s);
            if (!ch || len < 0) return NO;
            size_t w = 0;
            if (w < n - 1) out[w++] = '"';
            for (int32_t i = 0; i < len && i < 128 && w + 8 < n; i++) {
                uint16_t c = ch[i];
                if (c == '"' || c == '\\') { out[w++] = '\\'; out[w++] = (char)c; }
                else if (c == '\n') { out[w++] = '\\'; out[w++] = 'n'; }
                else if (c >= 32 && c < 127) out[w++] = (char)c;
                else w += (size_t)snprintf(out + w, n - w, "\\u%04x", c);
            }
            if (len > 128) w += (size_t)snprintf(out + w, n - w, "...");
            if (w < n - 1) out[w++] = '"';
            out[w] = 0;
            return YES;
        }
        default: return NO;
    }
}

#pragma mark - Class dump

typedef struct {
    FILE *o;      // dump.cs buffer
    FILE *b;      // bodies buffer (may be NULL)
    size_t nf, nm, np, ne, nb;
} UDCtx;

static void UDDumpMethodBody(UDCtx *c, const char *cname, const char *mname, void *m) {
    if (!c->b) return;
    void *p = *(void **)m;
    if (!p || (uintptr_t)p <= gBase) return;
    size_t sz = UDBodySize((uintptr_t)p);
    if (!sz) return;
    uint8_t buf[UD_BODY_MAX];
    size_t got = UDReadSafe((uintptr_t)p, buf, sz);
    if (!got) return;
    fprintf(c->b, "// %s::%s  RVA: 0x%lx  Size: 0x%zx%s\n", cname, mname ? mname : "?",
            (unsigned long)((uintptr_t)p - gBase), got, got < sz ? " (truncated)" : "");
    UDHexDump(c->b, buf, got);
    fputc('\n', c->b);
    c->nb++;
}

static void UDDumpClass(void *k, void *vctx) {
    UDCtx *c = (UDCtx *)vctx;
    FILE *o = c->o;
    char t[512], pbuf[2048], rbuf[512], cname[512], tmp[512], cv[512];
    const char *ns = il2cpp_class_get_namespace(k);
    const char *name = il2cpp_class_get_name(k);
    uint32_t cf = il2cpp_class_get_flags(k);
    bool isEnum = il2cpp_class_is_enum(k);
    bool isValue = il2cpp_class_is_valuetype(k);
    bool isIface = (cf & 0x20) != 0;
    UDClassFullName(k, cname, sizeof(cname));

    fprintf(o, "// Namespace: %s\n", (ns && *ns) ? ns : "");
    if (il2cpp_class_get_declaring_type) {
        void *dt = il2cpp_class_get_declaring_type(k);
        if (dt) {
            UDClassFullName(dt, tmp, sizeof(tmp));
            fprintf(o, "// Declaring type: %s\n", tmp);
        }
    }
    fprintf(o, "// Full name: %s", cname);
    if (il2cpp_class_get_type_token) fprintf(o, " | Token: 0x%x", il2cpp_class_get_type_token(k));
    if (il2cpp_class_instance_size && !isEnum && !isIface)
        fprintf(o, " | Size: 0x%x", (unsigned)il2cpp_class_instance_size(k));
    fprintf(o, "\n");

    unsigned vb = cf & 7;
    const char *vis = (vb == 1 || vb == 2) ? "public " : (vb == 3 || vb == 0) ? "internal " :
                      (vb == 4) ? "private " : "internal ";
    const char *kind = isEnum ? "enum " : isIface ? "interface " : isValue ? "struct " : "class ";
    const char *mod = (!isEnum && !isValue && !isIface)
        ? (((cf & 0x80) && (cf & 0x100)) ? "static " : (cf & 0x80) ? "abstract " : (cf & 0x100) ? "sealed " : "")
        : "";
    fprintf(o, "%s%s%s%s", vis, mod, kind, name ? name : "?");

    bool first = true;
    void *parent = (!isEnum && !isValue && !isIface) ? il2cpp_class_get_parent(k) : NULL;
    if (parent) {
        const char *pn = il2cpp_class_get_name(parent);
        if (pn && strcmp(pn, "Object") != 0) {
            UDClassFullName(parent, tmp, sizeof(tmp));
            fprintf(o, " : %s", tmp); first = false;
        }
    }
    if (il2cpp_class_get_interfaces) {
        void *ii = NULL, *ik;
        while ((ik = il2cpp_class_get_interfaces(k, &ii))) {
            UDClassFullName(ik, tmp, sizeof(tmp));
            fprintf(o, "%s%s", first ? " : " : ", ", tmp); first = false;
        }
    }
    fprintf(o, "\n{\n");

    // ---- fields ----
    void *it = NULL, *f;
    bool hdr = false;
    while ((f = il2cpp_class_get_fields(k, &it))) {
        if (!hdr) { fprintf(o, "\t// Fields\n"); hdr = true; }
        int ff = il2cpp_field_get_flags(f);
        void *ft = il2cpp_field_get_type(f);
        UDTypeC(ft, t, sizeof(t));
        const char *fn = il2cpp_field_get_name(f);
        bool literal = (ff & 0x40) != 0, isStatic = (ff & 0x10) != 0;
        if (isEnum && literal) {
            if (UDFieldConst(f, ft, cv, sizeof(cv))) fprintf(o, "\t%s = %s,\n", fn ? fn : "?", cv);
            else fprintf(o, "\t%s,\n", fn ? fn : "?");
        } else {
            fprintf(o, "\t%s%s%s %s", UDAccess((uint32_t)ff),
                    literal ? "const " : (isStatic ? "static " : ""), t, fn ? fn : "?");
            if (literal && UDFieldConst(f, ft, cv, sizeof(cv))) fprintf(o, " = %s", cv);
            if (!literal) fprintf(o, "; // 0x%zx%s\n", (size_t)il2cpp_field_get_offset(f), isStatic ? " (static)" : "");
            else fprintf(o, ";\n");
        }
        c->nf++;
    }

    // ---- properties ----
    if (il2cpp_class_get_properties && il2cpp_property_get_name) {
        it = NULL; hdr = false;
        void *pr;
        while ((pr = il2cpp_class_get_properties(k, &it))) {
            if (!hdr) { fprintf(o, "\n\t// Properties\n"); hdr = true; }
            void *g = il2cpp_property_get_get_method ? il2cpp_property_get_get_method(pr) : NULL;
            void *s = il2cpp_property_get_set_method ? il2cpp_property_get_set_method(pr) : NULL;
            void *ref = g ? g : s;
            uint32_t iflags = 0, mf = ref ? il2cpp_method_get_flags(ref, &iflags) : 0;
            if (g) UDTypeC(il2cpp_method_get_return_type(g), t, sizeof(t));
            else if (s && il2cpp_method_get_param_count(s) > 0) UDTypeC(il2cpp_method_get_param(s, 0), t, sizeof(t));
            else snprintf(t, sizeof(t), "?");
            const char *pn = il2cpp_property_get_name(pr);
            fprintf(o, "\t%s%s%s %s { %s%s}", UDAccess(mf), (mf & 0x10) ? "static " : "", t,
                    pn ? pn : "?", g ? "get; " : "", s ? "set; " : "");
            if (g) fprintf(o, " // get RVA: 0x%lx", UDRva(g));
            if (s) fprintf(o, "%s set RVA: 0x%lx", g ? "," : " //", UDRva(s));
            fprintf(o, "\n");
            c->np++;
        }
    }

    // ---- events ----
    if (il2cpp_class_get_events && il2cpp_event_get_name) {
        it = NULL; hdr = false;
        void *ev;
        while ((ev = il2cpp_class_get_events(k, &it))) {
            if (!hdr) { fprintf(o, "\n\t// Events\n"); hdr = true; }
            void *am = il2cpp_event_get_add_method ? il2cpp_event_get_add_method(ev) : NULL;
            uint32_t iflags = 0, mf = am ? il2cpp_method_get_flags(am, &iflags) : 0;
            if (am && il2cpp_method_get_param_count(am) > 0) UDTypeC(il2cpp_method_get_param(am, 0), t, sizeof(t));
            else snprintf(t, sizeof(t), "?");
            const char *en = il2cpp_event_get_name(ev);
            fprintf(o, "\t%s%sevent %s %s; // add RVA: 0x%lx\n", UDAccess(mf), (mf & 0x10) ? "static " : "",
                    t, en ? en : "?", UDRva(am));
            c->ne++;
        }
    }

    // ---- methods ----
    it = NULL; hdr = false;
    void *m;
    while ((m = il2cpp_class_get_methods(k, &it))) {
        if (!hdr) { fprintf(o, "\n\t// Methods\n"); hdr = true; }
        uint32_t iflags = 0;
        uint32_t mf = il2cpp_method_get_flags(m, &iflags);
        const char *mn = il2cpp_method_get_name(m);
        void *ptr = *(void **)m;
        if (ptr && (uintptr_t)ptr > gBase) {
            fprintf(o, "\t// RVA: 0x%lx Size: 0x%zx", (unsigned long)((uintptr_t)ptr - gBase), UDBodySize((uintptr_t)ptr));
        } else fprintf(o, "\t// RVA: -1");
        if (il2cpp_method_get_token) fprintf(o, " Token: 0x%x", il2cpp_method_get_token(m));
        if (il2cpp_method_is_generic && il2cpp_method_is_generic(m)) fprintf(o, " [generic]");
        fprintf(o, "\n");

        size_t pl = 0;
        pbuf[0] = 0;
        uint32_t pc = il2cpp_method_get_param_count(m);
        for (uint32_t p = 0; p < pc && pl < sizeof(pbuf) - 1; p++) {
            UDTypeC(il2cpp_method_get_param(m, p), t, sizeof(t));
            const char *pn = il2cpp_method_get_param_name(m, p);
            int w = snprintf(pbuf + pl, sizeof(pbuf) - pl, "%s%s %s", p ? ", " : "", t, pn ? pn : "arg");
            if (w < 0) break;
            pl += (size_t)w;
            if (pl >= sizeof(pbuf)) pl = sizeof(pbuf) - 1;
        }
        UDTypeC(il2cpp_method_get_return_type(m), rbuf, sizeof(rbuf));
        const char *vm = (mf & 0x400) ? "abstract "
                       : ((mf & 0x40) && !(mf & 0x20)) ? ((mf & 0x100) ? "virtual " : "override ")
                       : ((mf & 0x40) && (mf & 0x20) && !(mf & 0x100)) ? "sealed override " : "";
        fprintf(o, "\t%s%s%s%s %s(%s) { }\n\n", UDAccess(mf),
                (mf & 0x10) ? "static " : "", vm, rbuf, mn ? mn : "?", pbuf);
        c->nm++;
        UDDumpMethodBody(c, cname, mn, m);
    }
    fprintf(o, "}\n\n");
}

static void UDDumpClassFn(void *k, void *ctx) { UDDumpClass(k, ctx); }

// Dump one class into memory buffers; commit to files only if it didn't fault.
static BOOL UDGuardedDump(FILE *out, FILE *bout, void *k, size_t *nf, size_t *nm, size_t *np, size_t *ne, size_t *nb) {
    char *buf = NULL, *bbuf = NULL; size_t len = 0, blen = 0;
    FILE *o = open_memstream(&buf, &len);
    if (!o) return NO;
    FILE *b = bout ? open_memstream(&bbuf, &blen) : NULL;
    UDCtx c; memset(&c, 0, sizeof(c));
    c.o = o; c.b = b;
    if (UDGuard(UDDumpClassFn, k, &c)) {
        fclose(o); if (b) fclose(b);
        if (buf) { fwrite(buf, 1, len, out); free(buf); }
        if (bbuf) { fwrite(bbuf, 1, blen, bout); free(bbuf); }
        *nf += c.nf; *nm += c.nm; *np += c.np; *ne += c.ne; *nb += c.nb;
        return YES;
    }
    return NO;   // faulted: drop partial output (buffers intentionally leaked; fclose may be unsafe)
}

typedef void (^UDProgress)(float p, NSString *msg);
typedef void (^UDLog)(NSString *line);

static NSArray<NSString *> *UDRunDump(UDProgress progress, UDLog logf, NSString **err) {
    if (!UDResolve()) { *err = @"ไม่พบ il2cpp API (เกมนี้อาจไม่ใช่ IL2CPP หรือยังไม่โหลด)"; return nil; }

    void *domain = il2cpp_domain_get();
    if (!domain) { *err = @"il2cpp domain ยังไม่พร้อม"; return nil; }
    void *thread = il2cpp_thread_attach(domain);

    size_t asmCount = 0;
    void **assemblies = il2cpp_domain_get_assemblies(domain, &asmCount);
    if (!assemblies || !asmCount) {
        if (thread && il2cpp_thread_detach) il2cpp_thread_detach(thread);
        *err = @"ไม่พบ assembly"; return nil;
    }

    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"unity";
    NSString *path = [docs stringByAppendingPathComponent:[bid stringByAppendingString:@"_dump.cs"]];
    NSString *bpath = [docs stringByAppendingPathComponent:[bid stringByAppendingString:@"_bodies.txt"]];
    FILE *fp = fopen(path.fileSystemRepresentation, "w");
    if (!fp) {
        if (thread && il2cpp_thread_detach) il2cpp_thread_detach(thread);
        *err = @"สร้างไฟล์ไม่ได้"; return nil;
    }
    FILE *bp = NULL;
#if UD_DUMP_BODIES
    bp = fopen(bpath.fileSystemRepresentation, "w");
#endif

    size_t totalClasses = 0;
    for (size_t i = 0; i < asmCount; i++)
        totalClasses += il2cpp_image_get_class_count(il2cpp_assembly_get_image(assemblies[i]));
    if (!totalClasses) totalClasses = 1;

    UDInstallGuard();

    // ---- pass 1: collect every method pointer so we can size each body ----
    gPtrN = 0;
    logf(@"▸ Scanning methods…");
    size_t scanned = 0;
    for (size_t a = 0; a < asmCount; a++) {
        void *image = il2cpp_assembly_get_image(assemblies[a]);
        size_t cc = il2cpp_image_get_class_count(image);
        for (size_t c = 0; c < cc; c++) {
            @autoreleasepool {
                void *k = il2cpp_image_get_class(image, c);
                if (k) UDGuard(UDCollectClass, k, NULL);
            }
            scanned++;
            if ((scanned & 255) == 0)
                progress(0.2f * scanned / totalClasses,
                         [NSString stringWithFormat:@"Scanning %zu / %zu", scanned, totalClasses]);
        }
    }
    UDFinishPtrs();
    logf([NSString stringWithFormat:@"✓ %zu unique method pointers", gPtrN]);

    // ---- pass 2: full dump ----
    fprintf(fp, "// Unity IL2CPP dump\n// App: %s\n// Base: 0x%lx\n// Assemblies: %zu\n\n",
            bid.UTF8String, (unsigned long)gBase, asmCount);
    if (bp) fprintf(bp, "// Native method bytes (ARM64, little-endian)\n// App: %s\n// Base: 0x%lx\n// Load in Ghidra/IDA at base and jump to RVA to disassemble.\n\n",
                    bid.UTF8String, (unsigned long)gBase);

    size_t done = 0, totalMethods = 0, totalFields = 0, totalProps = 0, totalEvents = 0, totalBodies = 0, skipped = 0;
    for (size_t a = 0; a < asmCount; a++) {
        void *image = il2cpp_assembly_get_image(assemblies[a]);
        const char *imgName = il2cpp_image_get_name(image);
        size_t cc = il2cpp_image_get_class_count(image);
        fprintf(fp, "// ===== Image %zu: %s (%zu classes) =====\n\n", a, imgName ? imgName : "?", cc);
        logf([NSString stringWithFormat:@"▸ %s  (%zu)", imgName ? imgName : "?", cc]);

        for (size_t c = 0; c < cc; c++) {
            @autoreleasepool {
                void *k = il2cpp_image_get_class(image, c);
                if (k) {
                    if (!UDGuardedDump(fp, bp, k, &totalFields, &totalMethods, &totalProps, &totalEvents, &totalBodies)) {
                        const char *nm = il2cpp_class_get_name(k);
                        fprintf(fp, "// [skipped: crashed] %s\n\n", nm ? nm : "?");
                        skipped++;
                    }
                }
            }
            done++;
            if ((done & 31) == 0) { fflush(fp); if (bp) fflush(bp); }
            if ((done & 63) == 0 || done == totalClasses)
                progress(0.2f + 0.8f * (float)done / (float)totalClasses,
                         [NSString stringWithFormat:@"Dumping %zu / %zu classes", done, totalClasses]);
        }
    }
    UDRemoveGuard();
    fclose(fp);
    if (bp) fclose(bp);
    free(gPtrs); gPtrs = NULL; gPtrN = gPtrCap = 0;
    if (thread && il2cpp_thread_detach) il2cpp_thread_detach(thread);

    progress(1.0f, @"เสร็จสิ้น ✓");
    logf([NSString stringWithFormat:@"✓ %zu classes · %zu fields · %zu props · %zu events · %zu methods",
          done, totalFields, totalProps, totalEvents, totalMethods]);
    if (bp) logf([NSString stringWithFormat:@"✓ %zu method bodies", totalBodies]);
    if (skipped) logf([NSString stringWithFormat:@"⚠︎ ข้าม %zu class ที่พัง", skipped]);
    logf([NSString stringWithFormat:@"💾 %@", path.lastPathComponent]);
    if (bp) logf([NSString stringWithFormat:@"💾 %@", bpath.lastPathComponent]);
    return bp ? @[path, bpath] : @[path];
}

#pragma mark - UI components

@interface UDGradButton : UIButton @end
@implementation UDGradButton
+ (Class)layerClass { return CAGradientLayer.class; }
- (void)setGradient:(NSArray<UIColor *> *)cols {
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    NSMutableArray *cg = [NSMutableArray array];
    for (UIColor *c in cols) [cg addObject:(id)c.CGColor];
    g.colors = cg;
    g.startPoint = CGPointMake(0, 0);
    g.endPoint = CGPointMake(1, 1);
}
@end

@interface UDWindow : UIWindow @end
@implementation UDWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

static UIColor *UDHex(uint32_t h) {
    return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0
                            blue:(h & 255) / 255.0 alpha:1];
}

@interface UDController : UIViewController
@property (nonatomic, strong) UDGradButton *fab, *dumpBtn, *shareBtn;
@property (nonatomic, strong) UIVisualEffectView *panel;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UIProgressView *bar;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, copy) NSArray<NSString *> *outPaths;
@end

@implementation UDController

- (void)viewDidLoad {
    [super viewDidLoad];
    CGSize s = UIScreen.mainScreen.bounds.size;
    CGFloat pw = MIN(340, s.width - 32), ph = 400;

    // Panel (glass)
    self.panel = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    self.panel.frame = CGRectMake((s.width - pw) / 2, (s.height - ph) / 2, pw, ph);
    self.panel.layer.cornerRadius = 26;
    self.panel.layer.cornerCurve = kCACornerCurveContinuous;
    self.panel.clipsToBounds = YES;
    self.panel.layer.borderWidth = 1;
    self.panel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    self.panel.alpha = 0; self.panel.hidden = YES;
    [self.view addSubview:self.panel];
    UIView *c = self.panel.contentView;
    c.backgroundColor = [UIColor colorWithRed:0.05 green:0.04 blue:0.12 alpha:0.55];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 18, pw - 70, 28)];
    title.text = @"Unity Dumper";
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    [c addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20, 46, pw - 40, 18)];
    sub.text = @"IL2CPP runtime dump · dump.cs + bodies";
    sub.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    sub.textColor = [UIColor colorWithWhite:1 alpha:0.5];
    [c addSubview:sub];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(pw - 52, 14, 36, 36);
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.45];
    [close addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [c addSubview:close];

    self.status = [[UILabel alloc] initWithFrame:CGRectMake(20, 84, pw - 40, 20)];
    self.status.text = @"พร้อม Dump";
    self.status.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.status.textColor = UDHex(0x8be9fd);
    [c addSubview:self.status];

    self.bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.bar.frame = CGRectMake(20, 112, pw - 40, 6);
    self.bar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.12];
    self.bar.progressTintColor = UDHex(0xa78bfa);
    self.bar.layer.cornerRadius = 3; self.bar.clipsToBounds = YES;
    [c addSubview:self.bar];

    self.logView = [[UITextView alloc] initWithFrame:CGRectMake(16, 132, pw - 32, 170)];
    self.logView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.logView.layer.cornerRadius = 14;
    self.logView.editable = NO;
    self.logView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.logView.textColor = [UIColor colorWithWhite:1 alpha:0.78];
    self.logView.textContainerInset = UIEdgeInsetsMake(10, 8, 10, 8);
    self.logView.text = @"// รอคำสั่ง...\n";
    [c addSubview:self.logView];

    CGFloat bw = (pw - 52) / 2;
    self.dumpBtn = [self makeButton:@"Dump" icon:@"arrow.down.doc.fill"
                             colors:@[UDHex(0x7c3aed), UDHex(0x06b6d4)]
                              frame:CGRectMake(20, 320, bw, 52) action:@selector(doDump)];
    self.shareBtn = [self makeButton:@"Share" icon:@"square.and.arrow.up"
                              colors:@[UDHex(0x334155), UDHex(0x475569)]
                               frame:CGRectMake(32 + bw, 320, bw, 52) action:@selector(doShare)];
    self.shareBtn.enabled = NO; self.shareBtn.alpha = 0.45;
    [c addSubview:self.dumpBtn]; [c addSubview:self.shareBtn];

    // Floating button
    self.fab = [[UDGradButton alloc] initWithFrame:CGRectMake(s.width - 76, 140, 56, 56)];
    [self.fab setGradient:@[UDHex(0x7c3aed), UDHex(0x06b6d4)]];
    self.fab.layer.cornerRadius = 28;
    self.fab.layer.shadowColor = UDHex(0x7c3aed).CGColor;
    self.fab.layer.shadowOpacity = 0.55; self.fab.layer.shadowRadius = 14;
    self.fab.layer.shadowOffset = CGSizeMake(0, 6);
    [self.fab setImage:[UIImage systemImageNamed:@"cube.transparent.fill"] forState:UIControlStateNormal];
    self.fab.tintColor = UIColor.whiteColor;
    [self.fab addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];
    [self.fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [self.view addSubview:self.fab];
}

- (UDGradButton *)makeButton:(NSString *)t icon:(NSString *)icon colors:(NSArray *)cols frame:(CGRect)f action:(SEL)a {
    UDGradButton *b = [[UDGradButton alloc] initWithFrame:f];
    [b setGradient:cols];
    b.layer.cornerRadius = 16; b.layer.cornerCurve = kCACornerCurveContinuous;
    b.clipsToBounds = YES;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:1 alpha:0.5] forState:UIControlStateDisabled];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [b setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    b.tintColor = UIColor.whiteColor;
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.view];
    self.fab.center = CGPointMake(self.fab.center.x + t.x, self.fab.center.y + t.y);
    [g setTranslation:CGPointZero inView:self.view];
    if (g.state == UIGestureRecognizerStateEnded) {
        CGSize s = self.view.bounds.size;
        CGFloat x = self.fab.center.x < s.width / 2 ? 44 : s.width - 44;
        CGFloat y = MAX(70, MIN(s.height - 70, self.fab.center.y));
        [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0.5
                            options:0 animations:^{ self.fab.center = CGPointMake(x, y); } completion:nil];
    }
}

- (void)togglePanel {
    BOOL show = self.panel.hidden;
    if (show) { self.panel.hidden = NO; self.panel.transform = CGAffineTransformMakeScale(0.9, 0.9); }
    [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.4 options:0 animations:^{
        self.panel.alpha = show ? 1 : 0;
        self.panel.transform = show ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.92, 0.92);
    } completion:^(BOOL f) { if (!show) self.panel.hidden = YES; }];
}

- (void)appendLog:(NSString *)line {
    self.logView.text = [self.logView.text stringByAppendingFormat:@"%@\n", line];
    [self.logView scrollRangeToVisible:NSMakeRange(self.logView.text.length, 0)];
}

- (void)doDump {
    self.dumpBtn.enabled = NO; self.dumpBtn.alpha = 0.5;
    self.logView.text = @"";
    self.bar.progress = 0;
    [UIImpactFeedbackGenerator.new impactOccurred];
    __weak typeof(self) w = self;
    NSThread *th = [[NSThread alloc] initWithBlock:^{
        NSString *err = nil;
        NSArray<NSString *> *paths = UDRunDump(^(float p, NSString *m) {
            dispatch_async(dispatch_get_main_queue(), ^{ w.bar.progress = p; w.status.text = m; });
        }, ^(NSString *l) {
            dispatch_async(dispatch_get_main_queue(), ^{ [w appendLog:l]; });
        }, &err);
        dispatch_async(dispatch_get_main_queue(), ^{
            w.dumpBtn.enabled = YES; w.dumpBtn.alpha = 1;
            if (paths) {
                w.outPaths = paths;
                w.shareBtn.enabled = YES; w.shareBtn.alpha = 1;
                [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
            } else {
                w.status.text = @"ผิดพลาด";
                [w appendLog:[@"✗ " stringByAppendingString:err ?: @"unknown"]];
                [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeError];
            }
        });
    }];
    th.stackSize = 16 * 1024 * 1024;   // IL2CPP class setup can recurse deeply
    th.name = @"UnityDumper";
    [th start];
}

- (void)doShare {
    if (!self.outPaths.count) return;
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *p in self.outPaths) [items addObject:[NSURL fileURLWithPath:p]];
    UIActivityViewController *vc = [[UIActivityViewController alloc]
        initWithActivityItems:items applicationActivities:nil];
    vc.popoverPresentationController.sourceView = self.shareBtn;
    [self presentViewController:vc animated:YES completion:nil];
}
@end

#pragma mark - Entry

static UDWindow *gWindow;

static void UDShowUI(void) {
    if (gWindow) return;
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)s; break;
        }
    }
    if (!scene) return;
    gWindow = [[UDWindow alloc] initWithWindowScene:scene];
    gWindow.windowLevel = UIWindowLevelAlert + 100;
    gWindow.backgroundColor = UIColor.clearColor;
    gWindow.rootViewController = [UDController new];
    gWindow.hidden = NO;
}

__attribute__((constructor))
static void UDInit(void) {
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ UDShowUI(); });
    }];
}
