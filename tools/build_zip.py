"""Builds out/x300pro-cn-airdrop.zip from module/ plus the three Google files in blobs/."""
import hashlib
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


def main():
    files = {p.relative_to(MODULE).as_posix(): p.read_bytes()
             for p in sorted(MODULE.rglob("*")) if p.is_file()}
    files = {name: data for name, data in files.items() if not name.startswith("src/")}
    for blob, dest in BLOBS.items():
        path = ROOT / "blobs" / blob
        if not path.is_file():
            sys.exit(f"Missing blobs/{blob} (see blobs/README.md)")
        files[dest] = path.read_bytes()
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
