#!/usr/bin/env bash
# publish-hf.sh — publish the APT repo (pool, dists and key) to Hugging Face.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HF_REPO="${HF_REPO:-}"
HF_REPO_TYPE="${HF_REPO_TYPE:-dataset}"

if [ -z "$HF_REPO" ]; then
  echo "HF_REPO is not set — skipping Hugging Face publish"
  exit 0
fi

if [ -z "${HF_TOKEN:-}" ] && ! hf auth whoami >/dev/null 2>&1; then
  echo "HF_TOKEN is not configured — skipping Hugging Face publish"
  exit 0
fi

if ! command -v hf >/dev/null 2>&1; then
  if [ -x "$HOME/.local/bin/hf" ]; then
    export PATH="$HOME/.local/bin:$PATH"
  else
    echo "hf CLI is not installed" >&2
    exit 1
  fi
fi

echo "==> Publishing APT repo to Hugging Face ($HF_REPO_TYPE:$HF_REPO)..."
hf upload "$HF_REPO" "$ROOT/docs/pool" pool \
  --repo-type "$HF_REPO_TYPE" \
  --commit-message "chore: update packages"
hf upload "$HF_REPO" "$ROOT/docs/dists" dists \
  --repo-type "$HF_REPO_TYPE" \
  --commit-message "chore: update packages"
if [ -f "$ROOT/docs/apt-repo.gpg" ]; then
  hf upload "$HF_REPO" "$ROOT/docs/apt-repo.gpg" apt-repo.gpg \
    --repo-type "$HF_REPO_TYPE" \
    --commit-message "chore: update packages"
fi
echo "==> Hugging Face publish complete."
