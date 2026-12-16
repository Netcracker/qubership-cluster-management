#!/usr/bin/env bash
# Stands in for the AWS CLI in `task test:sweep:apply`, which needs an account that changes between two calls; no task
# setting can do that. Writes every call to calls.txt and answers with the first line of answers.txt whose pattern
# matches: "pattern|answer". FAIL as the answer fails the call, "ONCE answer" is used for one call only, and
# "STOP answer" also creates the stop file of the task, and "PLANT answer" puts planted.json there as its plan.
set -euo pipefail
dir=$1
shift 3 # the directory, --output json
echo "$*" >> "$dir/calls.txt"
n=0
# shellcheck disable=SC2094 # the script ends right after it edits the file that the loop reads
while IFS='|' read -r pattern answer; do
  n=$((n + 1))
  # shellcheck disable=SC2254 # the pattern is a pattern
  case "$*" in $pattern) ;; *) continue ;; esac
  if [ "$answer" = FAIL ]; then
    echo "refused by the test: $*" >&2
    exit 254
  fi
  case $answer in "ONCE "*) sed -i "${n}d" "$dir/answers.txt" ;; esac
  case $answer in "STOP "*) touch "$(dirname "$dir"/run.*/plan.json)/stop" ;; esac
  case $answer in "PLANT "*) cp "$dir/../sweep-planted.json" "$(dirname "$dir"/run.*/account.json)/plan.json" ;; esac
  answer=${answer#ONCE }
  answer=${answer#PLANT }
  echo "${answer#STOP }"
  exit 0
done < "$dir/answers.txt"
case "$*" in *"--output text"* | *" wait "*) ;; *) echo '[]' ;; esac
