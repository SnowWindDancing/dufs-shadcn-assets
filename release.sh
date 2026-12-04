#!/usr/bin/env bash
# Create a GitHub release with a one-time fine-grained token.
#
# Usage:
#   ./release.sh v2.2.1              # tag must exist or will be created, notes auto-generated
#   ./release.sh v2.2.1 NOTES.md     # use custom release notes
#
# Token (never stored on disk):
#   GH_TOKEN=github_pat_xxx ./release.sh v2.2.1
#   # or omit it and the script prompts with hidden input
#
# Create the token at:
#   https://github.com/settings/personal-access-tokens/new
#   - Repository access: Only select repositories -> this repo
#   - Permissions -> Repository permissions -> Contents: Read and write
#   - Expiration: 1-7 days
# Delete the token right after the release is published.
#
# Env overrides:
#   GH_REPO=SnowWindDancing/dufs-shadcn-assets
#   GH_REMOTE=fork

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

VERSION="${1:-}"
NOTES_FILE="${2:-}"
REPO="${GH_REPO:-SnowWindDancing/dufs-shadcn-assets}"
REMOTE="${GH_REMOTE:-fork}"

info() { printf '\033[36m[release]\033[0m %s\n' "$*"; }
ok()   { printf '\033[32m[release]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[release]\033[0m %s\n' "$*" >&2; exit 1; }

[[ -n "$VERSION" ]] || die "usage: $0 vX.Y.Z [notes.md]"
[[ "$VERSION" == v* ]] || VERSION="v$VERSION"
command -v curl >/dev/null || die "curl not found"
command -v python3 >/dev/null || die "python3 not found"

# Do not silently release when there are uncommitted changes.
if [[ -n "$(git status --porcelain)" ]]; then
  die "working tree is not clean; commit or stash changes first"
fi

if [[ -z "${GH_TOKEN:-}" ]]; then
  [[ -t 0 ]] || die "GH_TOKEN is not set and stdin is not a terminal"
  read -rsp "GitHub fine-grained token (input hidden): " GH_TOKEN
  echo
fi
[[ -n "$GH_TOKEN" ]] || die "empty token"
export GH_TOKEN

# Tag locally if needed, then push the tag.
if ! git rev-parse -q --verify "refs/tags/$VERSION" >/dev/null; then
  info "creating tag $VERSION"
  git tag -a "$VERSION" -m "$VERSION"
fi
if ! git ls-remote --tags "$REMOTE" "refs/tags/$VERSION" | grep -q .; then
  info "pushing tag $VERSION to $REMOTE"
  git push "$REMOTE" "$VERSION"
fi

export VERSION NOTES_FILE REPO
python3 - <<'PY'
import json, os
version = os.environ["VERSION"]
notes_file = os.environ.get("NOTES_FILE") or ""
payload = {
    "tag_name": version,
    "name": version,
    "draft": False,
    "prerelease": False,
}
if notes_file:
    with open(notes_file, encoding="utf-8") as f:
        payload["body"] = f.read()
    payload["generate_release_notes"] = False
else:
    payload["generate_release_notes"] = True
json.dump(payload, open("/tmp/opencode/release_payload.json", "w"), ensure_ascii=False)
PY

info "creating release $VERSION on $REPO"
http_code=$(curl -sS -o /tmp/opencode/release_result.json -w '%{http_code}' \
  -X POST \
  -H "Authorization: Bearer $GH_TOKEN" \
  -H 'Accept: application/vnd.github+json' \
  -H 'X-GitHub-Api-Version: 2022-11-28' \
  "https://api.github.com/repos/$REPO/releases" \
  --data-binary @/tmp/opencode/release_payload.json)

python3 - "$http_code" <<'PY'
import json, sys
code = sys.argv[1]
d = json.load(open("/tmp/opencode/release_result.json"))
if code == "201":
    print("\033[32m[release]\033[0m published:", d.get("html_url"))
else:
    print(f"\033[31m[release]\033[0m failed HTTP {code}: {d.get('message')}", file=sys.stderr)
    for e in d.get("errors", []) or []:
        print("  -", e, file=sys.stderr)
    sys.exit(1)
PY

unset GH_TOKEN
ok "done. Revoke the token now: https://github.com/settings/personal-access-tokens"
