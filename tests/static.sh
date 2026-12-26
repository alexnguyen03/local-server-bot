#!/usr/bin/env bash
# End-to-end check of BUILD_MODE=static against a throwaway repo and web root. Run: bash tests/static.sh
set -euo pipefail
SRC="$(cd "$(dirname "$0")/../src/bin" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export DEVOPS_ROOT="$T/devops" GH_GIT_BASE="file://$T/git"
BIN="$DEVOPS_ROOT/bin"; mkdir -p "$BIN"; install -m 755 "$SRC"/* "$BIN"   # same modes as ops/install.sh
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
repo="$T/git/me/site.git"; web="$T/www/site"; svc="$DEVOPS_ROOT/prod/site"
mkdir -p "$repo" "$svc"
echo prod/site > "$DEVOPS_ROOT/bot.allow"
echo 'GHCR_PAT=topsecret' > "$DEVOPS_ROOT/prod/.secrets"; chmod 600 "$DEVOPS_ROOT/prod/.secrets"
config() { printf 'BUILD_MODE=static\nGH_REPO=me/site\nBUILD_BRANCH=main\nSTATIC_DIR=public\nWEB_ROOT=%s\n' "$web" > "$svc/service.env"; printf '%s\n' "$@" >> "$svc/service.env"; }
push()   { mkdir -p "$repo/public"; echo "$1" > "$repo/public/index.html"; git -C "$repo" add -A; git -C "$repo" commit -qm "$1"; }
bot()    { out="$(bash "$BIN/deploy-bot" "deploy prod site ${1:-}" 2>&1)" && rc=0 || rc=$?; }
check()  { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc)"; echo "$out"; exit 1; fi; }
live()   { cat "$web/current/index.html"; }

git -C "$repo" init -q -b main; git -C "$repo" config uploadpack.allowAnySHA1InWant true
config; push v1

bot dry;   check "dry run publishes nothing"        '[ $rc = 0 ] && [ ! -e "$web" ]'
bot;       check "first deploy goes live"           '[ $rc = 0 ] && [ "$(live)" = v1 ]'
bot;       check "unchanged commit is skipped"      '[ $rc = 0 ] && [[ "$out" == *"use --force"* ]]'
first="$(git -C "$repo" rev-parse HEAD)"
push v2; bot;      check "new commit goes live"     '[ $rc = 0 ] && [ "$(live)" = v2 ]'
bot "$first";      check "pinned commit rolls back" '[ $rc = 0 ] && [ "$(live)" = v1 ]'

config 'BUILD_CMD="echo built-\${GHCR_PAT:-nosecret} > public/index.html"'
bot force; check "BUILD_CMD runs without the tokens" '[ $rc = 0 ] && [ "$(live)" = built-nosecret ]'
config 'BUILD_CMD="false"'
bot force; check "failed build keeps the live site"  '[ $rc = 20 ] && [ "$(live)" = built-nosecret ]'
config 'BUILD_CMD="rm public/index.html"'
bot force; check "output without index.html is refused" '[ $rc = 20 ] && [ "$(live)" = built-nosecret ]'
config 'HEALTH_URL=http://127.0.0.1:1/'
bot force; check "failed health check rolls back"    '[ $rc = 24 ] && [ "$(live)" = built-nosecret ]'
config 'STATIC_DIR=../..'
bot force; check "STATIC_DIR can't leave the repo"   '[ $rc = 78 ]'
config 'WEB_ROOT="/var/www/x;id"'
bot force; check "unsafe WEB_ROOT is rejected"       '[ $rc = 78 ]'

config; bot force; bot force
check "only 3 releases are kept"                     '[ $rc = 0 ] && [ "$(ls "$web/releases" | wc -l)" = 3 ] && [ "$(live)" = v2 ]'
rm "$web/current"; mkdir "$web/current"; echo mine > "$web/current/index.html"
bot force; check "a real 'current' folder is never overwritten" '[ $rc = 23 ] && [ "$(live)" = mine ]'
out="$(bash "$BIN/deploy-bot" "doctor prod" 2>&1)" && rc=0 || rc=$?
check "doctor doesn't ask for Dockhand settings"     '[ $rc = 0 ] && [[ "$out" == *"ok (all required"* ]]'
echo "all passed"
