#!/usr/bin/env bash
# publish-hf.sh — mirror the .deb pool to a Hugging Face repo (pool/main/...).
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

echo "==> Publishing .deb pool to Hugging Face ($HF_REPO_TYPE:$HF_REPO)..."
hf upload "$HF_REPO" "$ROOT/docs/pool" pool \
  --repo-type "$HF_REPO_TYPE" \
  --commit-message "chore: update packages"
echo "==> Hugging Face publish complete."
