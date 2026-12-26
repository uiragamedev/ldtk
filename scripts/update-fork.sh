#!/bin/bash
# Bring the latest official LDtk changes into the current branch of this fork.
#   scripts/update-fork.sh --check   only show what is new, and if it would conflict
#   scripts/update-fork.sh           merge, then rebuild and run the ldtk-cli tests
# Nothing is pushed.
set -euo pipefail

cd "$(dirname "$0")/.."

case "${1:-}" in
	--check) CHECK=1 ;;
	"")      CHECK=0 ;;
	*)       echo "Usage: $0 [--check]" >&2; exit 2 ;;
esac

BRANCH=$(git branch --show-current)
if [ -z "$BRANCH" ] || [ ! -f cli.hxml ]; then
	echo "Switch to your ldtk-cli branch first." >&2
	exit 1
fi

# The official repo might be named "origin" or "upstream", depending on how this copy was cloned
REMOTE=$(git remote -v | awk 'tolower($2) ~ /[\/:]deepnight\/ldtk(\.git)?$/ && $3=="(fetch)" { print $1; exit }')
if [ -z "$REMOTE" ]; then
	echo "The official LDtk repo is not set up here. Run:" >&2
	echo "  git remote add upstream https://github.com/deepnight/ldtk.git" >&2
	exit 1
fi
UPSTREAM="$REMOTE/master"

echo "==> Checking for LDtk updates"
git fetch "$REMOTE" master

COUNT=$(git rev-list --count "HEAD..$UPSTREAM")
if [ "$COUNT" -eq 0 ]; then
	echo "Already up to date."
	exit 0
fi
echo "$COUNT new commit(s) in the official LDtk:"
git --no-pager log --no-merges --date=short --format='  %h %ad %s' -n 30 "HEAD..$UPSTREAM"
if [ "$COUNT" -gt 30 ]; then echo "  (only the latest are listed)"; fi

# Try the merge without touching any file
STATUS=0
CONFLICTS=$(git merge-tree --write-tree --name-only --no-messages HEAD "$UPSTREAM") || STATUS=$?
if [ "$STATUS" -eq 1 ]; then
	echo
	echo "These files conflict with your changes:"
	echo "$CONFLICTS" | tail -n +2 | sed 's/^/  /'
	echo "Nothing was changed. To merge by hand: git merge $UPSTREAM"
	exit 1
elif [ "$STATUS" -ne 0 ]; then
	echo "Could not check for conflicts. Nothing was changed." >&2
	exit 1
fi
echo "No conflicts with your changes."

if [ "$CHECK" -eq 1 ]; then
	echo "To update, run: scripts/update-fork.sh"
	exit 0
fi

if [ -n "$(git status --porcelain)" ]; then
	echo "You have uncommitted changes. Commit them, then run this again." >&2
	exit 1
fi

BEFORE=$(git rev-parse --short HEAD)
echo "==> Updating $BRANCH"
git merge --no-edit "$UPSTREAM"

echo "==> Building and testing"
if ! { haxe main.hxml && haxe renderer.hxml && haxe cli.hxml && node --test tests/cli/; }; then
	echo >&2
	echo "The update was merged, but the build or the tests failed: don't push it yet." >&2
	echo "If Haxe libraries are outdated, run: haxe setup.hxml" >&2
	echo "To undo the update: git reset --keep $BEFORE" >&2
	exit 1
fi

echo "==> Done. $BRANCH is up to date and the tests pass."
echo "To publish it: git push"
echo "To install it: scripts/install-macos.sh"
