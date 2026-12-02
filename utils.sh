#!/usr/bin/env -S bash -e
# To be sourced from other scripts. Tip: use the following lines to source it independently from the PWD,
# provided your script is in the same directory as this one:
#     SCRIPTS_DIR="$(readlink -f ${BASH_SOURCE[0]} | xargs dirname)"
#     source "$SCRIPTS_DIR/utils.sh"

# Temporary hack, because sourceforge currently rejects connections randomly
function try_multiple_times() {
	local ERR
    local MAX_TRIES=5
    local COUNT=0
    while [ $COUNT -lt $MAX_TRIES ]
    do
       if [ $COUNT -ne 0 ]
       then
          echo "Retrying \"${@}\" (attempt #$(( COUNT + 1 )))..."
       fi

       # Execute the command in an IF, just in case "errexit" is enabled
       if "${@}"
       then
          return 0
       else
          ERR=$?
       fi
       COUNT=$(( COUNT + 1 ))
    done
    echo "Failed to execute \"${@}\" after $COUNT attempts. Aborting."
    # Simulate a failing command, just in case "errexit" is enabled, to trigger an exit as appropriate
    false
    # Otherwise return the failing command's status code
    return $ERR
}

# These are the four examples updated by the Tools release Jenkinsfile. Older
# series have only a subset. Both preparation and verification use this list.
function tools_tutorial_files() {
  printf '%s\n' ant/docs/5-minute-tutorial.md ant/docs/reference-guide.md \
    gradle/docs/5-minute-tutorial.md gradle/docs/examples/5-minute-tutorial/app/build.gradle
}

function set_tools_tutorial_version() {
  local file=$1 version=$2
  case "$file" in
    ant/docs/*)
      if [ "$file" == ant/docs/5-minute-tutorial.md ]; then
        version="the-hibernate-tools-version-to-use, e.g. $version"
      fi
      sed -E "s/(hibernate[.-]tools\.version\" value=\")[^\"]*/\1$version/"
      ;;
    gradle/docs/*)
      sed -E "s/(id 'org\.hibernate\.tool\.hibernate-tools-gradle' version ')[^']*/\1$version/"
      ;;
  esac
}

function release_tag() {
  case "$1" in
    orm|nosql|reactive) echo "${2%.Final}" ;;
    *) echo "$2" ;;
  esac
}

function release_staging_directory() {
  case "$1" in
    reactive|models|accessor|migration-recipes) echo "build/staging-deploy" ;;
    *) echo "target/staging-deploy" ;;
  esac
}

function release_jreleaser_config() {
  # The publisher uses only the configuration from the release-scripts checkout.
  case "$1" in
    reactive|models|accessor|migration-recipes)
      echo "$SCRIPTS_DIR/jreleaser/configuration/jreleaser_alternative.yml"
      ;;
    infra-gradle-plugin)
      echo "$SCRIPTS_DIR/jreleaser/configuration/jreleaser_no_central.yml"
      ;;
    *)
      echo "$SCRIPTS_DIR/jreleaser/configuration/jreleaser.yml"
      ;;
  esac
}
