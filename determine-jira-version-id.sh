#!/usr/bin/env -S bash -e

SCRIPTS_DIR="$(readlink -f ${BASH_SOURCE[0]} | xargs dirname)"

JIRA_KEY=$1
JIRA_VERSION=$2
WORKSPACE=${WORKSPACE:-'.'}

if [ -z "$JIRA_KEY" ]; then
	echo "ERROR: Jira key not supplied"
	exit 1
fi

if [ -z "$JIRA_VERSION" ]; then
	echo "ERROR: Jira version not supplied"
	exit 1
fi

# Use the full version list so a match cannot be hidden on a later page.
JSON_RESPONSE=$(curl --retry 5 --fail --retry-all-errors -sSL "https://hibernate.atlassian.net/rest/api/2/project/${JIRA_KEY}/versions")
if ! JIRA_VERSION_ID=$(jq -er --arg version "$JIRA_VERSION" '
  [.[] | select(.name == $version and .released == false and .archived == false)
    | .id | strings | select(test("^[0-9]+$"))]
  | select(length == 1) | .[0]
' <<< "$JSON_RESPONSE"); then
  echo "ERROR: Expected one unreleased Jira version named $JIRA_VERSION in $JIRA_KEY" >&2
  exit 1
fi
printf '%s\n' "$JIRA_VERSION_ID"
