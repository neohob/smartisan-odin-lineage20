#define O_RDONLY 0
#define O_WRONLY 1
extern int open(const char *pathname, int flags, ...);
extern int read(int fd, void *buf, unsigned int count);
extern int write(int fd, const void *buf, unsigned int count);
extern int close(int fd);
extern int usleep(unsigned int usec);
extern int __android_log_print(int prio, const char *tag, const char *fmt, ...);
extern int __system_property_set(const char *name, const char *value);
extern int __system_property_get(const char *name, char *value);
extern void *mixer_open(unsigned int card);
extern void mixer_close(void *mixer);
extern void *mixer_get_ctl_by_name(void *mixer, const char *name);
extern int mixer_ctl_get_value(void *ctl, unsigned int id);

#define LOGI(...) __android_log_print(4, "odin_exthw", __VA_ARGS__)
#define MAX_UC 16

static void *g_mixer = 0;
static void *g_ctl_lineout = 0;
static void *g_active_uc[MAX_UC];

static int lineout_is_on(void) {
    if (!g_ctl_lineout) {
        if (!g_mixer) g_mixer = mixer_open(0);
        if (g_mixer) g_ctl_lineout = mixer_get_ctl_by_name(g_mixer, "LINE_OUT");
    }
    if (!g_ctl_lineout) return 0;
    return (mixer_ctl_get_value(g_ctl_lineout, 0) > 0) ? 1 : 0;
}

static int pa_ack_is(char expect) {
    char buf[92];
    int n = __system_property_get("vendor.audio.pa.ack", buf);
    return (n > 0 && buf[0] == expect) ? 1 : 0;
}

static void write_pa_gpio(int on) {
    int fd = open("/sys/class/gpio/gpio132/value", O_WRONLY);
    if (fd >= 0) {
        write(fd, on ? "1" : "0", 1);
        close(fd);
    }
    /* hal_audio_default cannot write sysfs. init watches this property and drives gpio132. */
    __system_property_set("audio.dirac.pa", on ? "1" : "0");
}

static int count_active(void) {
    int n = 0;
    for (int i = 0; i < MAX_UC; i++) if (g_active_uc[i]) n++;
    return n;
}

static void add_active(void *uc) {
    if (!uc) return;
    for (int i = 0; i < MAX_UC; i++) if (g_active_uc[i] == uc) return;
    for (int i = 0; i < MAX_UC; i++) if (!g_active_uc[i]) { g_active_uc[i] = uc; return; }
}

static int remove_active(void *uc) {
    for (int i = 0; i < MAX_UC; i++) if (g_active_uc[i] == uc) { g_active_uc[i] = 0; return 1; }
    return 0;
}

void *ext_hw_plugin_init(void *adev) {
    (void)adev;
    for (int i = 0; i < MAX_UC; i++) g_active_uc[i] = 0;
    write_pa_gpio(0);
    LOGI("init ok");
    return (void *)0x1;
}

int ext_hw_plugin_deinit(void *plugin) {
    (void)plugin;
    write_pa_gpio(0);
    if (g_mixer) { mixer_close(g_mixer); g_mixer = 0; g_ctl_lineout = 0; }
    return 0;
}

int ext_hw_plugin_usecase_start(void *plugin, void *usecase) {
    (void)plugin;
    if (lineout_is_on()) {
        add_active(usecase);
        if (!pa_ack_is('1')) {
            usleep(15000);
            write_pa_gpio(1);
            LOGI("PA ON (start uc=%p, active=%d)", usecase, count_active());
        }
    }
    return 0;
}

int ext_hw_plugin_usecase_stop(void *plugin, void *usecase) {
    (void)plugin;
    if (remove_active(usecase)) {
        /* Amp mute for the pop is done in libadm before pcm_close.
         * This stop runs after the PCM device is already closed. */
        if (count_active() == 0 && pa_ack_is('1')) {
            write_pa_gpio(0);
            LOGI("PA OFF fallback (stop uc=%p)", usecase);
        }
    }
    return 0;
}

int ext_hw_plugin_set_parameters(void *plugin, void *parms) { (void)plugin; (void)parms; return 0; }
int ext_hw_plugin_get_parameters(void *plugin, void *query, void *reply) { (void)plugin; (void)query; (void)reply; return 0; }
int ext_hw_plugin_set_mic_mute(void *plugin, int state) { (void)plugin; (void)state; return 0; }
int ext_hw_plugin_get_mic_mute(void *plugin, int *state) { (void)plugin; (void)state; return 0; }
int ext_hw_plugin_set_audio_gain(void *plugin, void *usecase, unsigned int gain) { (void)plugin; (void)usecase; (void)gain; return 0; }
