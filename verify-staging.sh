#!/usr/bin/env -S bash -e

STAGING_DIRECTORY=$(realpath -e "${1:?Missing staging directory}")
PROJECT=${2:?Missing project}
VERSION=${3:?Missing version}

function fail() {
  echo "ERROR: $*" >&2
  exit 1
}

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-SNAPSHOT|\.(Final|(Alpha|Beta|CR)[0-9]+))?$ ]]; then
  fail "Unexpected Maven version: $VERSION"
fi
cd "$STAGING_DIRECTORY"
if [ -n "$(find . -type l -print -quit)" ]; then
  fail "Symbolic link in Maven staging directory"
fi

# Maven and JReleaser generate the destination metadata. Discard local metadata,
# which can describe other versions, before validating the files to be published.
find . -regextype posix-extended -type f -regex '.*/maven-metadata\.xml(\.(md5|sha1|sha256|sha512))?' -delete
mapfile -d '' -t POMS < <(find . -name '*.pom' -type f -print0)
if [ "${#POMS[@]}" -eq 0 ]; then
  fail "No Maven publications staged for $PROJECT $VERSION"
fi
NAMESPACE="org.hibernate.$PROJECT"
if [ "$PROJECT" == tools ]; then
  NAMESPACE=org.hibernate.tool
fi

# These single-artifact projects share group IDs or use names different from
# their release-scripts identifiers. Restrict them to their exact coordinates.
case "$PROJECT" in
  infra-extensions) EXPECTED=org.hibernate.infra:hibernate-asciidoctor-extensions ;;
  infra-theme) EXPECTED=org.hibernate.infra:hibernate-asciidoctor-theme ;;
  infra-develocity) EXPECTED=org.hibernate.infra.develocity:hibernate-develocity-maven-extension ;;
  hcann) EXPECTED=org.hibernate.common:hibernate-commons-annotations ;;
  migration-recipes) EXPECTED=org.hibernate.migration:hibernate-migration-recipes ;;
  localcache) EXPECTED=org.hibernate.local-cache:quarkus-local-cache ;;
  *) EXPECTED='' ;;
esac

shopt -s nullglob dotglob
VERIFIED=0
for POM in "${POMS[@]}"; do
  DIR=${POM%/*}
  ARTIFACT_PATH=${DIR%/*}
  ARTIFACT=${ARTIFACT_PATH##*/}
  GROUP_PATH=${ARTIFACT_PATH%/*}
  GROUP_PATH=${GROUP_PATH#./}
  GROUP=${GROUP_PATH//\//.}
  if [[ "${DIR##*/}" != "$VERSION" || ! "$GROUP_PATH" =~ ^org/hibernate(/[[:alnum:]_-]+)*$ ||
        ! "$ARTIFACT" =~ ^[[:alnum:]_.-]+$ ]]; then
    fail "Unexpected coordinates for $VERSION in $POM"
  fi
  PREFIX=${POM%.pom}
  EXPECTED_NAME="$ARTIFACT-$VERSION"
  if [[ "${PREFIX##*/}" != "$EXPECTED_NAME" ]]; then
    # Maven file repositories replace SNAPSHOT with a timestamp and build number.
    TIMESTAMPED_NAME="$DIR/$ARTIFACT-${VERSION%-SNAPSHOT}-"
    if [[ "$VERSION" != *-SNAPSHOT || "$PREFIX" != "$TIMESTAMPED_NAME"* ]] ||
        ! [[ "${PREFIX#"$TIMESTAMPED_NAME"}" =~ ^[0-9]{8}\.[0-9]{6}-[0-9]+$ ]]; then
      fail "Unexpected POM filename: $POM"
    fi
  fi

  COORDINATES=$(yq -p xml -o json '.project' "$POM")
  if ! jq -e --arg group "$GROUP" --arg artifact "$ARTIFACT" --arg version "$VERSION" '
      (.groupId // .parent.groupId) == $group and .artifactId == $artifact and
      (.version // .parent.version) == $version' <<< "$COORDINATES" >/dev/null; then
    fail "POM coordinates disagree with staging path $POM"
  fi
  RELOCATION=false
  if [ -n "$EXPECTED" ]; then
    if [ "$GROUP:$ARTIFACT" != "$EXPECTED" ]; then fail "Expected $EXPECTED, found $GROUP:$ARTIFACT"; fi
  elif [[ "$GROUP" != "$NAMESPACE" && "$GROUP" != "$NAMESPACE".* ]]; then
    # A relocation POM in the shared org.hibernate group must point to this project's namespace.
    if [[ "$GROUP" == org.hibernate ]] && jq -e --arg ns "$NAMESPACE" '.distributionManagement.relocation.groupId == $ns' <<< "$COORDINATES" >/dev/null; then
      RELOCATION=true
    else
      fail "Unexpected coordinates for $PROJECT: $GROUP:$ARTIFACT"
    fi
  fi
  for FILE in "$DIR"/*; do
    SUFFIX=${FILE#"$PREFIX"}
    if [[ ! -f "$FILE" || "$FILE" == "$SUFFIX" || ! "$SUFFIX" =~ ^(-[[:alnum:]_.-]+)?\.[[:alnum:]_.-]+$ ]]; then
      fail "Unexpected file alongside $POM: $FILE"
    fi
    if [ "$RELOCATION" == true ] && ! [[ "$SUFFIX" =~ ^\.pom(\.(md5|sha1|sha256|sha512))?$ ]]; then
      fail "Only a relocation POM may be published at $GROUP:$ARTIFACT"
    fi
    VERIFIED=$((VERIFIED + 1))
  done
done
if [ "$VERIFIED" -ne "$(find . -type f -printf . | wc -c)" ]; then
  fail "Every staged file must belong to exactly one Maven publication"
fi
