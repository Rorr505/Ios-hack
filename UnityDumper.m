// UnityDumper.m
// Runtime IL2CPP dumper for iOS with a glass-style overlay UI.
// Output: <App>/Documents/<BundleID>_dump.cs  (class / field / method + RVA)
//
// Use only on apps you own or are permitted to analyse.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <signal.h>
#import <setjmp.h>

#pragma mark - IL2CPP API (resolved at runtime)

#define API(ret, name, ...) static ret (*name)(__VA_ARGS__)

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
API(void,         il2cpp_free, void *ptr);
API(void,         il2cpp_thread_detach, void *thread);

static uintptr_t gBase = 0;

static BOOL UDResolve(void) {
#define R(n) do { n = (__typeof__(n))dlsym(RTLD_DEFAULT, #n); if (!n) return NO; } while (0)
    R(il2cpp_domain_get); R(il2cpp_thread_attach); R(il2cpp_domain_get_assemblies);
    R(il2cpp_assembly_get_image); R(il2cpp_image_get_name); R(il2cpp_image_get_class_count);
    R(il2cpp_image_get_class); R(il2cpp_class_get_name); R(il2cpp_class_get_namespace);
    R(il2cpp_class_get_parent); R(il2cpp_class_get_methods); R(il2cpp_class_get_fields);
    R(il2cpp_class_get_flags); R(il2cpp_class_is_valuetype); R(il2cpp_class_is_enum);
    R(il2cpp_method_get_name); R(il2cpp_method_get_param_count); R(il2cpp_method_get_param_name);
    R(il2cpp_method_get_param); R(il2cpp_method_get_return_type); R(il2cpp_method_get_flags);
    R(il2cpp_field_get_name); R(il2cpp_field_get_type); R(il2cpp_field_get_offset);
    R(il2cpp_field_get_flags); R(il2cpp_type_get_name);
#undef R
    il2cpp_free = (__typeof__(il2cpp_free))dlsym(RTLD_DEFAULT, "il2cpp_free");
    il2cpp_thread_detach = (__typeof__(il2cpp_thread_detach))dlsym(RTLD_DEFAULT, "il2cpp_thread_detach");
    Dl_info info;
    if (dladdr((void *)il2cpp_domain_get, &info)) gBase = (uintptr_t)info.dli_fbase;
    return YES;
}

#pragma mark - Dumper

// ---- crash guard (skip classes that fault instead of killing the game) ----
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

