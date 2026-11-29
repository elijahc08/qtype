#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
cd "$project_dir"
swift run QTypeCoreChecks
node script/test_preview.js
