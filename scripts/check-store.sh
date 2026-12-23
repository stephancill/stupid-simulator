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
# Asked for twice: with a query string, which gets past Cloudflare's cache to the bucket, and without, as
# cloud-setup.sh up to 0.8.12 asks. The cache keeps serving a replaced file for up to 4 hours.
same() {
  local expected bucket cached
  expected="$(sum < "$2")"
  bucket="$(curl -fsSL --retry 3 "${store}/$1?check=$$" | sum)"
  cached="$(curl -fsSL --retry 3 "${store}/$1" | sum)"
  if [ "${bucket}" != "${expected}" ]; then
    echo "outdated $1: the store has ${bucket}, expected ${expected}"; status=1
  elif [ "${cached}" != "${expected}" ]; then
    echo "cached   $1: the store has the new file, but Cloudflare still serves ${cached}; purge ${store}/$1"; status=1
  else
    echo "ok       $1"
  fi
}

same packages/stupidsim-linux-x86_64.tar.gz "${package}"
same cloud-setup.sh "${root}/linux/cloud-setup.sh"

x86sim="$(tar xzOf "${package}" --wildcards '*/install.sh' | sed -n 's/^X86SIM_VERSION=//p')"
runtime="$(curl -fsSL --retry 3 "${store}/current.json" | python3 -c 'import json, sys; print(json.load(sys.stdin)["runtime"])')"
if curl -fsS --retry 3 -o /dev/null "${store}/runtimes/${runtime}/warm/x86sim-${x86sim}/device.json"; then
  echo "ok       warm parts for x86Sim ${x86sim} on ${runtime}"
else
  echo "missing  warm parts for x86Sim ${x86sim} on ${runtime}: setup would fail"
  status=1
fi
exit "${status}"
