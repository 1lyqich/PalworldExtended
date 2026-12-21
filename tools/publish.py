#!/usr/bin/env python3
"""Publish Palworld Extended client updates to GitHub.

Usage:
  python tools/publish.py [--version X.Y.Z] [--notes "text"] [--no-push]
                          [--game PATH] [--skip-client] [--skip-installer]
                          [--launcher-version X.Y.Z]
                          [--paks] [--paks-version N] [--raw-base URL] [--asset-base URL]
                          [--raw-paks] [--skip-release] [--archive PATH]

--launcher-version: version of dist/PWE_Setup.exe written to manifest as launcher_version.
  Defaults to --version. Pass the launcher's own version when only mod files change,
  otherwise the launcher would keep offering an update of itself to the same exe.

Steps:
  1. sync installer sources + built PWE_Setup.exe into installer/, dist/
  2. sync client/ from the game dir (only changed files; stale files removed)
  3. hash paks; compress them (zlib, cached in .cache/pakz); bump paks-v<N> when hashes changed
  4. regenerate manifest.txt (version, core, pak= raw urls, cz= compressed urls, launcher info)
  5. git add/commit/push
  6. upload missing pak assets to Release paks-v<N>: compressed .zz always, raw .pak only with --raw-paks
  7. create/refresh Release v<version> with PWE_Setup.exe (+ offline archive when --archive PATH is given)

Token: env GITHUB_TOKEN or file C:/PalworldMods/pwe_github_token.txt
(fine-grained PAT, access only to this repo, permission Contents: Read and write).
"""
import os, sys, json, hashlib, shutil, subprocess, datetime, zlib
import urllib.request, urllib.error, urllib.parse, http.client

REPO_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME_DEFAULT = r"C:/Program Files (x86)/Steam/steamapps/common/Palworld"
INSTALLER_SRC = r"C:/tmp/pwe_setup"
TOKEN_FILE = r"C:/PalworldMods/pwe_github_token.txt"
INSTALLER_FILES = ["setup.cpp", "setup.rc", "PWE_Setup.manifest", "app.ico", "make_icon.py", "build.sh", "miniz.c", "miniz.h"]
ARCHIVE_ASSET = "PalworldExtended_ClientPack_6044_offline.zip"
GAME_BUILD = 6044
GAME_EXE_SIZE = 158141000


def log(*a):
    print(*a, flush=True)


def sha256_file(path, buf=1 << 20):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(buf)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


# ------------------------------------------------------------------ core file list
def skip_pwe(rel, f):
    low = f.lower()
    if low.endswith((".log", ".bak", ".mirror")) or low.startswith("log"):
        return True
    if rel.split("/")[0] == "bridge":
        return True
    if f in ("diag_travadas.txt", "diag_travadas_anterior.txt", "diario_entregas.txt", "mesa_dump.txt"):
        return True
    return False


