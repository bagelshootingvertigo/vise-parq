"""Builds Parq's release zip: bin\\packages\\vise_parq\\ (the VISE package), bin\\plugins\\vise-parq-garage.asi and
bin\\mods\\stream\\addon\\ (models).

    python tools/make_release.py <version> <earlier release zip> <out zip>

The package comes from packages/vise_parq/ and the plugins' build/*.asi (vise-parq-garage is closed source: put its
.asi there first). vise-parq-garage goes loose into plugins\\:
VISE loads package plugins after the loose ones, and ViceGarage must find ours in plugins\\ to let it hook first. The parts made from the title's own files
(the sign and plate models, vise_parq_plates.png) are not in this repository: they are taken from an earlier
release zip (old layout: bin/scripts/lib/vise_parq_plates.png, or new: bin/packages/vise_parq/assets/...).
"""
import json
import os
import sys
import time
import zipfile

PLUGINS = ["vise-plate", "vise-parq-sms"]  # in the package
LOOSE = ["vise-parq-garage"]  # in plugins\\
GAME_PICS = ["vise_parq_plates.png"]


def main() -> None:
    version, earlier, out = sys.argv[1], sys.argv[2], sys.argv[3]
    repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    pkg = os.path.join(repo, "packages", "vise_parq")
    manifest = json.load(open(os.path.join(pkg, "vise.mod.json"), encoding="utf-8"))
    assert manifest["version"] == version, "vise.mod.json says " + manifest["version"]
    assert not os.path.exists(out), out + " exists"
    old = zipfile.ZipFile(earlier)
    now = time.localtime()[:6]
    z = zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED)

    def add(arc: str, data: bytes) -> None:
        info = zipfile.ZipInfo(arc, now)
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, data)

    for f in ["CHANGELOG.md", "LICENSE", "README.md"]:
        add(f, open(os.path.join(repo, f), "rb").read())
    for p in LOOSE:
        add("LICENSE-" + p + ".txt", open(os.path.join(repo, "plugins", p, "LICENSE.txt"), "rb").read())
    base = "bin/packages/vise_parq/"
    add(base + "vise.mod.json", open(os.path.join(pkg, "vise.mod.json"), "rb").read())
    for sub in ["scripts", "assets"]:
        for root, dirs, files in os.walk(os.path.join(pkg, sub)):
            dirs[:] = [d for d in dirs if d != "vise-lib"]  # VISE's own UI kit, only for the tests
            for f in sorted(files):
                rel = os.path.relpath(os.path.join(root, f), pkg).replace("\\", "/")
                add(base + rel, open(os.path.join(root, f), "rb").read())
    for p in PLUGINS:
        assert "plugins/" + p + ".asi" in manifest["plugins"], p
        add(base + "plugins/" + p + ".asi", open(os.path.join(repo, "plugins", p, "build", p + ".asi"), "rb").read())
    for p in LOOSE:
        assert "plugins/" + p + ".asi" not in manifest["plugins"], p
        add("bin/plugins/" + p + ".asi", open(os.path.join(repo, "plugins", p, "build", p + ".asi"), "rb").read())
    names = old.namelist()
    for pic in GAME_PICS:
        src = next(n for n in names if n.endswith("/" + pic))
        add(base + "assets/" + pic, old.read(src))
    models = [n for n in names if n.startswith("bin/mods/stream/addon/") and not n.endswith("/")]
    assert models, "no models in the earlier zip"
    for n in models:
        add(n, old.read(n))
    z.close()
    z = zipfile.ZipFile(out)
    print(len(z.namelist()), "files,", len(models), "models,", os.path.getsize(out), "bytes")
    for n in z.namelist():
        if not n.startswith("bin/mods/"):
            print("  " + n)


if __name__ == "__main__":
    main()
