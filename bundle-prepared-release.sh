#!/usr/bin/env -S bash -e

SCRIPTS_DIR=$(dirname "$(realpath "$0")")
source "$SCRIPTS_DIR/utils.sh"

PROJECT=${1:?Missing project}
BRANCH=${2:?Missing branch}
RELEASE_VERSION=${3:?Missing release version}
DEVELOPMENT_VERSION=${4:?Missing development version}
BASE_SHA=${5:?Missing selected project commit}
DESTINATION=${6:?Missing handoff directory}

TAG=$(release_tag "$PROJECT" "$RELEASE_VERSION")
git tag -a "$TAG" -m "Release $RELEASE_VERSION"
"$SCRIPTS_DIR/update-version.sh" -m "[Jenkins release job] Preparing next development iteration" "$PROJECT" "$DEVELOPMENT_VERSION"

# Tools previously pushed its tutorial updates after publication. Include them
# in the development commit so the guarded push covers those changes too.
if [ "$PROJECT" == tools ]; then
  TEMP_FILE=$(mktemp)
  trap 'rm -f "$TEMP_FILE"' EXIT
  while read -r FILE; do
    if [ -f "$FILE" ]; then
      set_tools_tutorial_version "$FILE" "$RELEASE_VERSION" < "$FILE" > "$TEMP_FILE"
      cat "$TEMP_FILE" > "$FILE"
      git add -- "$FILE"
    fi
  done < <(tools_tutorial_files)
  if ! git diff --cached --quiet; then
    git commit --amend --no-edit
  fi
fi

PUBLICATION="$DESTINATION/publication"
mkdir -p "$PUBLICATION"
git bundle create "$DESTINATION/commits.bundle" "refs/heads/$BRANCH" "refs/tags/$TAG" "^$BASE_SHA"
STAGING_DIRECTORY=$(release_staging_directory "$PROJECT")
# The version injection plugin is rebuilt for the Plugin Portal from the verified tag.
if [ "$PROJECT" != infra-gradle-plugin ]; then
  cp -R "$STAGING_DIRECTORY/maven" "$PUBLICATION/maven"
fi
if [ -d "$STAGING_DIRECTORY/documentation" ]; then
  cp -R "$STAGING_DIRECTORY/documentation" "$PUBLICATION/documentation"
fi
if [ -f build/hibernate.org/series.yml ]; then
  cp build/hibernate.org/series.yml "$DESTINATION/series.yml"
fi
if [ "$PROJECT" == migration-recipes ]; then
  printf 'Migration documentation: https://github.com/hibernate/hibernate-migration-recipes/tree/%s/migrations\n' "$BRANCH" > "$PUBLICATION/notes.md"
fi
for NOTES_FILE in github_release_notes.md release_notes.md; do
  if [ -f "$NOTES_FILE" ]; then
    cp "$NOTES_FILE" "$PUBLICATION/notes.md"
    break
  fi
done
