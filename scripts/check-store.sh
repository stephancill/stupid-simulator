#!/usr/bin/env bash
# Checks that the runtime store serves what a cloud setup needs for one release: the release's Linux
# package, this repository's cloud-setup.sh, and warm parts for the x86Sim version the package pins.
# The store is uploaded by hand, apart from the GitHub release (RELEASING.md): it once served 0.8.9
# for a month after 0.8.10 came out.
#
#   scripts/check-store.sh dist/stupidsim-<version>-linux-x86_64.tar.gz
set -euo pipefail

package="${1:?usage: scripts/check-store.sh <Linux package>}"
store="${STUPIDSIM_PUBLIC_STORE:-https://stupidsim-store.stupidtech.net}"
root="$(cd "$(dirname "$0")/.." && pwd)"
status=0

sum() { sha256sum | cut -d' ' -f1; }
served() { curl -fsSL --retry 3 "${store}/$1?check=$$" | sum; }
same() {
  if [ "$2" = "$3" ]; then echo "ok       $1"; else echo "outdated $1: the store has $3, expected $2"; status=1; fi
}

same packages/stupidsim-linux-x86_64.tar.gz "$(sum < "${package}")" "$(served packages/stupidsim-linux-x86_64.tar.gz)"
same cloud-setup.sh "$(sum < "${root}/linux/cloud-setup.sh")" "$(served cloud-setup.sh)"

x86sim="$(tar xzOf "${package}" --wildcards '*/install.sh' | sed -n 's/^X86SIM_VERSION=//p')"
runtime="$(curl -fsSL --retry 3 "${store}/current.json" | python3 -c 'import json, sys; print(json.load(sys.stdin)["runtime"])')"
if curl -fsS --retry 3 -o /dev/null "${store}/runtimes/${runtime}/warm/x86sim-${x86sim}/device.json"; then
  echo "ok       warm parts for x86Sim ${x86sim} on ${runtime}"
else
  echo "missing  warm parts for x86Sim ${x86sim} on ${runtime}: setup would fail"
  status=1
fi
exit "${status}"
