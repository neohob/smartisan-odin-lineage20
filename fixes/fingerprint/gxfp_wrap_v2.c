#include <stdint.h>
#include <stddef.h>

extern void *dlopen(const char *filename, int flag);
extern void *dlsym(void *handle, const char *symbol);
extern void *calloc(size_t nmemb, size_t size);
extern void *memcpy(void *dest, const void *src, size_t n);
extern void *memset(void *s, int c, size_t n);
extern int __android_log_print(int prio, const char *tag, const char *fmt, ...);

#define RTLD_NOW 2
#define ANDROID_LOG_INFO 4

typedef struct hw_module_methods_t {
    int (*open)(const void *module, const char *id, void **device);
} hw_module_methods_t;

typedef struct hw_module_t {
    uint32_t tag;
    uint16_t module_api_version;
    uint16_t hal_api_version;
    const char *id;
    const char *name;
    const char *author;
    hw_module_methods_t *methods;
    void *dso;
    uint64_t reserved[32 - 7];
} hw_module_t;

static void *g_orig_handle = NULL;
static hw_module_t *g_orig_hmi = NULL;
static uint8_t *g_orig_dev = NULL;
static int (*g_orig_get_version)(void *dev, void *out) = NULL;
static int (*g_orig_save_reg)(void *dev, const char *name, int len, int *out_id) = NULL;
static int (*g_orig_get_id_list)(void *dev, uint32_t *ids, uint32_t *count) = NULL;
static int (*g_orig_recognize)(void *dev, int is_fido, uint32_t *id_list, uint32_t id_count,
                               void *out_buf, int *out_len, void *hat) = NULL;

static int noop_zero(void) {
    return 0;
}

/* Safe getVersion: Odin writes >256 bytes into out; use 1024-byte scratch buffer and copy 192 bytes */
static int wrap_getVersion(void *dev, void *out) {
    uint8_t buf[1024];
    memset(buf, 0, sizeof(buf));
    if (!g_orig_get_version) return 0;
    int rc = g_orig_get_version(g_orig_dev ? (void *)g_orig_dev : dev, buf);
    if (out) {
        memcpy(out, buf, 192);
    }
    return rc;
}

/* Mido slot 0x1a8: load_all_fpdata(void *buf)
 * Layout expected by fingerprint.goodix.so (128 bytes):
 *   5 slots * 24 bytes: { int32_t fp_id; uint32_t pad; uint64_t a; uint64_t b; }
 *   offset 0x78 (120): int32_t count;
 */
static int wrap_load_all_fpdata(void *buf) {
    if (!buf) return 0;
    memset(buf, 0, 128);
    if (!g_orig_get_id_list || !g_orig_dev) return 0;

    uint32_t ids[16];
    uint32_t count = 16;
    memset(ids, 0, sizeof(ids));
    int rc = g_orig_get_id_list(g_orig_dev, ids, &count);
    __android_log_print(ANDROID_LOG_INFO, "gxfp_wrap",
        "load_all_fpdata: rc=%d count=%u id0=%u id1=%u", rc, count, ids[0], ids[1]);
    if (rc != 0) {
        return 0;
    }
    if (count > 5) count = 5;
    uint8_t *p = (uint8_t *)buf;
    for (uint32_t i = 0; i < count; i++) {
        uint8_t *slot = p + i * 24;
        *(int32_t *)(slot + 0) = (int32_t)ids[i];
        *(uint64_t *)(slot + 8) = 1;
        *(uint64_t *)(slot + 16) = 1;
    }
    *(uint32_t *)(p + 0x78) = count;
    return 0;
}

/* Mido slot 0x1b0: saveRegistWithId(dev, name, len, int *out_id, uint64_t *a, uint64_t *b) */
static int wrap_saveRegistWithId(void *dev, const char *name, int len, int *out_id,
                                 uint64_t *a, uint64_t *b) {
    (void)dev;
    if (!g_orig_save_reg || !g_orig_dev) return -1;
    int id = 0;
    int rc = g_orig_save_reg(g_orig_dev, name, len, &id);
    if (out_id) *out_id = id;
    if (a) *a = 1;
    if (b) *b = 1;
    return rc;
}

/* Mido slot 0x1b8: set_fpdb_to_ta(char *path, int *ret) */
static int wrap_set_fpdb_to_ta(char *path, int *ret) {
    (void)path;
    if (ret) *ret = 0;
    return 0;
}

