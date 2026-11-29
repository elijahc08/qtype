#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
variant="${QTYPE_BUILD_VARIANT:-main}"
if [[ "$variant" == test ]]; then
  app_name="QType Test"
  zip_name="QType-Test.zip"
elif [[ "$variant" == main ]]; then
  app_name="QType"
  zip_name="QType.zip"
else
  echo "QTYPE_BUILD_VARIANT must be main or test." >&2
  exit 2
fi
install_dir="${QTYPE_INSTALL_DIR:-$HOME/Applications}"
final_app="$install_dir/$app_name.app"
staging_dir="$(mktemp -d "${TMPDIR:-/tmp}/qtype-install.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT

ditto -x -k "$project_dir/outputs/$zip_name" "$staging_dir"
codesign --verify --deep --strict "$staging_dir/$app_name.app"
mkdir -p "$install_dir"
next_app="$install_dir/$app_name.next.app"
previous_app="$install_dir/.$app_name.previous.$$.app"
if pgrep -f "$final_app/Contents/MacOS/QType$" >/dev/null; then
  echo "Close $app_name before installing. It must check all open notes before it quits." >&2
  exit 1
fi
rm -rf "$next_app"
ditto "$staging_dir/$app_name.app" "$next_app"
xattr -cr "$next_app"
codesign --verify --deep --strict "$next_app"
if [[ -e "$final_app" ]]; then mv "$final_app" "$previous_app"; fi
mv "$next_app" "$final_app"
if ! codesign --verify --deep --strict "$final_app"; then
  rm -rf "$final_app"
  if [[ -e "$previous_app" ]]; then mv "$previous_app" "$final_app"; fi
  echo "Installed app failed signature verification." >&2
  exit 1
fi
rm -rf "$previous_app"
echo "Installed and verified $final_app"
