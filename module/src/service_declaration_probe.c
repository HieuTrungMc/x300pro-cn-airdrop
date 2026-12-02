/* Prints whether each Mosey AIDL service is declared in VINTF and registered. Read-only. */
#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <unistd.h>

typedef struct AIBinder AIBinder;

int main(void) {
    static const char *const names[] = {
        "com.google.android.moseyservice.IMoseyService/default",
        "com.google.pixel.moseyservice.IMoseyService/default",
    };
    alarm(5);
    setvbuf(stdout, NULL, _IONBF, 0);
    void *lib = dlopen("libbinder_ndk.so", RTLD_NOW);
    if (!lib) { puts("{\"error\":\"libbinder_ndk_unavailable\"}"); return 3; }
    bool (*declared)(const char *) = (bool (*)(const char *))dlsym(lib, "AServiceManager_isDeclared");
    AIBinder *(*check)(const char *) = (AIBinder *(*)(const char *))dlsym(lib, "AServiceManager_checkService");
    void (*release)(AIBinder *) = (void (*)(AIBinder *))dlsym(lib, "AIBinder_decStrong");
    if (!declared || !check || !release) { puts("{\"error\":\"required_symbol_missing\"}"); return 3; }
    for (unsigned i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        bool is_declared = declared(names[i]);
        AIBinder *binder = check(names[i]);
        printf("{\"event\":\"service\",\"name\":\"%s\",\"declared\":%s,\"registered\":%s,\"uid\":%u}\n",
               names[i], is_declared ? "true" : "false", binder ? "true" : "false", getuid());
        if (binder) release(binder);
    }
    return 0;
}
