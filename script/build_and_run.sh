#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
app_dir="$project_dir/outputs/QType.app"
mode="${1:-run}"

if [[ "$mode" != run && "$mode" != --verify && "$mode" != --logs && "$mode" != --telemetry && "$mode" != --debug ]]; then
  echo "Usage: $0 [--verify|--logs|--telemetry|--debug]" >&2
  exit 2
fi

for pid in $(pgrep -f "$app_dir/Contents/MacOS/QType" || true); do
  kill "$pid" 2>/dev/null || true
done

"$project_dir/build.sh"

if [[ "$mode" == --debug ]]; then
  lldb -- "$app_dir/Contents/MacOS/QType"
  exit
fi

open -n "$app_dir"

if [[ "$mode" == --verify ]]; then
  sleep 2
  pgrep -f "$app_dir/Contents/MacOS/QType" >/dev/null
  echo "QType launched."
elif [[ "$mode" == --logs ]]; then
  /usr/bin/log stream --info --style compact --predicate 'process == "QType"'
elif [[ "$mode" == --telemetry ]]; then
  /usr/bin/log stream --info --style compact --predicate 'subsystem == "com.qtype.mac"'
fi
