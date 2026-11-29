#!/usr/bin/env bash
# Rebuild D51_bundle/ from this repo: join split parts, verify SHA256, clone bundles, unpack big repos.
# Usage: bash tools/rebuild.sh [target_dir]   (default: ./D51_bundle)
# Needs: bash, git, tar, sha256sum (Git Bash on Windows has all of them).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/D51_bundle}"
WORK="$OUT/.work"
mkdir -p "$OUT/repos" "$OUT/big" "$WORK"
cd "$ROOT"

echo "== 1/4 join parts"
for first in bundles/*.part-aa big/*.part-aa; do
  [ -e "$first" ] || continue
  base="${first%.part-aa}"
  mkdir -p "$WORK/$(dirname "$base")"
  cat "$base".part-* > "$WORK/$base"
  echo "joined $base"
done
for f in bundles/*.bundle; do
  mkdir -p "$WORK/bundles"; cp "$f" "$WORK/$f"
done

echo "== 2/4 verify SHA256SUMS"
( cd "$WORK" && sha256sum -c "$ROOT/SHA256SUMS" ) || { echo "CHECKSUM FAILED - re-download the failing file"; exit 1; }

echo "== 3/4 clone bundles into $OUT/repos"
for b in "$WORK"/bundles/*.bundle; do
  name="$(basename "$b" .bundle)"
  [ "$name" = "servo_mvp_github_full-history" ] && name="servo_mvp_github"
  dest="$OUT/repos/$name"
  if [ -d "$dest/.git" ]; then echo "skip $name (exists)"; continue; fi
  git clone -q "$b" "$dest"
  # make every remote branch a local branch too, so 'git branch' shows them all
  ( cd "$dest" && for r in $(git for-each-ref --format='%(refname:short)' refs/remotes/origin | grep -v -E '^origin(/HEAD)?$'); do
      l="${r#origin/}"; git show-ref -q --verify "refs/heads/$l" || git branch -q --track "$l" "$r" 2>/dev/null || true; done )
  echo "cloned $name ($(git -C "$dest" rev-list --all --count) commits, $(git -C "$dest" tag | wc -l) tags)"
done

echo "== 4/4 unpack big shallow repos into $OUT/big"
for t in "$WORK"/big/*.tar; do
  tar -xf "$t" -C "$OUT/big"
  echo "unpacked $(basename "$t" .tar)"
done
cp -r docs extracts changelogs vscode "$OUT/"
cp D51_HANDOFF_COMPLETE.md "$OUT/"
rm -rf "$WORK"
echo "DONE -> $OUT"
