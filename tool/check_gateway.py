"""Exercise the actual native login callback without submitting a password."""
import ctypes as c
import os
import re
import sys
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
version = re.search(r"^version:\s*([0-9.]+)", (root / "pubspec.yaml").read_text(encoding="utf-8"), re.M)[1]
folder = root / "dist" / f"KuonConnect-{version}"
with os.add_dll_directory(str(folder)):
    vpn = c.CDLL(str(folder / "kuon_vpn.dll"))
    assert vpn.vpn_begin(sys.argv[1].encode(), sys.argv[2].encode()) == 1
    try:
        for _ in range(200):
            if vpn.vpn_phase() != 1:
                break
            time.sleep(0.1)
        print("phase", vpn.vpn_phase(), "admin", vpn.vpn_admin(), "existing adapter", vpn.vpn_conflict())
        assert vpn.vpn_phase() == 2, "expected a password form"
    finally:
        vpn.vpn_stop()
        for _ in range(100):
            if vpn.vpn_phase() != 6:
                break
            time.sleep(0.1)
        print("after cancel", vpn.vpn_phase())
        assert vpn.vpn_phase() == 0