/* Wrapped recognize (slot 0xe0): ensure id_list is populated from TA if caller passes 0 or all-zero IDs */
static int wrap_recognize(void *dev, int is_fido, uint32_t *id_list, uint32_t id_count,
                          void *out_buf, int *out_len, void *hat) {
    (void)dev;
    if (!g_orig_recognize || !g_orig_dev) return -1;
    uint32_t local_ids[16];
    uint32_t local_count = 16;
    int has_nonzero = 0;
    if (id_list && id_count > 0) {
        uint32_t n = id_count < 16 ? id_count : 16;
        for (uint32_t i = 0; i < n; i++) {
            if (id_list[i] != 0) { has_nonzero = 1; break; }
        }
    }
    uint32_t orig_c = id_count;
    uint32_t orig_0 = (id_list && id_count > 0) ? id_list[0] : 0;
    if (!has_nonzero) {
        memset(local_ids, 0, sizeof(local_ids));
        if (g_orig_get_id_list &&
            g_orig_get_id_list(g_orig_dev, local_ids, &local_count) == 0 &&
            local_count > 0) {
            id_list = local_ids;
            id_count = local_count;
        }
    }
    int rc = g_orig_recognize(g_orig_dev, is_fido, id_list, id_count, out_buf, out_len, hat);
    uint32_t matched = out_buf ? *(uint32_t *)out_buf : 0;
    __android_log_print(ANDROID_LOG_INFO, "gxfp_wrap",
        "recognize: orig_c=%u orig_0=%u used_c=%u used_0=%u used_1=%u rc=%d matched=%u",
        orig_c, orig_0, id_count,
        (id_list && id_count > 0) ? id_list[0] : 0,
        (id_list && id_count > 1) ? id_list[1] : 0,
        rc, matched);
    return rc;
}

static inline void set_slot(uint8_t *dst, size_t dst_off, void *fn) {
    *(void **)(dst + dst_off) = fn ? fn : (void *)noop_zero;
}

static inline void copy_slot(uint8_t *dst, size_t dst_off, uint8_t *src, size_t src_off) {
    void *fn = *(void **)(src + src_off);
    *(void **)(dst + dst_off) = fn ? fn : (void *)noop_zero;
}