// ---- helpers (pure C so longjmp is safe) ----
static void UDTypeC(void *type, char *out, size_t n) {
    if (!type) { snprintf(out, n, "?"); return; }
    char *s = il2cpp_type_get_name(type);
    snprintf(out, n, "%s", s ? s : "?");
    if (s && il2cpp_free) il2cpp_free(s);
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

static void UDDumpClass(FILE *o, void *k, size_t *nf, size_t *nm) {
    char t[512], pbuf[2048], rbuf[512];
    const char *ns = il2cpp_class_get_namespace(k);
    const char *name = il2cpp_class_get_name(k);
    uint32_t cf = il2cpp_class_get_flags(k);
    bool isEnum = il2cpp_class_is_enum(k);
    bool isValue = il2cpp_class_is_valuetype(k);
    bool isIface = (cf & 0x20) != 0;

    fprintf(o, "// Namespace: %s\n", (ns && *ns) ? ns : "");
    const char *vis = ((cf & 7) == 1 || (cf & 7) == 2) ? "public " : "internal ";
    const char *kind = isEnum ? "enum " : isIface ? "interface " : isValue ? "struct " : "class ";
    const char *mod = (!isEnum && !isValue && !isIface)
        ? (((cf & 0x80) && (cf & 0x100)) ? "static " : (cf & 0x80) ? "abstract " : (cf & 0x100) ? "sealed " : "")
        : "";
    fprintf(o, "%s%s%s%s", vis, mod, kind, name ? name : "?");
    void *parent = (!isEnum && !isValue) ? il2cpp_class_get_parent(k) : NULL;
    if (parent) {
        const char *pn = il2cpp_class_get_name(parent);
        if (pn && strcmp(pn, "Object") != 0) fprintf(o, " : %s", pn);
    }
    fprintf(o, "\n{\n");

    void *it = NULL, *f;
    bool hdr = false;
    while ((f = il2cpp_class_get_fields(k, &it))) {
        if (!hdr) { fprintf(o, "\t// Fields\n"); hdr = true; }
        int ff = il2cpp_field_get_flags(f);
        UDTypeC(il2cpp_field_get_type(f), t, sizeof(t));
        const char *fn = il2cpp_field_get_name(f);
        fprintf(o, "\t%s%s%s %s; // 0x%zx\n", UDAccess((uint32_t)ff),
                (ff & 0x10) ? "static " : "", t, fn ? fn : "?",
                (size_t)il2cpp_field_get_offset(f));
        (*nf)++;
    }

    it = NULL; hdr = false;
    void *m;
    while ((m = il2cpp_class_get_methods(k, &it))) {
        if (!hdr) { fprintf(o, "\n\t// Methods\n"); hdr = true; }
        uint32_t iflags = 0;
        uint32_t mf = il2cpp_method_get_flags(m, &iflags);
        void *ptr = *(void **)m;   // MethodInfo->methodPointer
        if (ptr && (uintptr_t)ptr > gBase) fprintf(o, "\t// RVA: 0x%lx\n", (unsigned long)((uintptr_t)ptr - gBase));
        else                               fprintf(o, "\t// RVA: -1\n");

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
        const char *mn = il2cpp_method_get_name(m);
        fprintf(o, "\t%s%s%s%s %s(%s) { }\n\n", UDAccess(mf),
                (mf & 0x10) ? "static " : "",
                (mf & 0x400) ? "abstract " : ((mf & 0x40) && !(mf & 0x20)) ? "virtual " : "",
                rbuf, mn ? mn : "?", pbuf);
        (*nm)++;
    }
    fprintf(o, "}\n\n");
}

// Dump one class into a memory buffer; commit to file only if it didn't fault.
static BOOL UDGuardedDump(FILE *out, void *k, size_t *nf, size_t *nm) {
    sigjmp_buf jb;
    char *buf = NULL; size_t len = 0;
    FILE *o = open_memstream(&buf, &len);
    if (!o) return NO;
    size_t f = 0, m = 0;
    if (sigsetjmp(jb, 1) == 0) {
        gJmp = &jb;
        UDDumpClass(o, k, &f, &m);
        gJmp = NULL;
        fclose(o);
        if (buf) { fwrite(buf, 1, len, out); free(buf); }
        *nf += f; *nm += m;
        return YES;
    }
    gJmp = NULL;   // faulted: drop partial output
    return NO;
}

typedef void (^UDProgress)(float p, NSString *msg);
typedef void (^UDLog)(NSString *line);

static NSString *UDRunDump(UDProgress progress, UDLog logf, NSString **err) {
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
    FILE *fp = fopen(path.fileSystemRepresentation, "w");
    if (!fp) {
        if (thread && il2cpp_thread_detach) il2cpp_thread_detach(thread);
        *err = @"สร้างไฟล์ไม่ได้"; return nil;
    }

    size_t totalClasses = 0, totalMethods = 0, totalFields = 0, skipped = 0;
    for (size_t i = 0; i < asmCount; i++)
        totalClasses += il2cpp_image_get_class_count(il2cpp_assembly_get_image(assemblies[i]));
    if (!totalClasses) totalClasses = 1;

    fprintf(fp, "// Unity IL2CPP dump\n// App: %s\n// Base: 0x%lx\n// Assemblies: %zu\n\n",
            bid.UTF8String, (unsigned long)gBase, asmCount);

    UDInstallGuard();
    size_t done = 0;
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
                    if (!UDGuardedDump(fp, k, &totalFields, &totalMethods)) {
                        const char *nm = il2cpp_class_get_name(k);
                        fprintf(fp, "// [skipped: crashed] %s\n\n", nm ? nm : "?");
                        skipped++;
                    }
                }
            }
            done++;
            if ((done & 31) == 0) fflush(fp);
            if ((done & 63) == 0 || done == totalClasses)
                progress((float)done / (float)totalClasses,
                         [NSString stringWithFormat:@"Dumping %zu / %zu classes", done, totalClasses]);
        }
    }
    UDRemoveGuard();
    fclose(fp);
    if (thread && il2cpp_thread_detach) il2cpp_thread_detach(thread);

    progress(1.0f, @"เสร็จสิ้น ✓");
    logf([NSString stringWithFormat:@"✓ %zu classes · %zu fields · %zu methods", done, totalFields, totalMethods]);
    if (skipped) logf([NSString stringWithFormat:@"⚠︎ ข้าม %zu class ที่พัง", skipped]);
    logf([NSString stringWithFormat:@"💾 %@", path.lastPathComponent]);
    return path;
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
@property (nonatomic, copy) NSString *outPath;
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
    sub.text = @"IL2CPP runtime dump · dump.cs";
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
        NSString *path = UDRunDump(^(float p, NSString *m) {
            dispatch_async(dispatch_get_main_queue(), ^{ w.bar.progress = p; w.status.text = m; });
        }, ^(NSString *l) {
            dispatch_async(dispatch_get_main_queue(), ^{ [w appendLog:l]; });
        }, &err);
        dispatch_async(dispatch_get_main_queue(), ^{
            w.dumpBtn.enabled = YES; w.dumpBtn.alpha = 1;
            if (path) {
                w.outPath = path;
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
    if (!self.outPath) return;
    UIActivityViewController *vc = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:self.outPath]] applicationActivities:nil];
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
