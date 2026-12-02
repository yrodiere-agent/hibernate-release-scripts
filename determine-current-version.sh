#!/usr/bin/env -S bash -e

PROJECT=${1:?Missing project}
REF=${2:-HEAD}
WORKSPACE=${WORKSPACE:-.}
cd "$WORKSPACE"

# Read the selected revision without executing build logic. The clean publisher
# uses the same lookup to check the release tag and next-development commit.
if git cat-file -e "$REF:version.txt" 2>/dev/null; then
  git show "$REF:version.txt"
elif git cat-file -e "$REF:gradle/version.properties" 2>/dev/null; then
  git show "$REF:gradle/version.properties" | sed -nE 's/^(hibernateVersion|projectVersion)=//p'
elif git cat-file -e "$REF:pom.xml" 2>/dev/null; then
  git show "$REF:pom.xml" | yq -p xml -r '.project.version // .project.parent.version'
else
  git show "$REF:gradle.properties" | sed -n 's/^version=//p'
fi
