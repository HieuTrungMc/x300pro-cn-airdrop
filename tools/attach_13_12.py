"""Makes module/wonder_attach_13.12.ko from the pinned wonder_attach.ko (firmware 17.1.13.6).

Firmware 17.1.13.12 rebuilt vivo's two radio drivers, so their build IDs changed. Everything else
our module depends on is the same there: module_layout and the CRCs of all 40 imported symbols.
So the 13.12 file is the same binary with the two pinned build IDs swapped (-DFW_13_12 in the source).
ponytail: a firmware that changes those CRCs needs a real rebuild against its kernel tree.
"""
import hashlib
from pathlib import Path

MODULE = Path(__file__).resolve().parents[1] / "module"
SOURCE_SHA = "cd09997330566ed321f9408b8bee4ac77fe0e37f802cccbfb5f814fb2894bf1b"
IDS = {  # 17.1.13.6 -> 17.1.13.12
    "838a3264390c67e8b74bbe8252466cc8d4c25f7f": "499edb4e7dde496c12a1fb3f33cd8731d87fe70b",  # wlan_drv_gen4m_6993_6653
    "5917e14c58249c26eedb02ac3357a83a1e2dc230": "f4170f4fa89e19aa506e19a8ce2c5ce6ab30792f",  # wonder
}

data = (MODULE / "wonder_attach.ko").read_bytes()
assert hashlib.sha256(data).hexdigest() == SOURCE_SHA, "wonder_attach.ko is not the pinned 13.6 build"
for old, new in IDS.items():
    assert data.count(bytes.fromhex(old)) == 1, f"build ID {old} must occur exactly once"
    data = data.replace(bytes.fromhex(old), bytes.fromhex(new))
(MODULE / "wonder_attach_13.12.ko").write_bytes(data)
print(hashlib.sha256(data).hexdigest(), "wonder_attach_13.12.ko")
