#!/bin/sh
# Releases Monkey Fist: one version for the web game and the native apps.
#
#   tools/release.sh 1.1.0
#
# The Release button at https://testers.revision.site/admin/#releases does the same
# from GitHub's main, with no checkout (.github/workflows/start-release.yml).
#
# Sets the version in flutter/pubspec.yaml, commits "Release 1.1.0", tags v1.1.0,
# and pushes main and the tag to revision, which deploys them, and to GitHub. revision tells
# every page of a deploy its release from the tags (<meta name="release">:
# v1.1.0, or v1.1.0+3 three commits later), which the web settings show, and
# serves the tag at https://monkey-fist--v1-1-0.revision.site/web/ for good.
# GitHub Actions builds the apps, publishes the GitHub release, and sends the
# version to testers on Google Play and TestFlight (.github/workflows/stores.yml).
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

# What testers are told is written at https://testers.revision.site/admin/#releases,
# and goes in the tag, where the stores' uploads read it.
notes=$(node agent.mjs --call testers read_news '{}' | node -e '
  const [app, version] = process.argv.slice(1);
  const news = JSON.parse(require("node:fs").readFileSync(0, "utf8")).find((n) => n.app_name === app && n.version === version);
  if (!news) { console.error(`Write the notes for ${app} ${version} first: https://testers.revision.site/admin/#releases`); process.exit(1); }
  if ([...news.words].length > 500) { console.error("Google Play takes 500 characters of notes; these are " + [...news.words].length + "."); process.exit(1); }
  console.log(news.words);' "Monkey Fist" "$version")

build=$(( $(git rev-list --count HEAD) + 1 ))
sed -i.bak -E "s/^version: .*/version: $version+$build/" flutter/pubspec.yaml
rm flutter/pubspec.yaml.bak
grep -q "^version: $version+$build\$" flutter/pubspec.yaml ||
  { echo "Couldn't set the version in flutter/pubspec.yaml." >&2; exit 1; }

# Test builds ask their player to share finished levels. An Android app can't
# tell that it's one, so testing.json lists the builds only testers have.
# Take a build off it, and push, before promoting that build to production.
node -e '
  const fs = require("node:fs"), list = JSON.parse(fs.readFileSync("testing.json", "utf8"));
  list.builds = [...new Set([...list.builds, Number(process.argv[1])])];
  fs.writeFileSync("testing.json", JSON.stringify(list) + "\n");' "$build"

git commit -qa -m "Release $version" -m "Web and native: Monkey Fist $version, build $build.${RELEASE_TRAILER:+

$RELEASE_TRAILER}"
git tag -a "v$version" --cleanup=verbatim -m "Monkey Fist $version" -m "$notes"
git push revision main "v$version"
git push origin main "v$version"
echo "Released $version (build $build): https://monkey-fist--v$(echo "$version" | tr . -).revision.site/web/"
