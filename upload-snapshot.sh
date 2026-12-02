#!/usr/bin/env -S bash -e

STAGING_DIRECTORY=$(realpath -e "${1:?Missing snapshot staging directory}")
VERSION=${2:?Missing snapshot version}
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+-SNAPSHOT$ ]]; then
  echo "ERROR: Expected a snapshot version, got $VERSION" >&2
  exit 1
fi

# Run Maven outside the staging directory. The project POM is an artifact of
# deploy-file; Maven must never execute the project build with Central credentials.
PUBLISH_DIRECTORY=$(mktemp -d)
trap 'rm -rf "$PUBLISH_DIRECTORY"' EXIT
cd "$PUBLISH_DIRECTORY"
shopt -s nullglob
while IFS= read -r -d '' POM; do
  MODULE_DIR=${POM%/*}
  ARTIFACT_PATH=${MODULE_DIR%/*}
  ARTIFACT=${ARTIFACT_PATH##*/}
  GROUP_PATH=${ARTIFACT_PATH#"$STAGING_DIRECTORY/"}
  GROUP_PATH=${GROUP_PATH%/*}
  PREFIX=${POM%.pom}
  MAIN_FILE=$POM
  PACKAGING=pom
  FILES=()
  CLASSIFIERS=()
  TYPES=()
  for FILE in "$PREFIX".* "$PREFIX"-*; do
    case "$FILE" in
      *.pom|*.md5|*.sha1|*.sha256|*.sha512) continue ;;
    esac
    SUFFIX=${FILE#"$PREFIX"}
    CLASSIFIER=''
    if [[ "$SUFFIX" == -* ]]; then
      CLASSIFIER=${SUFFIX%%.*}
      CLASSIFIER=${CLASSIFIER#-}
    fi
    TYPE=${SUFFIX#*.}
    # Module metadata is an attachment even for platforms with only a POM.
    if [[ -z "$CLASSIFIER" && "$TYPE" != module && "$MAIN_FILE" == "$POM" ]]; then
      MAIN_FILE=$FILE
      PACKAGING=$TYPE
    else
      FILES+=("$FILE")
      CLASSIFIERS+=("$CLASSIFIER")
      TYPES+=("$TYPE")
    fi
  done
  ATTACHMENTS=()
  if [ "${#FILES[@]}" -gt 0 ]; then
    IFS=,
    ATTACHMENTS=("-Dfiles=${FILES[*]}" "-Dclassifiers=${CLASSIFIERS[*]}" "-Dtypes=${TYPES[*]}")
    unset IFS
  fi
  mvn -B org.apache.maven.plugins:maven-deploy-plugin:3.1.4:deploy-file \
    -DrepositoryId=central-snapshots -Durl=https://central.sonatype.com/repository/maven-snapshots/ \
    "-DgroupId=${GROUP_PATH//\//.}" "-DartifactId=$ARTIFACT" "-Dversion=$VERSION" \
    "-Dfile=$MAIN_FILE" "-Dpackaging=$PACKAGING" "-DpomFile=$POM" "${ATTACHMENTS[@]}"
done < <(find "$STAGING_DIRECTORY" -name '*.pom' -type f -print0)
