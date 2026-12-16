#!/usr/bin/env bash
# Stands in for curl in `task test:sweep:plan`, which needs answers that differ from call to call. Called with the
# directory of the case first, then the arguments of curl; reads the config of curl on its input, as the real tasks
# send it. Writes the arguments to args.txt and the URL to urls.txt, refuses a call without the token in its config,
# and answers with the first line of answers.txt whose pattern matches the URL: "pattern|answer". "FAIL 403" as the
# answer is an HTTP error (an error page and 0 without --fail), "ONCE answer" is used for one call only.
set -euo pipefail
dir=$1
shift
echo "$*" >> "$dir/args.txt"
config=$(cat)
url=$(sed -n 's/^url = "\(.*\)"$/\1/p' <<< "$config")
echo "$url" >> "$dir/urls.txt"
token=${AZURE_ACCESS_TOKEN:-${GOOGLE_OAUTH_ACCESS_TOKEN:-}}
[ "$(sed -n 's/^header = "\(.*\)"$/\1/p' <<< "$config")" = "Authorization: Bearer $token" ] || { echo 'refused by the test: no token in the config' >&2; exit 97; }
case "$*" in "--config - "*) ;; *) echo "refused by the test: $*" >&2; exit 98 ;; esac
n=0
# shellcheck disable=SC2094 # the script ends right after it edits the file that the loop reads
while IFS='|' read -r pattern answer; do
  n=$((n + 1))
  # shellcheck disable=SC2254 # the pattern is a pattern
  case $url in $pattern) ;; *) continue ;; esac
  case $answer in
    # Without --fail, curl hands over the body of an error page and ends with 0.
    "FAIL "*)
      case "$*" in *" --fail "*) echo "curl: (22) The requested URL returned error: ${answer#FAIL }" >&2; exit 22 ;; esac
      echo "<html>error ${answer#FAIL }</html>"; exit 0 ;;
    "ONCE "*) sed -i "${n}d" "$dir/answers.txt"; answer=${answer#ONCE } ;;
  esac
  echo "$answer"
  exit 0
done < "$dir/answers.txt"
echo "curl: (22) The requested URL returned error: 404 (no answer of the test for $url)" >&2
exit 22
