#define O_RDONLY 0
#define O_WRONLY 1
extern int open(const char *pathname, int flags, ...);
extern int read(int fd, void *buf, unsigned int count);
extern int write(int fd, const void *buf, unsigned int count);
extern int close(int fd);
extern int __android_log_print(int prio, const char *tag, const char *fmt, ...);
extern int __system_property_set(const char *name, const char *value);
extern void *mixer_open(unsigned int card);
extern void mixer_close(void *mixer);
extern void *mixer_get_ctl_by_name(void *mixer, const char *name);
extern int mixer_ctl_get_value(void *ctl, unsigned int id);

#define LOGI(...) __android_log_print(4, "odin_extspkr", __VA_ARGS__)

static void *g_mixer = 0;
static void *g_ctl_lineout = 0;

static int lineout_is_on(void) {
    if (!g_ctl_lineout) {
        if (!g_mixer) g_mixer = mixer_open(0);
        if (g_mixer) g_ctl_lineout = mixer_get_ctl_by_name(g_mixer, "LINE_OUT");
    }
    if (!g_ctl_lineout) return 0;
    return (mixer_ctl_get_value(g_ctl_lineout, 0) > 0) ? 1 : 0;
}

static int read_pa_gpio(void) {
    char c = '0';
    int fd = open("/sys/class/gpio/gpio132/value", O_RDONLY);
    if (fd < 0) return 0;
    read(fd, &c, 1);
    close(fd);
    return (c == '1') ? 1 : 0;
}

static void write_pa_gpio(int on) {
    int fd = open("/sys/class/gpio/gpio132/value", O_WRONLY);
    if (fd >= 0) {
        write(fd, on ? "1" : "0", 1);
        close(fd);
    }
    __system_property_set("audio.dirac.pa", on ? "1" : "0");
}

void *extspk_init(void *adev) { (void)adev; LOGI("init ok"); return (void *)0x1; }
void extspk_deinit(void *extn) { (void)extn; if (g_mixer) { mixer_close(g_mixer); g_mixer = 0; g_ctl_lineout = 0; } }
void extspk_update(void *extn) {
    (void)extn;
    int lo = lineout_is_on();
    int pa = read_pa_gpio();
    if (!lo && pa) {
        write_pa_gpio(0);
        LOGI("PA OFF (LINE_OUT=0)");
    }
}
void extspk_set_mode(void *extn, int mode) { (void)extn; (void)mode; }
void extspk_set_voice_vol(void *extn, float vol) { (void)extn; (void)vol; }
