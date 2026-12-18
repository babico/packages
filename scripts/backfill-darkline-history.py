#!/usr/bin/env python3
"""Backfill tracked/darkline.json from Darkline's public release workflow logs.

Darkline publishes rolling dev builds to Anomaly's release service. The
channel manifest (dev.json) only points at the current release, while older
files remain downloadable forever at:

    https://anoma.ly/release/darkline/files/<sha256>/<filename>

The GitHub Actions "Publish release" job logs contain every uploaded file's
name, size and sha256, plus the publish timestamp. Parse those logs for every
successful release workflow run to reconstruct the version history without
re-downloading build artifacts.
"""
import concurrent.futures
import datetime as dt
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
TRACK = ROOT / "tracked" / "darkline.json"
REPO = "anomalyco/darkline"
WORKFLOW = "release.yml"
BASE_URL = "https://anoma.ly/release/darkline/files"

LINE_RE = re.compile(r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.\d+)?Z\s+(.*)$")
UPLOAD_RE = re.compile(r"release: uploaded (.+?) \((\d+) bytes, ([0-9a-f]{64})\)")
STORED_RE = re.compile(r"release: already stored: (.+?) \(([0-9a-f]{64})\)")
PUBLISH_RE = re.compile(r"release: published darkline/desktop/dev (0\.0\.0-dev-\d+)\b")

# filename -> (os, cpu)
def classify(filename):
    m = re.match(r"^darkline-(0\.0\.0-dev-(\d+))-linux-(x64|arm64)\.deb$", filename)
    if m:
        return "linux", ("amd64" if m.group(3) == "x64" else "arm64")
    m = re.match(r"^Darkline-(0\.0\.0-dev-(\d+))-macos-universal\.dmg$", filename)
    if m:
        return "macos", "universal"
    m = re.match(r"^darkline-setup-(0\.0\.0-dev-(\d+))-windows-(x64|arm64)\.exe$", filename)
    if m:
        return "windows", ("amd64" if m.group(3) == "x64" else "arm64")
    return None, None


def gh_token():
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        return token
    try:
        return subprocess.check_output(["gh", "auth", "token"], text=True).strip()
    except Exception as exc:
        raise SystemExit(f"GitHub token unavailable: {exc}")


