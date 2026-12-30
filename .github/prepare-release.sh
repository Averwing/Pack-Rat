#!/usr/bin/env bash
# Sets up a clean copy of the add-on in dist/ for the packager, with this version's notes.
set -euo pipefail
version=$(sed -n 's/^## Version: *//p' PackRat/PackRat.toc | tr -d '\r')
rm -rf dist
mkdir -p dist/.github
cp -r PackRat/. dist/
awk -v head="## Pack Rat v$version" '{ sub(/\r$/, "") } $0 == head { on = 1; next } on && /^## / { exit } on' CHANGELOG.md > dist/.github/RELEASE_NOTES.md
grep -q '[^[:space:]]' dist/.github/RELEASE_NOTES.md || { echo "::error::CHANGELOG.md has no notes for $version"; exit 1; }
printf 'package-as: PackRat\n\nmanual-changelog:\n  filename: .github/RELEASE_NOTES.md\n  markup-type: markdown\n' > dist/.pkgmeta
git -C dist init -q
git -C dist add -A
git -C dist -c user.name=release -c user.email=release@users.noreply.github.com commit -qm "Pack Rat $version"
git -C dist tag "v$version"
