#!/usr/bin/env bash
# Applies patches/<name>/*.patch to the submodules below: fixes this fork carries in code it doesn't
# own (see FORK.md). A patch that no longer applies fails the build, so a submodule update can't
# silently drop a fix; one that's already in the submodule only warns. Written for macOS's bash 3.2.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)

# patches/<name>:<the submodule they apply to>. ENet is moonlight-common-c's own submodule, so its
# patches are a target of their own (moonlight-common-c's patches depend on them: apply it first)
targets="moonlight-common-c-enet:moonlight-common-c/moonlight-common-c/enet moonlight-common-c:moonlight-common-c/moonlight-common-c"

status=0
for target in $targets; do
  name=${target%%:*}
  submodule=${target#*:}
  dir="$root/$submodule"
  for patch in "$root/patches/$name"/*.patch; do
    [ -e "$patch" ] || continue
    label="patches/$name/$(basename "$patch")"
    if git -C "$dir" apply --reverse --check "$patch" 2> /dev/null; then
      echo "::warning::$label is already in $submodule (applied by an earlier run, or upstream has it: then remove it)"
    elif git -C "$dir" apply --check "$patch"; then
      git -C "$dir" apply "$patch"
      echo "Applied $label to $submodule"
    else
      echo "::error::$label no longer applies to $submodule; update it (see FORK.md)"
      status=1
    fi
  done
done
exit $status
