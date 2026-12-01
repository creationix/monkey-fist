#!/bin/sh
# Releases Monkey Fist: one version for the web game and the native apps.
#
#   tools/release.sh 1.1.0
#
# Sets the version in flutter/pubspec.yaml and in web/index.html's settings,
# commits "Release 1.1.0", tags v1.1.0, and pushes main and the tag to revision
# and GitHub. revision serves the tag at https://monkey-fist--v1-1-0.revision.site/web/
# for good; GitHub Actions builds the signed APK and publishes the GitHub release.
#
# The build number is the commit count, which CI uses for every build too, so a
# later commit always builds higher (Android and the App Store both require it).
# RELEASE_TRAILER, if set, is added to the commit message.
set -eu
version=${1:?usage: tools/release.sh X.Y.Z}
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "The version must be X.Y.Z." >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
[ "$(git branch --show-current)" = main ] || { echo "Release from main." >&2; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "Commit or set aside your changes first." >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then echo "v$version already exists." >&2; exit 1; fi

build=$(( $(git rev-list --count HEAD) + 1 ))
sed -i.bak -E "s/^version: .*/version: $version+$build/" flutter/pubspec.yaml
sed -i.bak -E "s#(<p class=\"saved\" id=\"version\">)Monkey Fist [^<]*#\\1Monkey Fist $version#" web/index.html
rm flutter/pubspec.yaml.bak web/index.html.bak
grep -q "^version: $version+$build\$" flutter/pubspec.yaml && grep -q "Monkey Fist $version<" web/index.html ||
  { echo "Couldn't set the version; check flutter/pubspec.yaml and web/index.html." >&2; exit 1; }

git commit -qa -m "Release $version" -m "Web and native: Monkey Fist $version, build $build.${RELEASE_TRAILER:+

$RELEASE_TRAILER}"
git tag -a "v$version" -m "Monkey Fist $version"
for remote in revision origin; do git push "$remote" main "v$version"; done
echo "Released $version (build $build): https://monkey-fist--v$(echo "$version" | tr . -).revision.site/web/"
