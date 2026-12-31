"""Assemble immutable component releases; publish a new module only on changes."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent
os.chdir(ROOT)
OWNER = "RuSheng920"
REPO = OWNER + "/JieTune"
APP = OWNER + "/JieTune-App"
MODEL = OWNER + "/FreqMind"
MIN_APP = "v1.3"
MIN_MODEL = "v1.5"
OUT = ROOT / "dist"
OUT.mkdir(exist_ok=True)

def run(*cmd):
    return subprocess.check_output(cmd, encoding="utf-8").strip()

def api(path):
    return json.loads(run("gh", "api", path))

def latest(repo):
    releases = api("repos/" + repo + "/releases?per_page=100")
    stable = [r for r in releases if not r["draft"] and not r["prerelease"]]
    if not stable:
        return None
    tag = api("repos/" + repo + "/releases/latest")["tag_name"]
    if not re.fullmatch(r"v\d+\.\d+(?:\.\d+)?", tag):
        raise ValueError("Unsupported release tag: " + tag)
    return tag

def version_tuple(tag):
    parts = tag.lstrip("v").split(".")
    return tuple(int(x) for x in (parts + ["0", "0"])[:3])

def meets_minimum(tag, minimum):
    return version_tuple(tag) >= version_tuple(minimum)

def download(repo, tag, folder, names):
    folder.mkdir(exist_ok=True)
    run("gh","release","download",tag,"-R",repo,"-D",str(folder),
        *[x for name in names for x in ("-p",name)])

def sha(data):
    return hashlib.sha256(data).hexdigest()

def component(repo, tag, folder, names):
    download(repo, tag, folder, names + ["manifest.json"])
    manifest = json.loads((folder/"manifest.json").read_bytes())
    if manifest["version"] != tag:
        raise ValueError(repo + ": mismatched component tag")
    for name in names:
        if sha((folder/name).read_bytes()) != manifest["files"][name]:
            raise ValueError(repo + ": invalid digest for " + name)

def save(name, data):
    path = OUT/name
    path.write_bytes((json.dumps(data, ensure_ascii=False, indent=2)+"\n").encode())
    return str(path)

def write_zip(path, files):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in sorted(files.items()):
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            executable = (name.startswith("bin/") or
                          ("/" not in name and name.endswith(".sh")))
            entry.external_attr = (0o100755 if executable else 0o100644) << 16
            z.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED)

def log_variant(files):
    out = dict(files)
    out["log_edition"] = b"JieTune log edition\n"
    prop = out["module.prop"].decode("utf-8")
    lines = []
    for line in prop.splitlines():
        if line.startswith("name="):
            line = line + " (Log)"
        elif line.startswith("description="):
            line = "description=[Log 采集版·默认开启调度数据记录] " + line[len("description="):]
        lines.append(line)
    out["module.prop"] = ("\n".join(lines) + "\n").encode("utf-8")
    return out

def release(work):
    commit = run("git","rev-parse","HEAD")
    if run("git","status","--porcelain") or api("repos/"+REPO+"/commits/main")["sha"] != commit:
        sys.exit("Use a clean checkout of the latest main branch")
    app, model = latest(APP), latest(MODEL)
    if not app or not model:
        sys.exit("Both components need a stable release")
    if not (meets_minimum(app, MIN_APP) and meets_minimum(model, MIN_MODEL)):
        print(f"Waiting for components >= app {MIN_APP}, model {MIN_MODEL} (current app={app}, model={model})")
        return
    inputs = dict(app=app, model=model, module=run("git","rev-parse","HEAD:module"))
    previous = latest(REPO)
    if previous:
        download(REPO,previous,work,["versions.json"])
        old = json.loads((work/"versions.json").read_bytes())
        if old["inputs"] == inputs:
            print("Already current:",previous)
            return
        major, minor = previous[1:].split(".")
        tag = f"v{major}.{int(minor)+1}"
        code = old["versionCode"]+1
    else:
        tag, code = "v1.0", 20000
    print(tag, inputs, flush=True)
    appdir, modeldir = work/"app", work/"model"
    component(APP, app, appdir, ["JieTune.apk","JieTune-legacy.apk"])
    component(MODEL, model, modeldir, ["FreqMind.zip"])
    files = {p.relative_to("module").as_posix(): p.read_bytes()
             for p in map(Path,run("git","ls-files","module").splitlines())}
    with zipfile.ZipFile(modeldir/"FreqMind.zip") as z:
        for name in ["ai/policy.txt","ai/model.json","bin/freqmindd"]:
            files[name] = z.read(name)
        # Older component releases do not contain the optional binary model.
        # The runtime falls back to policy.txt when it is absent.
        if "ai/model.bin" in z.namelist():
            files["ai/model.bin"] = z.read("ai/model.bin")
    card = json.loads(files["ai/model.json"])
    if (card["model_version"] != model or sha(files["ai/policy.txt"]) != card["policy_txt"]["sha256"]
            or (card.get("binary_model") and
                sha(files["ai/model.bin"]) != card["binary_model"]["sha256"])):
        sys.exit("Model metadata mismatch")
    for suffix in ["","-legacy"]:
        files["app/FreqForge"+suffix+".apk"] = (appdir/("JieTune"+suffix+".apk")).read_bytes()
    for path in ["module.prop","config.conf","bin/freqforge","lib/commands.sh"]:
        text = files[path].decode().replace("v1.0",tag).replace('VERSION="1.0"',f'VERSION="{tag[1:]}"')
        files[path] = text.replace("versionCode=20000",f"versionCode={code}").encode()
    archive = OUT/("JieTune_"+tag+".zip")
    log_archive = OUT/("JieTune_"+tag+"-log.zip")
    write_zip(archive, files)
    write_zip(log_archive, log_variant(files))
    digest = sha(archive.read_bytes())
    log_digest = sha(log_archive.read_bytes())
    base = f"https://github.com/{REPO}/releases/download/{tag}/"
    versions = save("versions.json",dict(version=tag,versionCode=code,inputs=inputs,commit=commit,
                                         sha256=digest,logSha256=log_digest,logFile=log_archive.name))
    update = save("update.json",dict(version=tag,versionCode=code,zipUrl=base+archive.name,changelog=base+"changelog.md"))
    notes = OUT/"changelog.md"
    release_notes = (ROOT/"RELEASE_NOTES.md").read_text(encoding="utf-8").strip()
    notes.write_text(f"## JieTune · 洁律 {tag}\n\n{release_notes}\n\n- [管理端 {app}](https://github.com/{APP}/releases/tag/{app})\n"
                     f"- [FreqMind {model}](https://github.com/{MODEL}/releases/tag/{model})\n\n"
                     f"### 版本选择（二选一刷入并重启）\n\n"
                     f"两个包模块 ID 均为 \x60freqforge\x60，不能同时安装，可直接互相覆盖刷入。\n\n"
                     f"- **正式版 \x60{archive.name}\x60**：默认关闭调度数据采集（可在管理端日志页手动开启），在线更新入口仅指向此包。\n"
                     f"- **Log 采集版 \x60{log_archive.name}\x60**：与正式版功能、模型和签名完全一致，刷入后默认开启调度数据采集，用于收集运行数据；可随时在管理端「日志 → 调度数据采集」关闭或清空。详细说明见仓库 \x60LOG.md\x60。\n\n"
                     f"SHA-256（正式版）：\x60{digest}\x60\n\n"
                     f"SHA-256（Log 采集版）：\x60{log_digest}\x60\n",encoding="utf-8")
    print(run("gh","release","create",tag,"-R",REPO,"--target",commit,"--title","JieTune · 洁律 "+tag,
              "--notes-file",str(notes),str(archive),str(log_archive),versions,update,str(notes)))

if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        release(Path(tmp))
