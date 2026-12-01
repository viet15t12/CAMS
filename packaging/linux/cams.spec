# -*- mode: python ; coding: utf-8 -*-
"""PyInstaller one-folder build for Linux (.deb and .rpm packages)."""

from pathlib import Path

from PyInstaller.utils.hooks import collect_all, collect_submodules


ROOT = Path(SPECPATH).resolve().parents[1]
ICON = ROOT / "UI" / "resources" / "brand" / "logo.png"

datas = [
    (str(ROOT / "UI"), "UI"),
    (str(ROOT / "templates"), "templates"),
    (str(ROOT / "runtime_qml"), "runtime_qml"),
    (str(ROOT / "features" / "acl" / "templates"), "features/acl/templates"),
    (str(ROOT / "features" / "dhcp" / "templates"), "features/dhcp/templates"),
    (str(ROOT / "features" / "fhrp" / "templates"), "features/fhrp/templates"),
    (str(ROOT / "features" / "nat" / "templates"), "features/nat/templates"),
    (
        str(ROOT / "features" / "routing" / "templates"),
        "features/routing/templates",
    ),
    (
        str(ROOT / "infrastructure" / "database" / "schemas"),
        "infrastructure/database/schemas",
    ),
    (str(ROOT / "licenses"), "licenses"),
    (str(ROOT / "README.md"), "."),
    (str(ROOT / "README.en.md"), "."),
    (str(ROOT / "LICENSE"), "."),
    (str(ROOT / "pyproject.toml"), "."),
]

hiddenimports = []
binaries = []
for package in ("core", "domain", "features", "infrastructure", "qtpyTerminal"):
    hiddenimports += collect_submodules(package)

for package in ("napalm", "netmiko", "nornir", "nornir_netmiko", "scapy"):
    package_datas, package_binaries, package_hidden = collect_all(package)
    datas += package_datas
    binaries += package_binaries
    hiddenimports += package_hidden

for candidate in (
    ROOT / "bin" / "cams-automation",
    ROOT / "bin" / "cams-syslog-collector",
    ROOT / "bin" / "cams-terminal",
    ROOT / "vendor" / "alacritty" / "target" / "release" / "cams-terminal",
):
    if candidate.is_file():
        entry = (str(candidate), "bin")
        if entry not in binaries:
            binaries.append(entry)

a = Analysis(
    [str(ROOT / "main.py")],
    pathex=[str(ROOT), str(ROOT / "qtpyTerminal-main" / "src")],
    binaries=binaries,
    datas=datas,
    hiddenimports=sorted(set(hiddenimports)),
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=["archive", "tests", "docshots", "tkinter", "matplotlib"],
    noarchive=False,
    optimize=1,
)
pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="CAMS",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,
    disable_windowed_traceback=False,
    icon=str(ICON),
)

coll = COLLECT(
    exe,
    a.binaries,
    a.datas,
    strip=False,
    upx=False,
    upx_exclude=[],
    name="CAMS",
)
