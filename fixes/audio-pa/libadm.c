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

#define LOGI(...) __android_log_print(4, "odin_adm", __VA_ARGS__)
#define MAX_H 16

static int g_out_handles[MAX_H];
static int g_in_handles[MAX_H];

/* gpio132 is not readable by the audio HAL. vendor init writes the pin, then
 * publishes vendor.audio.pa.ack. This runs before pcm_close, so wait until
 * the pin is actually down and then let the amp output settle. */
static int pa_ack_is(char expect) {
    char buf[92];
    int n = __system_property_get("vendor.audio.pa.ack", buf);
    return (n > 0 && buf[0] == expect) ? 1 : 0;
}

static void pa_request(int on) {
    int fd = open("/sys/class/gpio/gpio132/value", O_WRONLY);
    if (fd >= 0) {
        write(fd, on ? "1" : "0", 1);
        close(fd);
    }
    __system_property_set("audio.dirac.pa", on ? "1" : "0");
}

static void pa_wait_ack(char expect) {
    for (int i = 0; i < 40; i++) {
        if (pa_ack_is(expect)) return;
        usleep(2000);
    }
    LOGI("PA ack %c timed out", expect);
}

static void add_h(int *arr, int h) {
    if (h == 0) return;
    for (int i = 0; i < MAX_H; i++) if (arr[i] == h) return;
    for (int i = 0; i < MAX_H; i++) if (arr[i] == 0) { arr[i] = h; return; }
}

static int del_h(int *arr, int h) {
    for (int i = 0; i < MAX_H; i++) {
        if (arr[i] == h) { arr[i] = 0; return 1; }
    }
    return 0;
}

static int count_h(int *arr) {
    int n = 0;
    for (int i = 0; i < MAX_H; i++) if (arr[i] != 0) n++;
    return n;
}

void *adm_init(void) {
    for (int i = 0; i < MAX_H; i++) { g_out_handles[i] = 0; g_in_handles[i] = 0; }
    LOGI("init ok (pre-pcm_close PA mute active)");
    return (void *)0x1;
}

void adm_deinit(void *adm) { (void)adm; }

void adm_register_output_stream(void *adm, int handle, int flags) {
    (void)adm; (void)flags;
    add_h(g_out_handles, handle);
}

void adm_register_input_stream(void *adm, int handle, int flags) {
    (void)adm; (void)flags;
    add_h(g_in_handles, handle);
}

void adm_deregister_stream(void *adm, int handle) {
    (void)adm;
    if (del_h(g_in_handles, handle)) {
        return; /* input stream standby: do not touch speaker PA */
    }
    del_h(g_out_handles, handle);
    if (count_h(g_out_handles) == 0 && pa_ack_is('1')) {
        pa_request(0);
        pa_wait_ack('0');
        usleep(25000);
        LOGI("PA OFF pre-pcm_close (handle=%d, anti-pop 25ms)", handle);
    }
}