class StripAuthOnRedirect(urllib.request.HTTPRedirectHandler):
    """GitHub's log endpoint redirects to a signed blob URL that rejects an
    Authorization header, so drop it when following cross-host redirects."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None:
            new.remove_header("Authorization")
        return new


_opener = urllib.request.build_opener(StripAuthOnRedirect)


def api_get(url, token, accept="application/vnd.github+json", raw=False):
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": accept,
            "User-Agent": "packages-backfill",
        },
    )
    with _opener.open(req, timeout=120) as resp:
        data = resp.read()
    return data if raw else json.loads(data)


def release_runs(token):
    runs = []
    page = 1
    while True:
        data = api_get(
            f"https://api.github.com/repos/{REPO}/actions/workflows/{WORKFLOW}"
            f"/runs?per_page=100&page={page}",
            token,
        )
        batch = data.get("workflow_runs", [])
        runs.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return [r for r in runs if r.get("conclusion") == "success"]


def publish_log(run_id, token):
    jobs = api_get(
        f"https://api.github.com/repos/{REPO}/actions/runs/{run_id}/jobs?per_page=100",
        token,
    ).get("jobs", [])
    job = next(
        (j for j in jobs if j.get("name") == "Publish release" and j.get("conclusion") == "success"),
        None,
    )
    if not job:
        return ""
    text = api_get(
        f"https://api.github.com/repos/{REPO}/actions/jobs/{job['id']}/logs",
        token,
        accept="*/*",
        raw=True,
    )
    return text.decode("utf-8", errors="replace")


def parse_log(text):
    releases = {}
    for line in text.splitlines():
        lm = LINE_RE.match(line.strip())
        if not lm:
            continue
        ts, rest = lm.group(1) + "Z", lm.group(2)
        um = UPLOAD_RE.search(rest)
        if um:
            filename, size, sha = um.group(1), int(um.group(2)), um.group(3)
            os_name, cpu = classify(filename)
            if not os_name:
                continue
            vm = re.search(r"(0\.0\.0-dev-(\d+))", filename)
            if not vm:
                continue
            version = f"0.0.0~dev.{vm.group(2)}-1"
            rec = releases.setdefault(version, {"assets": [], "published": None})
            rec["assets"].append(
                {
                    "os": os_name,
                    "cpu": cpu,
                    "url": f"{BASE_URL}/{sha}/{filename}",
                    "name": filename,
                }
            )
            continue
        sm = STORED_RE.search(rest)
        if sm:
            filename, sha = sm.group(1), sm.group(2)
            os_name, cpu = classify(filename)
            if not os_name:
                continue
            vm = re.search(r"(0\.0\.0-dev-(\d+))", filename)
            if not vm:
                continue
            version = f"0.0.0~dev.{vm.group(2)}-1"
            rec = releases.setdefault(version, {"assets": [], "published": None})
            rec["assets"].append(
                {
                    "os": os_name,
                    "cpu": cpu,
                    "url": f"{BASE_URL}/{sha}/{filename}",
                    "name": filename,
                }
            )
            continue
        pm = PUBLISH_RE.search(rest)
        if pm:
            release = pm.group(1)
            num = release.rsplit("-", 1)[-1]
            version = f"0.0.0~dev.{num}-1"
            releases.setdefault(version, {"assets": [], "published": None})["published"] = ts
    return releases


def dedupe_assets(assets):
    seen = set()
    out = []
    for a in assets:
        key = (a["os"], a["cpu"], a["url"])
        if key in seen:
            continue
        seen.add(key)
        out.append(a)
    # Stable, platform-ordered asset list.
    order = {"linux": 0, "macos": 1, "windows": 2}
    out.sort(key=lambda a: (order.get(a["os"], 9), a["cpu"]))
    return out


def sort_key(entry):
    v = entry.get("version", "")
    parts = [int(p) if p.isdigit() else 0 for p in v.replace("-", ".").split(".")]
    return (parts, v)


def main():
    token = gh_token()
    runs = release_runs(token)
    print(f"[darkline] successful release runs: {len(runs)}", flush=True)
    releases = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        futs = {ex.submit(publish_log, r["id"], token): r for r in runs}
        for fut in concurrent.futures.as_completed(futs):
            run = futs[fut]
            try:
                parsed = parse_log(fut.result())
            except Exception as exc:
                print(f"  [warn] run {run.get('run_number')} log failed: {exc}", flush=True)
                continue
            for version, rec in parsed.items():
                if not rec.get("assets"):
                    continue
                target = releases.setdefault(version, {"assets": [], "published": None})
                target["assets"].extend(rec["assets"])
                if rec.get("published") and not target.get("published"):
                    target["published"] = rec["published"]
    print(f"[darkline] discovered {len(releases)} published version(s)", flush=True)

    existing = json.loads(TRACK.read_text()) if TRACK.exists() else []
    by_version = {e["version"]: e for e in existing}
    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    added = 0
    for version, rec in releases.items():
        if version in by_version:
            continue
        assets = dedupe_assets(rec["assets"])
        if not any(a["os"] == "linux" for a in assets):
            continue
        cpu_order = {"amd64": 0, "arm64": 1}
        archs = sorted({a["cpu"] for a in assets if a["os"] == "linux"}, key=lambda c: cpu_order.get(c, 9))
        entry = {
            "version": version,
            "released_at": rec.get("published") or "",
            "added_at": now,
            "archs": archs,
            "assets": assets,
        }
        by_version[version] = entry
        added += 1
    entries = sorted(by_version.values(), key=sort_key, reverse=True)
    TRACK.write_text(json.dumps(entries, indent=2) + "\n")
    print(f"[darkline] wrote {len(entries)} entries (+{added})", flush=True)


if __name__ == "__main__":
    main()
