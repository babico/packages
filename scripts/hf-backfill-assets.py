#!/usr/bin/env python3
"""Backfill tracked version-pinned .deb assets from tracked/<app>.json to HF.

For apps whose historical binaries are available at fixed URLs in tracked
metadata (ChatGPT's versioned APT pool, Darkline's sha256-addressed release
service files), stream each missing .deb into an anonymous temporary file and
commit batches to the Hugging Face dataset pool. Anonymous temp files avoid
leaving multi-hundred-MB scratch files behind on disk.

Usage: hf-backfill-assets.py <app> [--dry-run] [--versions v1,v2]
"""
import concurrent.futures
import json
import os
import pathlib
import sys
import tempfile
import time
import urllib.request

from huggingface_hub import CommitOperationAdd, HfApi

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD_DIR = ROOT / ".github" / "build"
TRACK_DIR = ROOT / "tracked"
HF_REPO = os.environ.get("HF_REPO", "babico/packages")
HF_REPO_TYPE = os.environ.get("HF_REPO_TYPE", "dataset")
BATCH_FILES = int(os.environ.get("BATCH_FILES", "4"))
DL_WORKERS = int(os.environ.get("DL_WORKERS", "2"))
SLEEP_429 = float(os.environ.get("SLEEP_429", "600"))
TMP_DIR = os.environ.get("TMPDIR", "/home/babico/.cache/opencode/tmp")


def yget(path, key):
    text = pathlib.Path(path).read_text()
    for line in text.splitlines():
        s = line.strip()
        if not s or s.startswith("#") or s.startswith("-") or ":" not in s:
            continue
        k, v = s.split(":", 1)
        if k.strip() != key:
            continue
        v = v.strip()
        if "#" in v and v[0] not in "\"'":
            v = v.split("#", 1)[0].strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        return v
    return ""


def product_dir(app):
    return "mattermost" if app == "mattermost-desktop" else app


def is_rate_limit(exc):
    text = str(exc).lower()
    return "429" in text or "rate limit" in text


def retry_sleep(exc, attempt):
    if is_rate_limit(exc):
        print(f"    [rate-limit] sleeping {SLEEP_429:.0f}s before retry", flush=True)
        time.sleep(SLEEP_429)
        return
    time.sleep(min(60, 2 * (attempt + 1)))


def fetch_to_temp(url):
    last = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "packages-backfill"})
            f = tempfile.TemporaryFile(dir=TMP_DIR)
            with urllib.request.urlopen(req, timeout=300) as r:
                first = True
                while True:
                    chunk = r.read(1024 * 1024)
                    if not chunk:
                        break
                    if first:
                        if not chunk.startswith(b"!<arch>\n"):
                            f.close()
                            raise RuntimeError(f"not a deb archive: {url}")
                        first = False
                    f.write(chunk)
            if f.tell() == 0:
                f.close()
                raise RuntimeError(f"empty download: {url}")
            f.seek(0)
            return f
        except Exception as exc:
            last = exc
            if attempt == 4:
                break
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"failed to download {url}: {last}")


def commit_batch(api, batch):
    attempt = 0
    while True:
        ops = [
            CommitOperationAdd(path_in_repo=path, path_or_fileobj=f)
            for path, f, _url in batch
        ]
        try:
            api.create_commit(
                repo_id=HF_REPO,
                repo_type=HF_REPO_TYPE,
                operations=ops,
                commit_message=f"chore: backfill {len(ops)} deb(s)",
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


def main():
    args = sys.argv[1:]
    if not args:
        print("usage: hf-backfill-assets.py <app> [--dry-run] [--versions v1,v2]", file=sys.stderr)
        return 2
    app = args[0]
    dry = "--dry-run" in args
    only_versions = None
    if "--versions" in args:
        only_versions = set(args[args.index("--versions") + 1].split(","))

    pdir = product_dir(app)
    pool_letter = yget(BUILD_DIR / pdir / "config.yml", "pool_letter")
    tracked = json.loads((TRACK_DIR / f"{app}.json").read_text())
    if only_versions is not None:
        tracked = [e for e in tracked if e["version"] in only_versions]

    api = HfApi()
    have = {s.rfilename for s in api.dataset_info(HF_REPO).siblings}
    tasks = []
    for entry in tracked:
        version = entry["version"]
        for arch in ("amd64", "arm64"):
            asset = next(
                (
                    a
                    for a in entry.get("assets", [])
                    if a.get("os") == "linux"
                    and a.get("cpu") == arch
                    and str(a.get("name", "")).endswith(".deb")
                    and str(a.get("url", "")).startswith("http")
                ),
                None,
            )
            if not asset:
                continue
            hf_path = f"pool/main/{pool_letter}/{app}/{app}_{version}_{arch}.deb"
            if hf_path in have:
                continue
            tasks.append((hf_path, asset["url"], version, arch))
    print(f"[{app}] tracked={len(tracked)} missing-on-hf={len(tasks)}", flush=True)
    if dry:
        for path, url, _v, _a in tasks[:30]:
            print(" PLAN", path, "<-", url)
        return 0

    done = 0
    failed = []
    for start in range(0, len(tasks), BATCH_FILES):
        chunk = tasks[start:start + BATCH_FILES]
        batch = []
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(DL_WORKERS, len(chunk))) as ex:
                futs = {ex.submit(fetch_to_temp, url): (path, url, version) for path, url, version, _a in chunk}
                for fut in concurrent.futures.as_completed(futs):
                    path, url, version = futs[fut]
                    try:
                        f = fut.result()
                        batch.append((path, f, url))
                    except Exception as exc:
                        failed.append((path, url, str(exc)))
                        print(f"[{app}] FAIL {path}: {exc}", flush=True)
            if batch:
                attempt = 0
                while True:
                    try:
                        commit_batch(api, batch)
                        break
                    except Exception as exc:
                        attempt += 1
                        if attempt >= 5:
                            raise
                        retry_sleep(exc, attempt)
                done += len(batch)
                print(f"[{app}] uploaded {done}/{len(tasks)} ({batch[-1][0]})", flush=True)
        finally:
            for _path, f, _url in batch:
                f.close()
    print(f"[{app}] DONE uploaded={done} failed={len(failed)}", flush=True)
    for f in failed[:20]:
        print("  FAILED", *f, flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
