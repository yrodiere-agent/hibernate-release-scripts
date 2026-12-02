#!/usr/bin/env -S bash -e

SCRIPTS_DIR=$(dirname "$(realpath "$0")")
source "$SCRIPTS_DIR/utils.sh"
set -o pipefail

PROJECT=${1:?Missing project}
BRANCH=${2:?Missing release branch}
RELEASE_VERSION=${3:?Missing release version}
BASE_SHA=${4:?Missing selected project commit}
SOURCE=$(realpath -e "${5:?Missing handoff directory}")
DEVELOPMENT_VERSION=${6:?Missing development version}
PUBLICATION="$SOURCE/publication"

function fail() {
  echo "ERROR: $*" >&2
  exit 1
}

if [ -n "$(find "$SOURCE" -type l -print -quit)" ]; then
  fail "Symbolic link in release handoff"
fi
if [ "$PROJECT" != infra-gradle-plugin ]; then
  "$SCRIPTS_DIR/verify-staging.sh" "$PUBLICATION/maven" "$PROJECT" "$RELEASE_VERSION"
fi
TAG=$(release_tag "$PROJECT" "$RELEASE_VERSION")
git bundle verify "$SOURCE/commits.bundle"
git -c fetch.fsckObjects=true fetch --no-tags "$SOURCE/commits.bundle" \
  "refs/heads/$BRANCH:refs/prepared/head" "refs/tags/$TAG:refs/tags/$TAG"
if ! git merge-base --is-ancestor "$BASE_SHA" "$TAG^{commit}" ||
    [ "$(git rev-parse refs/prepared/head^)" != "$(git rev-parse "$TAG^{commit}")" ] ||
    [ "$(git rev-list --count --merges "$BASE_SHA..refs/prepared/head")" -ne 0 ]; then
  fail "Expected a linear release from $BASE_SHA through tag $TAG followed by one development commit"
fi

# The publisher App bypasses branch protection. Verify every commit it will
# push, including intermediate commits, without checking out project files.
# Build descriptors and executable examples can change only in version fields.
function normalized_version_file() {
  local path=$1 object=$2
  local version='[0-9]+\.[0-9]+\.[0-9]+([.][[:alnum:]]+|-SNAPSHOT)?'
  case "$path" in
    pom.xml|*/pom.xml)
      git cat-file blob "$object" | sed -E \
        -e "s#(<version>)$version(</version>)#\1VERSION\3#g" \
        -e 's|(<project\.build\.outputTimestamp>)[0-9TZ:+.-]+(</project\.build\.outputTimestamp>)|\1TIMESTAMP\2|g'
      ;;
    gradle/version.properties|gradle.properties|version.txt)
      git cat-file blob "$object" | sed -E "s/^((projectVersion|hibernateVersion|version)=)?$version$/\1VERSION/"
      ;;
    tooling/jbang/*)
      git cat-file blob "$object" | sed -E "s/((hibernate-reactive|vertx)\.version:)$version\}/\1VERSION}/g"
      ;;
  esac
}

TOOL_TUTORIALS=''
if [ "$PROJECT" == tools ]; then
  TOOL_TUTORIALS=$(tools_tutorial_files)
fi
while read -r COMMIT; do
  while IFS= read -r -d '' CHANGE && IFS= read -r -d '' FILE; do
    read -r OLD_MODE NEW_MODE OLD_OBJECT NEW_OBJECT STATUS <<< "${CHANGE#:}"
    if [[ "$STATUS" != M || "$OLD_MODE" != "$NEW_MODE" || ! "$NEW_MODE" =~ ^100(644|755)$ ]]; then
      fail "Unexpected file creation, deletion or mode change in $COMMIT: $FILE"
    fi
    if [ "$PROJECT" == tools ] && grep -Fxq -- "$FILE" <<< "$TOOL_TUTORIALS"; then
      EXPECTED=$(git cat-file blob "$OLD_OBJECT" | set_tools_tutorial_version "$FILE" "$RELEASE_VERSION" | git hash-object --stdin)
      if [ "$EXPECTED" != "$NEW_OBJECT" ]; then
        fail "Unexpected Tools tutorial change in $COMMIT: $FILE"
      fi
      continue
    fi
    case "$FILE" in
      README.md|changelog.txt|changelog.md) continue ;;
      pom.xml|*/pom.xml|gradle/version.properties|gradle.properties|version.txt) ;;
      tooling/jbang/*)
        if [ "$PROJECT" != reactive ]; then fail "Unexpected JBang update for $PROJECT"; fi
        ;;
      *) fail "Unexpected release change in $COMMIT: $FILE" ;;
    esac
    BEFORE=$(normalized_version_file "$FILE" "$OLD_OBJECT" | git hash-object --stdin)
    AFTER=$(normalized_version_file "$FILE" "$NEW_OBJECT" | git hash-object --stdin)
    if [ "$BEFORE" != "$AFTER" ]; then
      fail "Unexpected change outside version fields in $COMMIT: $FILE"
    fi
  done < <(git diff-tree --no-commit-id -r --raw --no-renames --no-abbrev -z "$COMMIT^" "$COMMIT")
done < <(git rev-list "$BASE_SHA..refs/prepared/head")

if [ "$("$SCRIPTS_DIR/determine-current-version.sh" "$PROJECT" "$TAG^{commit}")" != "$RELEASE_VERSION" ] ||
    [ "$("$SCRIPTS_DIR/determine-current-version.sh" "$PROJECT" refs/prepared/head)" != "$DEVELOPMENT_VERSION" ]; then
  fail "Expected $RELEASE_VERSION at $TAG and $DEVELOPMENT_VERSION at the prepared branch tip"
fi

# Set Git's HEAD and index for JReleaser while keeping the worktree empty.
git symbolic-ref HEAD "refs/heads/$BRANCH"
git reset --mixed refs/prepared/head
STAGING_DIRECTORY=$(release_staging_directory "$PROJECT")
mkdir -p "$STAGING_DIRECTORY"
if [ "$PROJECT" != infra-gradle-plugin ]; then
  cp -R "$PUBLICATION/maven" "$STAGING_DIRECTORY/maven"
fi
if [ -d "$PUBLICATION/documentation" ]; then
  cp -R "$PUBLICATION/documentation" "$STAGING_DIRECTORY/documentation"
fi
