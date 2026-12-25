/* Mosey shared-Phenotype snapshot header adapter. stdin -> stdout, no file mutations.
 * path: resolve Mosey's token in storage-info.pb. patch/check: edit or verify
 * header field 5; preserve every unrelated field and the raw DEFLATE body. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { const unsigned char *p, *end; } span;
typedef struct { unsigned number, wire; span value; } field;
static const char namespace[] = "mosey_app_android#com.google.android.mosey";
/* Header field 5 is a map. Its key and Flag.name (field 10) are the same
 * eight digits. Flag's boolean oneof (field 2) must be present even for false. */
typedef struct {
    unsigned char map_prefix[4];
    char key[8];
    unsigned char flag_prefix[4];
    char name[8];
    unsigned char bool_tag, value;
} bool_entry;
#define BOOL_ENTRY(id, value) {{0x2a, 24, 0x0a, 8}, id, {0x12, 12, 0x52, 8}, id, 0x10, value}
static const bool_entry overrides[] = {
    BOOL_ENTRY("45838435", 1), /* Per-transfer receive progress callback */
    BOOL_ENTRY("45768303", 0), /* StartMoseyConfig.daemon_amsdu */
    /* Apple location metadata injection. Google turned it on server-side in 2026-12; its MP4
     * rewrite throws on the vivo camera's uuid boxes, so every camera video fails to send. */
    BOOL_ENTRY("45884192", 0),
};
_Static_assert(sizeof(bool_entry) == 26, "unexpected wire entry size");
enum { override_count = sizeof(overrides) / sizeof(overrides[0]) };
static unsigned char input[1024 * 1024];

static void bad(const char *why) {
    fprintf(stderr, "mosey_flag_view: %s\n", why);
    exit(1);
}
static size_t len(span s) { return (size_t)(s.end - s.p); }
static span take(span *s, uint64_t n) {
    if (n > len(*s)) bad("short field");
    span value = {s->p, s->p + n};
    s->p += n;
    return value;
}
static uint64_t varint(span *s) {
    uint64_t value = 0;
    for (unsigned shift = 0; shift < 64; shift += 7) {
        unsigned byte = *take(s, 1).p;
        if (shift == 63 && byte > 1) bad("varint overflow");
        value |= (uint64_t)(byte & 127) << shift;
        if (!(byte & 128)) return value;
    }
    bad("invalid varint");
    return 0;
}
static span blob(span *s) { uint64_t n = varint(s); return take(s, n); }
static field next(span *s) {
    uint64_t tag = varint(s);
    if (tag < 8 || tag > UINT32_MAX) bad("invalid protobuf tag");
    field f = {(unsigned)(tag >> 3), (unsigned)(tag & 7), {s->p, s->p}};
    switch (f.wire) {
    case 0: varint(s); f.value.end = s->p; break;
    case 1: f.value = take(s, 8); break;
    case 2: f.value = blob(s); break;
    case 5: f.value = take(s, 4); break;
    default: bad("unsupported protobuf wire type");
    }
    return f;
}
static int equals(span s, const char *str) {
    return len(s) == strlen(str) && !memcmp(s.p, str, len(s));
}
static void path(span data) {
    static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    span token = {NULL, NULL};
    int directory = 0;
    while (len(data)) {
        field f = next(&data);
        if (f.number == 1) {
            if (token.p || f.wire != 2 || len(f.value) != 16) bad("invalid storage token");
            token = f.value;
        }
        if (f.number == 3 && f.wire == 2 && equals(f.value, "app_phenotype_shared")) directory++;
    }
    if (!token.p || directory != 1) bad("missing shared-storage mapping");
    uint32_t bits = 0;
    unsigned count = 0;
    fputs("app_phenotype_shared/", stdout);
    for (; token.p < token.end; token.p++) {
        bits = (bits << 8) | *token.p;
        count += 8;
        while (count >= 6) {
            count -= 6;
            putchar(alphabet[(bits >> count) & 63]);
        }
    }
    putchar(alphabet[(bits << (6 - count)) & 63]);
    puts("==/QheAx_hRQRlcc32GD8w5vA==.pb");
}
static int target_index(span value) {
    while (len(value)) {
        field f = next(&value);
        if (f.number == 1 && f.wire == 2 && len(f.value) == sizeof(overrides[0].key)) {
            for (int i = 0; i < override_count; i++) {
                if (!memcmp(f.value.p, overrides[i].key, len(f.value))) return i;
            }
        }
    }
    return -1;
}
static void put(span s) {
    if (fwrite(s.p, 1, len(s), stdout) != len(s)) bad("write failed");
}
static void put_length(size_t n) {
    while (n >= 128) { putchar((n & 127) | 128); n >>= 7; }
    putchar((int)n);
}
static void snapshot(span data, int check) {
    span magic = take(&data, 8);
    if (memcmp(magic.p, "\1\0\0\0\0\0\0\0", 8)) bad("unknown snapshot version");
    span header = blob(&data), rest = data, body = blob(&data), scan = header;
    if (!len(body) || len(data)) bad("invalid compressed body length");
    span replaced[override_count];
    int seen[override_count] = {0}, named = 0, count = 0;
    size_t new_length = len(header) + sizeof(overrides);
    while (len(scan)) {
        const unsigned char *p = scan.p;
        field f = next(&scan);
        if (f.number == 1 && f.wire == 2 && len(f.value) > sizeof(namespace) &&
            f.value.p[0] == ' ' && !memcmp(f.value.p + 1, namespace, sizeof(namespace)-1) &&
            f.value.p[sizeof(namespace)] == ' ') named++;
        if (f.number != 5 || f.wire != 2) continue;
        int i = target_index(f.value);
        if (i < 0) continue;
        if (seen[i]) bad("duplicate Mosey override");
        seen[i] = 1;
        span raw = {p, scan.p};
        replaced[count++] = raw;
        new_length -= len(raw);
        if (check && (len(raw) != sizeof(bool_entry) || memcmp(raw.p, &overrides[i], len(raw))))
            bad("incorrect Mosey override");
    }
    if (named != 1) bad("wrong Mosey namespace");
    if (check) {
        if (count != override_count) bad("missing Mosey override");
        for (int i = 0; i < override_count; i++)
            printf("%.8s=%s\n", overrides[i].key, overrides[i].value ? "true" : "false");
        return;
    }
    put(magic);
    put_length(new_length);
    for (int i = 0; i < count; i++) {
        put((span){header.p, replaced[i].p});
        header.p = replaced[i].end;
    }
    put(header);
    if (fwrite(overrides, 1, sizeof(overrides), stdout) != sizeof(overrides)) bad("write failed");
    put(rest);
}
int main(int argc, char **argv) {
    if (argc != 2) bad("expected path, patch or check");
    size_t n = fread(input, 1, sizeof(input), stdin);
    if (ferror(stdin) || !n || n == sizeof(input)) bad("invalid input size");
    span data = {input, input + n};
    if (!strcmp(argv[1], "path")) path(data);
    else if (!strcmp(argv[1], "check")) snapshot(data, 1);
    else if (!strcmp(argv[1], "patch")) snapshot(data, 0);
    else bad("unknown operation");
    return fflush(stdout) ? 1 : 0;
}
