#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <linux/capability.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <unistd.h>

static void fail(const char *operation) {
    perror(operation);
    _exit(126);
}

int main(void) {
    static const char server[] = "/system_ext/bin/mosey_server";
    static const char context[] = "u:r:mosey_server:s0";
    const unsigned mask = (1U << CAP_NET_ADMIN) | (1U << CAP_NET_RAW);
    struct __user_cap_header_struct header = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct caps[2] = {
        {.effective = mask, .permitted = mask, .inheritable = mask}, {0}
    };
    gid_t inet = 3003;
    int fd = open("/proc/self/attr/exec", O_WRONLY | O_CLOEXEC);
    if (fd < 0 || write(fd, context, sizeof(context)) != sizeof(context) || close(fd))
        fail("set Mosey exec context");
    if (prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_CLEAR_ALL, 0L, 0L, 0L))
        fail("clear ambient capabilities");
    for (int cap = 0; ; cap++) {
        int available = prctl(PR_CAPBSET_READ, cap, 0L, 0L, 0L);
        if (available < 0 && errno == EINVAL) break;
        if (available < 0) fail("read capability bounding set");
        if (cap == CAP_NET_RAW || cap == CAP_NET_ADMIN) {
            if (!available) { errno = EPERM; fail("required capability"); }
        } else if (available && prctl(PR_CAPBSET_DROP, cap, 0L, 0L, 0L)) {
            fail("drop bounding capability");
        }
    }
    if (prctl(PR_SET_KEEPCAPS, 1L, 0L, 0L, 0L) || setgroups(1, &inet) ||
        setresgid(1000, 1000, 1000) || setresuid(1000, 1000, 1000))
        fail("set system:system/inet");
    if (syscall(__NR_capset, &header, caps) ||
        prctl(PR_SET_KEEPCAPS, 0L, 0L, 0L, 0L) ||
        prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, CAP_NET_ADMIN, 0L, 0L) ||
        prctl(PR_CAP_AMBIENT, PR_CAP_AMBIENT_RAISE, CAP_NET_RAW, 0L, 0L))
        fail("set network capabilities");
    // Stock SELinux checks the explicit transition when this fixed ELF is executed.
    char *const argv[] = {(char *)server, NULL};
    char *const env[] = {"PATH=/system/bin:/system_ext/bin", "ANDROID_ROOT=/system",
                         "ANDROID_DATA=/data", "ANDROID_TZDATA_ROOT=/apex/com.android.tzdata", NULL};
    execve(server, argv, env);
    fail("exec mosey_server");
}
