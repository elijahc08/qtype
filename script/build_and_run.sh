#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
variant="${QTYPE_BUILD_VARIANT:-main}"
if [[ "$variant" == test ]]; then
  app_name="QType Test"
elif [[ "$variant" == main ]]; then
  app_name="QType"
else
  echo "QTYPE_BUILD_VARIANT must be main or test." >&2
  exit 2
fi
app_dir="${QTYPE_INSTALL_DIR:-$HOME/Applications}/$app_name.app"
mode="${1:-run}"

if [[ "$mode" != run && "$mode" != --verify && "$mode" != --logs && "$mode" != --telemetry && "$mode" != --debug ]]; then
  echo "Usage: $0 [--verify|--logs|--telemetry|--debug]" >&2
  exit 2
fi

if pgrep -f "$app_dir/Contents/MacOS/QType$" >/dev/null; then
  echo "Close $app_name before rebuilding. It must check all open notes before it quits." >&2
  exit 1
fi

"$project_dir/build.sh"
"$project_dir/script/install.sh"

if [[ "$mode" == --debug ]]; then
  lldb -- "$app_dir/Contents/MacOS/QType"
  exit
fi

open_args=()
if [[ -n "${QTYPE_TEST_SETTINGS_URL:-}" ]]; then
  open_args+=(--env "QTYPE_TEST_SETTINGS_URL=$QTYPE_TEST_SETTINGS_URL")
fi
open "${open_args[@]}" -a "$app_dir"

if [[ "$mode" == --verify ]]; then
  sleep 2
  pgrep -f "$app_dir/Contents/MacOS/QType" >/dev/null
  echo "$app_name launched."
elif [[ "$mode" == --logs ]]; then
  /usr/bin/log stream --info --style compact --predicate 'process == "QType"'
elif [[ "$mode" == --telemetry ]]; then
  /usr/bin/log stream --info --style compact --predicate 'subsystem == "com.qtype.mac"'
fi