def core_sources(game):
    """rel (forward slashes) -> absolute source path. Mirrors build_client_pack.py payload minus paks."""
    pal = os.path.join(game, "Pal")
    cl = os.path.join(pal, "Binaries", "Win64")
    ue = os.path.join(cl, "ue4ss")
    mods = os.path.join(ue, "Mods")
    out = {}

    def add(rel, src):
        out[rel] = src

    def add_tree(rel_base, src_dir, skip=None):
        for dp, dn, fn in os.walk(src_dir):
            rel = os.path.relpath(dp, src_dir).replace("\\", "/")
            for f in sorted(fn):
                r = (rel + "/" + f) if rel != "." else f
                if skip and skip(r, f):
                    continue
                add(rel_base + "/" + r, os.path.join(dp, f))

    add("Pal/Binaries/Win64/dwmapi.dll", os.path.join(cl, "dwmapi.dll"))
    for f in ["LICENSE", "MemberVariableLayout.ini", "UE4SS-settings.ini", "UE4SS.dll"]:
        add("Pal/Binaries/Win64/ue4ss/" + f, os.path.join(ue, f))
    add_tree("Pal/Binaries/Win64/ue4ss/UE4SS_SDK_Backends", os.path.join(ue, "UE4SS_SDK_Backends"))
    for d in ["BPML_GenericFunctions", "BPModLoaderMod", "CheatManagerEnablerMod", "ConsoleCommandsMod",
              "ConsoleEnablerMod", "Keybinds", "LineTraceMod", "SplitScreenMod", "shared"]:
        add_tree("Pal/Binaries/Win64/ue4ss/Mods/" + d, os.path.join(mods, d))
    add("Pal/Binaries/Win64/ue4ss/Mods/mods.txt", os.path.join(mods, "mods.txt"))
    add("Pal/Binaries/Win64/ue4ss/Mods/PWE_config.lua", os.path.join(mods, "PWE_config.lua"))
    ps = os.path.join(mods, "PalSchema")
    add("Pal/Binaries/Win64/ue4ss/Mods/PalSchema/LICENSE", os.path.join(ps, "LICENSE"))
    add("Pal/Binaries/Win64/ue4ss/Mods/PalSchema/enabled.txt", os.path.join(ps, "enabled.txt"))
    for d in ["config", "dlls", "mods"]:
        add_tree("Pal/Binaries/Win64/ue4ss/Mods/PalSchema/" + d, os.path.join(ps, d))
    pwe = os.path.join(mods, "PalworldExtended")
    add("Pal/Binaries/Win64/ue4ss/Mods/PalworldExtended/enabled.txt", os.path.join(pwe, "enabled.txt"))
    add_tree("Pal/Binaries/Win64/ue4ss/Mods/PalworldExtended/Scripts", os.path.join(pwe, "Scripts"), skip_pwe)
    add_tree("Pal/Binaries/Win64/ue4ss/Mods/PalworldExtended/dificuldades", os.path.join(pwe, "dificuldades"), skip_pwe)
    # Only the static portrait atlas belongs in the client package.
    add("Pal/Binaries/Win64/ue4ss/Mods/PalworldExtended/bridge/portraits.bin", os.path.join(pwe, "bridge", "portraits.bin"))
    add_tree("Pal/Binaries/Win64/ue4ss/Mods/PalboxUI", os.path.join(mods, "PalboxUI"))
    add_tree("Pal/Binaries/Win64/ue4ss/Mods/HUDLocator", os.path.join(mods, "HUDLocator"))
    return out


def list_paks(game):
    d = os.path.join(game, "Pal", "Content", "Paks", "~mods")
    if not os.path.isdir(d):
        return {}
    return {f: os.path.join(d, f) for f in sorted(os.listdir(d)) if f.lower().endswith(".pak")}


# ------------------------------------------------------------------ github api
def token():
    t = os.environ.get("GITHUB_TOKEN", "").strip()
    if not t and os.path.exists(TOKEN_FILE):
        t = open(TOKEN_FILE, encoding="utf-8").read().strip()
    return t


def api(method, url, tok, body=None, ok=(200, 201)):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + tok)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("User-Agent", "PWE-publish")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            if r.status not in ok:
                raise RuntimeError("HTTP %d: %s" % (r.status, raw[:300]))
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise RuntimeError("HTTP %d %s: %s" % (e.code, url, e.read()[:300]))


def upload_asset(upload_url, tok, name, path):
    base = upload_url.split("{")[0] + "?name=" + urllib.parse.quote(name)
    u = urllib.parse.urlparse(base)
    size = os.path.getsize(path)
    conn = http.client.HTTPSConnection(u.hostname, timeout=3600)
    conn.putrequest("POST", u.path + ("?" + u.query if u.query else ""))
    conn.putheader("Authorization", "Bearer " + tok)
    conn.putheader("Accept", "application/vnd.github+json")
    conn.putheader("User-Agent", "PWE-publish")
    conn.putheader("Content-Type", "application/octet-stream")
    conn.putheader("Content-Length", str(size))
    conn.endheaders()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                break
            conn.send(chunk)
    resp = conn.getresponse()
    body = resp.read()
    conn.close()
    if resp.status not in (200, 201):
        raise RuntimeError("upload %s failed: HTTP %d %s" % (name, resp.status, body[:300]))
    return json.loads(body)


