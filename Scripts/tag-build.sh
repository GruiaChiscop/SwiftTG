#!/bin/sh
# Tags the current commit as build-N (N = CURRENT_PROJECT_VERSION), so every build that goes to
# App Store Connect can be traced back to its exact code: `git log build-8..build-9`.
#
# Runs automatically as the BetterTG scheme's Archive post-action; can also be run by hand.
# Never fails the archive: problems are only reported. The tag is local - it goes to GitHub
# with the next `git push` (this repo sets push.followTags).
cd "$(dirname "$0")/.." || exit 0

build="${CURRENT_PROJECT_VERSION:-}"
if [ -z "$build" ]; then
    build=$(grep -o "CURRENT_PROJECT_VERSION = [0-9]*" BetterTG.xcodeproj/project.pbxproj | sort | uniq -c | sort -rn | head -1 | grep -o "[0-9]*$")
fi
[ -n "$build" ] || { echo "tag-build: no build number found" >&2; exit 0; }

tag="build-$build"
head=$(git rev-parse HEAD)

if existing=$(git rev-parse -q --verify "refs/tags/$tag^{commit}"); then
    if [ "$existing" = "$head" ]; then
        echo "tag-build: $tag already on HEAD"
    else
        echo "warning: tag-build: $tag already exists on another commit; bump the build number before uploading" >&2
    fi
    exit 0
fi

note=""
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    note=" (archived with uncommitted changes)"
    echo "warning: tag-build: archiving with uncommitted changes; $tag marks HEAD without them" >&2
fi

git config push.followTags true
git tag -a "$tag" -m "Build $build, archived $(date '+%-d %B %Y')$note"
echo "tag-build: tagged $(git rev-parse --short HEAD) as $tag"
