#!/bin/bash
# Add a Gerrit change as a patch below patches/, see README.md.
#
#   ./add_patch.sh <Change-Id or change number>
#   ./add_patch.sh --delete <change number>
#
# Downloads the current patch set, stores it in the folder that mirrors the
# repository (patches/mediawiki/... for core, extensions and skins) and checks
# that it applies to a fresh clone of that repository on WMF_BRANCH.
# An older patch of the same change is replaced. If the change is already
# part of WMF_BRANCH, its patch is deleted instead.
# --delete removes the patch of a change without asking Gerrit.
set -euo pipefail

USAGE="usage: ./add_patch.sh <Change-Id or change number> | --delete <change number>"
cd "$(dirname "$0")"

if [ "${1:-}" = --delete ]; then
  NUMBER=${2:?$USAGE}
  [[ $NUMBER =~ ^[0-9]+$ ]] || { echo "$USAGE" >&2; exit 1; }
  FOUND=$(find patches -name "$NUMBER-*.patch")
  [ -n "$FOUND" ] || { echo "no patch for change $NUMBER below patches/" >&2; exit 1; }
  while read -r FILE; do
    rm "$FILE"
    echo "deleted $FILE"
  done <<<"$FOUND"
  exit 0
fi

CHANGE=${1:?$USAGE}

GERRIT=https://gerrit.wikimedia.org/r
UA="MaRDI4NFDI-docker-wikibase-add_patch/1.0 (https://github.com/MaRDI4NFDI/docker-wikibase)"

gerrit() {
  # Gerrit prefixes JSON answers with )]}' on the first line.
  curl -fsS -A "$UA" "$GERRIT/$1" | tail -n +2
}

CHANGES=$(gerrit "changes/?q=change:$CHANGE+branch:master&o=CURRENT_REVISION")
[ "$(jq length <<<"$CHANGES")" = 1 ] ||
  { echo "expected exactly one change $CHANGE on master, got: $(jq -c 'map(._number)' <<<"$CHANGES")" >&2; exit 1; }

NUMBER=$(jq -r '.[0]._number' <<<"$CHANGES")
PROJECT=$(jq -r '.[0].project' <<<"$CHANGES")
SUBJECT=$(jq -r '.[0].subject' <<<"$CHANGES")
STATUS=$(jq -r '.[0].status' <<<"$CHANGES")
PATCHSET=$(jq -r '.[0].revisions[.[0].current_revision]._number' <<<"$CHANGES")

case "$PROJECT" in
mediawiki/core)
  DIR=patches/mediawiki
  REPO=https://github.com/wikimedia/mediawiki.git
  ;;
mediawiki/extensions/* | mediawiki/skins/*)
  DIR=patches/$PROJECT
  REPO=https://github.com/wikimedia/${PROJECT//\//-}.git
  ;;
*)
  echo "$PROJECT is neither core nor an extension or skin" >&2
  exit 1
  ;;
esac

SLUG=$(tr '[:upper:]' '[:lower:]' <<<"$SUBJECT" | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
if [ ${#SLUG} -gt 50 ]; then
  # Cut at a word boundary.
  SLUG=${SLUG:0:51}
  SLUG=${SLUG%-*}
fi
FILE=$DIR/$NUMBER-$SLUG.patch

mkdir -p "$DIR"
rm -f "$DIR/$NUMBER"-*.patch
curl -fsS -A "$UA" "$GERRIT/changes/$NUMBER/revisions/$PATCHSET/patch" | base64 -d >"$FILE"
echo "$FILE: $PROJECT change $NUMBER patch set $PATCHSET ($STATUS): $SUBJECT"

WMF_BRANCH=$(sed -n 's/^WMF_BRANCH=//p' clone_all.sh)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone -q --depth=1 --single-branch -b "$WMF_BRANCH" "$REPO" "$TMP/repo"
if CHECK=$(git -C "$TMP/repo" apply --check "$PWD/$FILE" 2>&1); then
  echo "It applies to $WMF_BRANCH."
elif git -C "$TMP/repo" apply --reverse --check "$PWD/$FILE" 2>/dev/null; then
  rm "$FILE"
  echo "Change $NUMBER is already part of $WMF_BRANCH, so no patch is needed; deleted $FILE."
else
  echo "$CHECK" >&2
  echo "ERROR: $FILE does not apply to $WMF_BRANCH; the build would fail." >&2
  echo "First check whether change $NUMBER, or a version of it, is already in $WMF_BRANCH; if so, run ./add_patch.sh --delete $NUMBER." >&2
  echo "Otherwise rebase the change on Gerrit and run ./add_patch.sh $NUMBER again." >&2
  exit 1
fi
