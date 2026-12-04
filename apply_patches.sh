#!/bin/bash
# Apply each patch below patches/ to the folder its path mirrors, see README.md.
# Run from the folder that holds patches/ and the cloned mediawiki/ tree.
#
#   apply_patches.sh <WMF_BRANCH>
set -euo pipefail

WMF_BRANCH=${1:?usage: apply_patches.sh <WMF_BRANCH>}

while read -r PATCH; do
  DIR=${PATCH%/*}
  DIR=${DIR#patches/}
  NUMBER=${PATCH##*/}
  NUMBER=${NUMBER%%-*}
  if ! git -C "$DIR" apply "$PWD/$PATCH"; then
    if git -C "$DIR" apply --reverse --check "$PWD/$PATCH" 2>/dev/null; then
      echo "ERROR: $PATCH is already part of $DIR on ${WMF_BRANCH}." >&2
      echo "Gerrit change $NUMBER was probably merged and backported. Run ./add_patch.sh $NUMBER to delete the patch." >&2
    else
      echo "ERROR: $PATCH does not apply to $DIR on ${WMF_BRANCH}." >&2
      echo "First check whether Gerrit change $NUMBER, or a version of it, is already in ${WMF_BRANCH}; if so, run ./add_patch.sh --delete $NUMBER." >&2
      echo "Otherwise rebase the change on Gerrit and run ./add_patch.sh $NUMBER to refresh the patch." >&2
    fi
    exit 1
  fi
done < <(find patches -name '*.patch' | sort)
