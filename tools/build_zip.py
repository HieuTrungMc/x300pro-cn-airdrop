"""Builds out/x300pro-cn-airdrop.zip from module/ plus the Google files in blobs/."""
import hashlib
import io
from pathlib import Path
import stat
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MODULE = ROOT / "module"
BLOBS = {
    "mosey_server": "system/system_ext/bin/mosey_server",
    "libmosey_daemon_ffi.so": "system/system_ext/lib64/libmosey_daemon_ffi.so",
    "MoseyApp.apk": "system/system_ext/priv-app/MoseyApp/MoseyApp.apk",
}
# Quick Share extension 1.0.980159239 (60715) from APKMirror. customize.sh installs its splits.
APKM = ("QuickShareExtension.apkm", "14a210a545cd8804a6b214dffc25bce577e9a4ff2efe0c7f1867dd7a7734278b")


def main():
    files = {p.relative_to(MODULE).as_posix(): p.read_bytes()
             for p in sorted(MODULE.rglob("*")) if p.is_file()}
    files = {name: data for name, data in files.items() if not name.startswith("src/")}
    for blob, dest in BLOBS.items():
        path = ROOT / "blobs" / blob
        if not path.is_file():
            sys.exit(f"Missing blobs/{blob} (see blobs/README.md)")
        files[dest] = path.read_bytes()
    path = ROOT / "blobs" / APKM[0]
    if not path.is_file():
        sys.exit(f"Missing blobs/{APKM[0]} (see blobs/README.md)")
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != APKM[1]:
        sys.exit(f"SHA-256 mismatch: blobs/{APKM[0]}")
    with zipfile.ZipFile(io.BytesIO(data)) as bundle:
        for name in bundle.namelist():
            if name.endswith(".apk") and "/" not in name:
                files["quickshare/" + name] = bundle.read(name)
    # The installer checks the same pins on the phone; fail here first.
    for line in files["payload.sha256"].decode().splitlines():
        digest, name = line.split()
        if name not in files or hashlib.sha256(files[name]).hexdigest() != digest:
            sys.exit(f"SHA-256 mismatch: {name}")
    out = ROOT / "out" / "x300pro-cn-airdrop.zip"
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, "w") as archive:
        for name in sorted(files):
            executable = name.endswith(".sh") or name.startswith("bin/") or name.endswith("/bin/mosey_server")
            info = zipfile.ZipInfo(name, (2026, 11, 29, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | (0o755 if executable else 0o644)) << 16
            archive.writestr(info, files[name], compress_type=zipfile.ZIP_DEFLATED)
    print(f"{hashlib.sha256(out.read_bytes()).hexdigest()}  {out}")


if __name__ == "__main__":
    main()
