"""Verify release.py builds standard and log archives with matching versionCode."""
import tempfile
from pathlib import Path
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import release


def main():
    tag, code = "v9.8", 20999
    base = {}
    for path in ["module.prop", "config.conf", "bin/freqforge", "lib/commands.sh"]:
        base[path] = (Path("module") / path).read_bytes()
        text = base[path].decode().replace("v1.0", tag).replace('VERSION="1.0"', f'VERSION="{tag[1:]}"')
        base[path] = text.replace("versionCode=20000", f"versionCode={code}").encode()
    base["module/lib/debug.sh"] = Path("module/lib/debug.sh").read_bytes()

    variant = release.log_variant(base)
    assert "log_edition" not in base
    assert "log_edition" in variant
    assert b" (Log)" in variant["module.prop"].splitlines()[1]
    assert b"[Log " in variant["module.prop"]

    with tempfile.TemporaryDirectory() as tmp:
        normal_zip = Path(tmp) / f"JieTune_{tag}.zip"
        log_zip = Path(tmp) / f"JieTune_{tag}-log.zip"
        release.write_zip(normal_zip, base)
        release.write_zip(log_zip, variant)
        with zipfile.ZipFile(normal_zip) as z:
            assert "log_edition" not in z.namelist()
            assert "module/lib/debug.sh" in z.namelist()
            prop = z.read("module.prop").decode()
        with zipfile.ZipFile(log_zip) as z:
            assert z.read("log_edition")
            assert "module/lib/debug.sh" in z.namelist()
            log_prop = z.read("module.prop").decode()
        assert f"version={tag}" in prop and f"versionCode={code}" in prop
        assert f"version={tag}" in log_prop and f"versionCode={code}" in log_prop
        for zpath in (normal_zip, log_zip):
            with zipfile.ZipFile(zpath) as z:
                info = z.getinfo("bin/freqforge")
                assert (info.external_attr >> 16) & 0o777 == 0o755

    assert release.meets_minimum("v1.1", "v1.1")
    assert release.meets_minimum("v1.2", "v1.1")
    assert not release.meets_minimum("v1.0", "v1.1")
    print("package variants OK")


if __name__ == "__main__":
    main()
