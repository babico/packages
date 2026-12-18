#!/usr/bin/env python3
"""Build & upload historical codex-cli .debs from tracked release packages (batched)."""
import concurrent.futures
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request

from huggingface_hub import CommitOperationAdd, HfApi

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = "codex-cli"
LETTER = "c"
HF_REPO = os.environ.get("HF_REPO", "babico/packages")
HF_REPO_TYPE = os.environ.get("HF_REPO_TYPE", "dataset")
WORKERS = int(os.environ.get("WORKERS", "2"))
BATCH_FILES = int(os.environ.get("BATCH_FILES", "20"))
SLEEP_429 = float(os.environ.get("SLEEP_429", "900"))
TEMPLATE = ROOT / ".github" / "build" / APP / "control.tmpl"


def render_control(version, arch):
    cfg = {}
    for line in (ROOT / ".github" / "build" / APP / "config.yml").read_text().splitlines():
        if ":" in line and not line.strip().startswith("#"):
            k, v = line.split(":", 1)
            cfg[k.strip()] = v.strip().strip("\"'")
    text = TEMPLATE.read_text()
    values = {
        "${PACKAGE}": cfg.get("name", APP),
        "${VERSION}": version,
        "${ARCH}": arch,
        "${MAINTAINER}": cfg.get("maintainer", "Personal Packages <hello@babico.name.tr>"),
        "${HOMEPAGE}": cfg.get("homepage", ""),
        "${DESCRIPTION}": cfg.get("description", ""),
    }
    for k, v in values.items():
        text = text.replace(k, v)
    return text


def is_rate_limit(exc):
    text = str(exc).lower()
    return "429" in text or "rate limit" in text


def retry_sleep(exc, attempt):
    if is_rate_limit(exc):
        print(f"    [rate-limit] sleeping {SLEEP_429:.0f}s before retry", flush=True)
        time.sleep(SLEEP_429)
        return
    time.sleep(min(60, 2 * (attempt + 1)))


def download(url, dest):
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "packages-backfill"})
            with urllib.request.urlopen(req, timeout=600) as r, open(dest, "wb") as f:
                while True:
                    chunk = r.read(1024 * 1024)
                    if not chunk:
                        break
                    f.write(chunk)
            return
        except Exception:
            if attempt == 3:
                raise
            time.sleep(2 * (attempt + 1))


def commit_batch(api, batch):
    attempt = 0
    while True:
        ops = [CommitOperationAdd(path_in_repo=p, path_or_fileobj=local) for p, local in batch]
        try:
            api.create_commit(
                repo_id=HF_REPO,
                repo_type=HF_REPO_TYPE,
                operations=ops,
                commit_message=f"chore: backfill {len(ops)} codex-cli deb(s)",
            )
            return
        except Exception as exc:
            if is_rate_limit(exc):
                retry_sleep(exc, attempt)
                continue
            attempt += 1
            if attempt >= 8:
                raise
            retry_sleep(exc, attempt)


def build_one(task, outdir):
    version, arch, url, name, hf_path = task
    tmp = tempfile.mkdtemp(prefix="codex-cli-build-", dir=outdir)
    try:
        archive = os.path.join(tmp, "pkg.tar.gz")
        download(url, archive)
        src = os.path.join(tmp, "src")
        os.makedirs(src)
        with tarfile.open(archive, "r:gz") as tf:
            members = tf.getmembers()
            is_pkg = any(m.name in ("bin/codex", "./bin/codex") for m in members)
            if is_pkg:
                tf.extractall(src, filter="tar")
                pkg_src = src
                if not os.path.isdir(os.path.join(pkg_src, "bin")):
                    subs = [p for p in pathlib.Path(pkg_src).iterdir() if p.is_dir()]
                    if len(subs) == 1 and (subs[0] / "bin").is_dir():
                        pkg_src = str(subs[0])
                root = os.path.join(tmp, "debroot")
                os.makedirs(os.path.join(root, "DEBIAN"))
                os.makedirs(os.path.join(root, "opt"))
                os.makedirs(os.path.join(root, "usr", "bin"))
                shutil.copytree(pkg_src, os.path.join(root, "opt", "codex"), symlinks=True)
                for link in ("codex", "codex-code-mode-host"):
                    if os.path.exists(os.path.join(root, "opt", "codex", "bin", link)):
                        os.symlink(f"/opt/codex/bin/{link}", os.path.join(root, "usr", "bin", link))
            else:
                tf.extractall(src, filter="tar")
                binary = None
                for path in pathlib.Path(src).rglob("*"):
                    if path.is_file() and path.stat().st_size > 10_000_000:
                        binary = path
                        break
                if binary is None:
                    raise RuntimeError(f"no binary found in {url}")
                root = os.path.join(tmp, "debroot")
                os.makedirs(os.path.join(root, "DEBIAN"))
                os.makedirs(os.path.join(root, "usr", "bin"))
                shutil.copy2(binary, os.path.join(root, "usr", "bin", "codex"))
                os.chmod(os.path.join(root, "usr", "bin", "codex"), 0o755)
        (pathlib.Path(root) / "DEBIAN" / "control").write_text(render_control(version, arch))
        out = os.path.join(tmp, "out.deb")
        subprocess.run(
            ["dpkg-deb", "--build", "--root-owner-group", "-Zxz", "-z1", root, out],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        )
        dest = os.path.join(outdir, f"{version}_{arch}.deb")
        os.replace(out, dest)
        return version, arch, os.path.getsize(dest), dest
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    tracked = json.loads((ROOT / "tracked" / f"{APP}.json").read_text())
    api = HfApi()
    have = {s.rfilename for s in api.dataset_info(HF_REPO).siblings}
    tasks = []
    for entry in tracked:
        v = entry["version"]
        for arch in ("amd64", "arm64"):
            candidates = [
                a for a in entry.get("assets", [])
                if a.get("os") == "linux" and a.get("cpu") == arch and a["name"].endswith(".tar.gz")
            ]
            if not candidates:
                continue
            candidates.sort(key=lambda a: (0 if a["name"].startswith("codex-package-") else 1, a["name"]))
            asset = candidates[0]
            hf_path = f"pool/main/{LETTER}/{APP}/{APP}_{v}_{arch}.deb"
            if hf_path in have:
                continue
            tasks.append((v, arch, asset["url"], asset["name"], hf_path))
    print(f"[{APP}] missing builds: {len(tasks)}", flush=True)
    done = 0
    failed = []
    for start in range(0, len(tasks), BATCH_FILES):
        chunk = tasks[start:start + BATCH_FILES]
        batch_dir = tempfile.mkdtemp(prefix="hf-batch-", dir="/home/babico/.cache/opencode/tmp")
        built = []
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(WORKERS, len(chunk))) as ex:
                futs = {ex.submit(build_one, t, batch_dir): t for t in chunk}
                for fut in concurrent.futures.as_completed(futs):
                    t = futs[fut]
                    try:
                        v, arch, size, local = fut.result()
                        built.append((t[4], local, v, arch, size))
                    except Exception as exc:
                        failed.append((t, str(exc)))
                        print(f"[{APP}] FAIL {t[0]} {t[1]}: {exc}", flush=True)
            if built:
                commit_batch(api, [(hf_path, local) for hf_path, local, *_ in built])
                done += len(built)
                last = built[-1]
                print(f"[{APP}] uploaded {last[2]} {last[3]} ({last[4]//1024//1024} MB) [{done}/{len(tasks)}]", flush=True)
        finally:
            shutil.rmtree(batch_dir, ignore_errors=True)
    print(f"[{APP}] DONE uploaded={done} failed={len(failed)}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