def ensure_release(repo, tok, tag, title, body):
    r = api("GET", "https://api.github.com/repos/%s/releases/tags/%s" % (repo, tag), tok)
    if r:
        return r
    log("creating release", tag)
    return api("POST", "https://api.github.com/repos/%s/releases" % repo, tok,
               {"tag_name": tag, "name": title, "body": body, "draft": False, "prerelease": False})


def release_asset_names(repo, tok, rel_id):
    names = set()
    page = 1
    while True:
        items = api("GET", "https://api.github.com/repos/%s/releases/%d/assets?per_page=100&page=%d" % (repo, rel_id, page), tok) or []
        for a in items:
            names.add(a["name"])
        if len(items) < 100:
            break
        page += 1
    return names


def find_asset(repo, tok, rel_id, name):
    page = 1
    while True:
        items = api("GET", "https://api.github.com/repos/%s/releases/%d/assets?per_page=100&page=%d" % (repo, rel_id, page), tok) or []
        for a in items:
            if a["name"] == name:
                return a
        if len(items) < 100:
            return None
        page += 1


def delete_asset(repo, tok, asset_id):
    api("DELETE", "https://api.github.com/repos/%s/releases/assets/%d" % (repo, asset_id), tok, ok=(200, 204))


# ------------------------------------------------------------------ main
def main():
    args = sys.argv[1:]
    opt = {"no_push": False, "skip_client": False, "skip_installer": False, "paks": False, "raw_paks": False,
           "skip_release": False, "version": None, "notes": None, "paks_version": None, "raw_base": None,
           "asset_base": None, "game": GAME_DEFAULT, "archive": None, "launcher_version": None}
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--no-push":
            opt["no_push"] = True
        elif a == "--skip-client":
            opt["skip_client"] = True
        elif a == "--skip-installer":
            opt["skip_installer"] = True
        elif a == "--paks":
            opt["paks"] = True
        elif a == "--raw-paks":
            opt["raw_paks"] = True
        elif a == "--skip-release":
            opt["skip_release"] = True
        elif a in ("--version", "--notes", "--paks-version", "--raw-base", "--asset-base", "--game", "--archive", "--launcher-version"):
            opt[a[2:].replace("-", "_")] = args[i + 1]
            i += 1
        else:
            raise SystemExit("unknown arg: " + a)
        i += 1

    repo_cfg = json.load(open(os.path.join(REPO_DIR, "repo.json"), encoding="utf-8"))
    owner, name, branch = repo_cfg["owner"], repo_cfg["name"], repo_cfg["branch"]
    repo_slug = "%s/%s" % (owner, name)
    raw_base = (opt["raw_base"] or "https://raw.githubusercontent.com/%s/%s/%s/" % (owner, name, branch)).rstrip("/") + "/"

    # ---- version / notes
    ver_path = os.path.join(REPO_DIR, "VERSION")
    version = (opt["version"] or open(ver_path, encoding="utf-8").read().strip())
    if opt["version"]:
        open(ver_path, "w", encoding="utf-8").write(version)
    notes_path = os.path.join(REPO_DIR, "notes.txt")
    if opt["notes"]:
        notes = " ".join(opt["notes"].split())
        open(notes_path, "w", encoding="utf-8").write(notes + "\n")
    else:
        notes = " ".join(open(notes_path, encoding="utf-8").read().split()) if os.path.exists(notes_path) else ""

    # ---- installer sync
    if not opt["skip_installer"]:
        os.makedirs(os.path.join(REPO_DIR, "installer"), exist_ok=True)
        os.makedirs(os.path.join(REPO_DIR, "dist"), exist_ok=True)
        for f in INSTALLER_FILES:
            src = os.path.join(INSTALLER_SRC, f)
            if os.path.exists(src):
                shutil.copy2(src, os.path.join(REPO_DIR, "installer", f))
        exe = os.path.join(INSTALLER_SRC, "PWE_Setup.exe")
        if os.path.exists(exe):
            shutil.copy2(exe, os.path.join(REPO_DIR, "dist", "PWE_Setup.exe"))
        log("installer synced")

    # ---- client sync
    client_dir = os.path.join(REPO_DIR, "client")
    game = opt["game"]
    core = {}
    if not opt["skip_client"]:
        src = core_sources(game)
        os.makedirs(client_dir, exist_ok=True)
        copied = 0
        total = 0
        wanted = set()
        for rel, absp in src.items():
            dst = os.path.join(client_dir, rel.replace("/", os.sep))
            wanted.add(os.path.normcase(os.path.abspath(dst)))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if not os.path.exists(dst) or os.path.getsize(dst) != os.path.getsize(absp) or sha256_file(dst) != sha256_file(absp):
                shutil.copy2(absp, dst)
            copied += 1
            total += os.path.getsize(dst)
        removed = 0
        for dp, dn, fn in os.walk(client_dir, topdown=False):
            for f in fn:
                ap = os.path.abspath(os.path.join(dp, f))
                if os.path.normcase(ap) not in wanted:
                    os.remove(ap)
                    removed += 1
            for d in dn:
                try:
                    os.rmdir(os.path.join(dp, d))
                except OSError:
                    pass
        log("client synced: %d files, %.1f MB (stale removed: %d)" % (copied, total / 1048576.0, removed))
        core = {rel: (os.path.join(client_dir, rel.replace("/", os.sep)), os.path.getsize(absp)) for rel, absp in src.items()}
    else:
        for dp, dn, fn in os.walk(client_dir):
            for f in fn:
                ap = os.path.join(dp, f)
                rel = os.path.relpath(ap, client_dir).replace("\\", "/")
                core[rel] = (ap, os.path.getsize(ap))
        log("client kept as is: %d files" % len(core))

    # ---- paks: hash + decide version (upload happens after the first push: GitHub rejects releases in an empty repo)
    state_path = os.path.join(REPO_DIR, "paks_state.json")
    pv_path = os.path.join(REPO_DIR, "paks_version.txt")
    old_state = json.load(open(state_path, encoding="utf-8")) if os.path.exists(state_path) else {"version": 0, "files": {}}
    pv = int(open(pv_path, encoding="utf-8").read().strip()) if os.path.exists(pv_path) else 0
    pak_files = list_paks(game)
    old_z = old_state.get("zsize", {})
    old_files = old_state.get("files", {})
    pak_hashes = {}
    pak_sizes = {}
    zsize = {}
    changed = False
    if not pak_files and old_files:
        # папка ~mods сейчас недоступна (моды удалены или переустанавливаются): паки не менялись, берём прошлое состояние
        sizes = {}
        man_path = os.path.join(REPO_DIR, "manifest.txt")
        if os.path.exists(man_path):
            for l in open(man_path, encoding="utf-8").read().splitlines():
                if l.startswith("pak="):
                    p = l[4:].split("|")
                    if len(p) >= 4:
                        sizes[p[2].split("/")[-1]] = int(p[1])
        pak_hashes = dict(old_files)
        pak_sizes = {nm: sizes[nm] for nm in pak_hashes if nm in sizes}
        zsize = dict(old_z)
        if len(pak_sizes) != len(pak_hashes) or len(zsize) != len(pak_hashes):
            raise SystemExit("paks dir is missing and manifest.txt/paks_state.json are incomplete")
        log("paks dir missing/empty: reusing previous state (%d paks, paks-v%d)" % (len(pak_hashes), pv))
    else:
        log("hashing %d paks..." % len(pak_files))
        for nm, ap in pak_files.items():
            pak_hashes[nm] = sha256_file(ap)
            pak_sizes[nm] = os.path.getsize(ap)
        # zlib-compressed copies for online install (cached in .cache/pakz, reused while pak hash is unchanged)
        zdir = os.path.join(REPO_DIR, ".cache", "pakz")
        os.makedirs(zdir, exist_ok=True)
        made = 0
        for nm in sorted(pak_files):
            zp = os.path.join(zdir, nm + ".zz")
            if old_files.get(nm) == pak_hashes[nm] and nm in old_z and os.path.exists(zp) and os.path.getsize(zp) == old_z[nm]:
                zsize[nm] = old_z[nm]
                continue
            data = open(pak_files[nm], "rb").read()
            z = zlib.compress(data, 6)
            open(zp, "wb").write(z)
            zsize[nm] = len(z)
            made += 1
        log("compressed paks: %.1f MB (zlib-6; compressed now: %d, cached: %d)" % (sum(zsize.values()) / 1048576.0, made, len(zsize) - made))
        changed = opt["paks"] or (pak_hashes != old_files)
    tok = token()
    if changed:
        first = not old_files
        new_pv = int(opt["paks_version"]) if opt["paks_version"] else (pv if first else pv + 1)
        log("paks CHANGED -> paks-v%d (%d files, %.1f MB raw, %.1f MB zz)" % (new_pv, len(pak_hashes), sum(pak_sizes.values()) / 1048576.0, sum(zsize.values()) / 1048576.0))
        pv = new_pv
    else:
        log("paks unchanged (paks-v%d)" % pv)

    asset_base = (opt["asset_base"] or "https://github.com/%s/releases/download/paks-v%d" % (repo_slug, pv)).rstrip("/")

    # ---- manifest.txt
    lines = ["PWE-MANIFEST 1", "version=" + version, "game_build=%d" % GAME_BUILD,
             "game_exe_size=%d" % GAME_EXE_SIZE,
             "released=" + datetime.date.today().isoformat(), "notes=" + notes,
             "raw_base=" + raw_base, "paks_version=%d" % pv]
    exe_path = os.path.join(REPO_DIR, "dist", "PWE_Setup.exe")
    if os.path.exists(exe_path):
        lines += ["launcher_version=" + (opt["launcher_version"] or version), "launcher_size=%d" % os.path.getsize(exe_path),
                  "launcher_sha256=" + sha256_file(exe_path), "launcher_url=" + raw_base + "dist/PWE_Setup.exe"]
    for rel in sorted(core):
        ap, sz = core[rel]
        lines.append("core=%s|%d|%s" % (sha256_file(ap), sz, rel))
    for nm in sorted(pak_hashes):
        relp = "Pal/Content/Paks/~mods/" + nm
        lines.append("pak=%s|%d|%s|%s/%s" % (pak_hashes[nm], pak_sizes[nm], relp, asset_base, nm))
        lines.append("cz=%s|%d|%d|%s|%s/%s.zz" % (pak_hashes[nm], pak_sizes[nm], zsize[nm], relp, asset_base, nm))
    man_path = os.path.join(REPO_DIR, "manifest.txt")
    open(man_path, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    log("manifest.txt: %d core, %d paks (+%d cz), version %s, paks-v%d, %.1f KB" % (len(core), len(pak_hashes), len(pak_hashes), version, pv, os.path.getsize(man_path) / 1024.0))

    if opt["no_push"]:
        if changed:
            open(pv_path, "w", encoding="utf-8").write(str(pv))
            json.dump({"version": pv, "files": pak_hashes, "zsize": zsize}, open(state_path, "w", encoding="utf-8"), indent=1, sort_keys=True)
        log("--no-push: skipping git commit/push and asset upload")
        return

    # ---- git commit + push (first, so the repo is non-empty)
    if not tok:
        raise SystemExit("GITHUB_TOKEN missing (env or %s)" % TOKEN_FILE)
    subprocess.run(["git", "-C", REPO_DIR, "add", "-A"], check=True)
    st = subprocess.run(["git", "-C", REPO_DIR, "status", "--porcelain"], capture_output=True, text=True).stdout.strip()
    if st:
        msg = "release v%s: %s" % (version, notes or "update")
        subprocess.run(["git", "-C", REPO_DIR, "commit", "-m", msg], check=True)
        log("committed:", msg)
    else:
        log("git: nothing to commit")
    push_url = "https://x-access-token:%s@github.com/%s.git" % (tok, repo_slug)
    r = subprocess.run(["git", "-C", REPO_DIR, "push", push_url, "HEAD:" + branch], capture_output=True, text=True)
    if r.returncode != 0:
        err = (r.stderr or "").replace(tok, "***")
        raise SystemExit("git push failed: " + err[-600:])
    log("pushed to %s (%s)" % (repo_slug, branch))

    # ---- pak assets upload (idempotent: skips assets that already exist in the release)
    rel = ensure_release(repo_slug, tok, "paks-v%d" % pv, "Paks v%d" % pv,
                         "Пак-моды клиента Palworld Extended, версия паков %d. Файлы .zz — те же паки, сжатые zlib (для онлайн-установки лаунчером)." % pv)
    have = release_asset_names(repo_slug, tok, rel["id"])
    need = []
    for nm in sorted(pak_files):
        if nm + ".zz" not in have:
            need.append((nm + ".zz", os.path.join(zdir, nm + ".zz")))
        if opt["raw_paks"] and nm not in have:
            need.append((nm, pak_files[nm]))
    if need:
        tot = sum(os.path.getsize(ap) for _, ap in need)
        log("uploading %d asset(s) to paks-v%d (%.1f MB)" % (len(need), pv, tot / 1048576.0))
        for i, (an, ap) in enumerate(need):
            upload_asset(rel["upload_url"], tok, an, ap)
            log("  uploaded %3d/%d  %s (%.1f MB)" % (i + 1, len(need), an, os.path.getsize(ap) / 1048576.0))
    else:
        log("release paks-v%d already has all assets" % pv)
    open(pv_path, "w", encoding="utf-8").write(str(pv))
    json.dump({"version": pv, "files": pak_hashes, "zsize": zsize}, open(state_path, "w", encoding="utf-8"), indent=1, sort_keys=True)

    # ---- launcher release v<version>: PWE_Setup.exe (+ offline archive when --archive is given)
    if not opt["skip_release"]:
        ltag = "v" + version
        lrel = ensure_release(repo_slug, tok, ltag, "Palworld Extended v" + version, notes or ("Palworld Extended v" + version))
        if os.path.exists(exe_path):
            old = find_asset(repo_slug, tok, lrel["id"], "PWE_Setup.exe")
            if old:
                delete_asset(repo_slug, tok, old["id"])
            upload_asset(lrel["upload_url"], tok, "PWE_Setup.exe", exe_path)
            log("release %s: uploaded PWE_Setup.exe (%.1f KB)" % (ltag, os.path.getsize(exe_path) / 1024.0))
        arch = opt["archive"]
        if arch and os.path.exists(arch):
            if find_asset(repo_slug, tok, lrel["id"], ARCHIVE_ASSET):
                log("release %s: offline archive already present, skip" % ltag)
            else:
                log("release %s: uploading offline archive %s (%.2f GB)..." % (ltag, os.path.basename(arch), os.path.getsize(arch) / 1073741824.0))
                upload_asset(lrel["upload_url"], tok, ARCHIVE_ASSET, arch)
                log("release %s: offline archive uploaded" % ltag)
    log("DONE: v%s, paks-v%d" % (version, pv))


if __name__ == "__main__":
    main()
