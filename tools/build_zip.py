"""Builds out/x300pro-cn-airdrop.zip from module/ plus the Google files in blobs/."""
import hashlib
import io
import json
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
# Quick Share extension 1.0.1019059359 (90343) from APKMirror. customize.sh installs its splits.
APKM = ("QuickShareExtension.apkm", "745c526e60ae98339175baf46e3a4e4f079da8190f78dd3a90083c2c852908e4")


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
    # The manager's update button compares update.json with the installed module.prop.
    prop = dict(line.split("=", 1) for line in files["module.prop"].decode().splitlines())
    update = json.loads((ROOT / "update.json").read_text())
    if (update["version"], str(update["versionCode"])) != (prop["version"], prop["versionCode"]) \
            or f"/v{prop['version']}/" not in update["zipUrl"]:
        sys.exit("update.json does not match module.prop")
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