static int wrap_open(const void *module, const char *id, void **device) {
    (void)module;
    if (!g_orig_handle) {
        g_orig_handle = dlopen("/vendor/lib64/hw/gxfingerprint.odin.so", RTLD_NOW);
        if (!g_orig_handle) return -1;
        g_orig_hmi = (hw_module_t *)dlsym(g_orig_handle, "HMI");
        if (!g_orig_hmi || !g_orig_hmi->methods || !g_orig_hmi->methods->open) return -1;
    }

    void *orig_dev_ptr = NULL;
    int rc = g_orig_hmi->methods->open(g_orig_hmi, id, &orig_dev_ptr);
    if (rc != 0 || !orig_dev_ptr) return rc ? rc : -1;

    uint8_t *orig = (uint8_t *)orig_dev_ptr;
    uint8_t *wrap = (uint8_t *)calloc(1, 0x300);
    if (!wrap) return -1;

    g_orig_dev = orig;

    /* Initialize every vtable slot [0x40 .. 0x2f8] to noop_zero so NULL deref is impossible */
    for (size_t off = 0x40; off < 0x300; off += 8) {
        *(void **)(wrap + off) = (void *)noop_zero;
    }

    /* Copy hw_device_t header + identical vtable slots [0x00 .. 0x180] */
    memcpy(wrap, orig, 0x188);
    for (size_t off = 0x40; off < 0x188; off += 8) {
        if (*(void **)(wrap + off) == NULL) {
            *(void **)(wrap + off) = (void *)noop_zero;
        }
    }

    /* Save original pointers we wrap */
    g_orig_get_version = *(int (**)(void *, void *))(orig + 0x148);
    g_orig_save_reg    = *(int (**)(void *, const char *, int, int *))(orig + 0xc8);
    g_orig_get_id_list = *(int (**)(void *, uint32_t *, uint32_t *))(orig + 0xf8);
    g_orig_recognize   = *(int (**)(void *, int, uint32_t *, uint32_t, void *, int *, void *))(orig + 0xe0);

    /* Wrapped getVersion & recognize */
    set_slot(wrap, 0x148, (void *)wrap_getVersion);
    set_slot(wrap, 0xe0,  (void *)wrap_recognize);

    /* Mapped Odin -> Mido vtable slots [0x188 .. 0x2d0] */
    copy_slot(wrap, 0x188, orig, 0x190); /* device_irq_control */
    copy_slot(wrap, 0x190, orig, 0x198); /* device_getMode */
    copy_slot(wrap, 0x198, orig, 0x1a0); /* device_notify */
    copy_slot(wrap, 0x1a0, orig, 0x1a8); /* device_cancel_waitfinger */

    /* Mido MIUI-specific slots bridged cleanly to Odin */
    set_slot(wrap, 0x1a8, (void *)wrap_load_all_fpdata);
    set_slot(wrap, 0x1b0, (void *)wrap_saveRegistWithId);
    set_slot(wrap, 0x1b8, (void *)wrap_set_fpdb_to_ta);

    copy_slot(wrap, 0x1c0, orig, 0x1b0); /* device_clear_waitfinger */
    copy_slot(wrap, 0x1c8, orig, 0x1b8); /* fnCa_ali_invoke_command */
    copy_slot(wrap, 0x1d0, orig, 0x1c0); /* fnCa_SetSessionID */
    copy_slot(wrap, 0x1d8, orig, 0x1c8); /* fnCa_GetSessionID */
    /* 0x1e0 set_user_id -> noop_zero */
    /* 0x1e8 enroll_verify -> noop_zero */
    copy_slot(wrap, 0x1f0, orig, 0x1d0); /* fnCa_Fido_Recognize */
    copy_slot(wrap, 0x1f8, orig, 0x1d8); /* fnCa_GetBitmap */
    copy_slot(wrap, 0x200, orig, 0x1e0); /* fnCa_reg_from_bmp */
    copy_slot(wrap, 0x208, orig, 0x1e8); /* fnCa_reg_save */
    copy_slot(wrap, 0x210, orig, 0x1f0); /* fnCa_verify_bmp */
    copy_slot(wrap, 0x218, orig, 0x1f8); /* fnCa_reg_from_bmp_cancel */
    copy_slot(wrap, 0x220, orig, 0x200); /* fnCa_del_bmp_template */
    copy_slot(wrap, 0x228, orig, 0x218); /* fnCa_get_hardware_info */
    copy_slot(wrap, 0x230, orig, 0x220); /* fnCa_mp_test */
    copy_slot(wrap, 0x238, orig, 0x228); /* fnCa_update_template */
    copy_slot(wrap, 0x240, orig, 0x230); /* fnCa_preprossor_init */
    copy_slot(wrap, 0x248, orig, 0x238); /* fnCa_SetEnrollCnt */
    copy_slot(wrap, 0x250, orig, 0x240); /* fnCa_GetEnrollCnt */
    copy_slot(wrap, 0x258, orig, 0x248); /* device_update_fdtupreg */
    copy_slot(wrap, 0x260, orig, 0x250); /* device_pause_capture */
    copy_slot(wrap, 0x268, orig, 0x260); /* enableFingerScreenUnlock -> device_set_screenoff_mode(1) */
    copy_slot(wrap, 0x270, orig, 0x258); /* disableFingerScreenUnlock -> device_set_screenoff_mode(0) */
    copy_slot(wrap, 0x278, orig, 0x268); /* setRecFlag -> device_set_recognize_flag */
    copy_slot(wrap, 0x280, orig, 0x270); /* device_enable_spiclk */
    copy_slot(wrap, 0x288, orig, 0x278); /* device_disable_spiclk */
    copy_slot(wrap, 0x290, orig, 0x298); /* setSafeClass -> fnCa__SetSafeClass */
    /* 0x298..0x2d0 (setActiveGroup extra, fillAuthTokenHmac, gfCmdM) -> noop_zero */

    *device = wrap;
    return 0;
}

static hw_module_methods_t g_methods = {
    .open = wrap_open,
};

hw_module_t HMI __attribute__((visibility("default"))) = {
    .tag = 0x48574d54, /* HARDWARE_MODULE_TAG */
    .module_api_version = 1,
    .hal_api_version = 0,
    .id = "gxfingerprint",
    .name = "Goodix Fingerprint Wrapper (Odin)",
    .author = "Smartisan Odin Port",
    .methods = &g_methods,
};
