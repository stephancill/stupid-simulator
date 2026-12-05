#!/bin/bash
# Opens and closes a stupid vault Developer ID release session from GitHub Actions. The vault holds
# the Developer ID key and the App Store Connect key; the run gets a session URL, which
# vault-codesign uses to sign and notarize (ODH_SIGNER=vault in sign-and-notarize.sh).
#
# The run authenticates with its GitHub OIDC token (the job needs `permissions: id-token: write`),
# so no vault secret is stored in GitHub. The vault needs an active developer-id release policy for
# this repository, workflow file and ref, and every session waits for a passkey approval in the
# vault app.
#
#   scripts/vault-session.sh open <bundle id> <version> <build number>
#       waits for approval (until the vault's own approval deadline, at most
#       VAULT_APPROVAL_WAIT_MINUTES, default 315: a GitHub-hosted job is stopped after 6 hours, and
#       building before and signing after need the rest), then appends VAULT_RELEASE_SESSION to
#       $GITHUB_ENV, masked in the log
#   scripts/vault-session.sh close
#       closes the session in $VAULT_RELEASE_SESSION, if any
set -euo pipefail

vault="${STUPID_VAULT_URL:-https://vault.stupidtech.net}"

oidc_token() {
  [ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ] || {
    echo "No GitHub OIDC token: the job needs 'permissions: id-token: write'." >&2
    exit 1
  }
  curl -fsS -H "Authorization: bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" \
    "${ACTIONS_ID_TOKEN_REQUEST_URL}&audience=${vault}" | jq -r '.value'
}

# A non-2xx response's body is the vault's explanation (no policy, wrong bundle, ...), so print it.
vault_call() {
  local response status
  response="$(curl -sS -w '\n%{http_code}' "$@")"
  status="${response##*$'\n'}"
  response="${response%$'\n'*}"
  if [ "${status}" -lt 200 ] || [ "${status}" -ge 300 ]; then
    echo "stupid vault answered HTTP ${status}: ${response}" >&2
    exit 1
  fi
  printf '%s' "${response}"
}

open_session() {
  local bundle_id="$1" version="$2" build_number="$3"
  local created session_id status reply session_url deadline
  created="$(vault_call -X POST "${vault}/v1/release/sessions" \
    -H "Authorization: Bearer $(oidc_token)" -H "Content-Type: application/json" \
    --data "$(jq -cn --arg b "${bundle_id}" --arg v "${version}" --arg n "${build_number}" \
      '{bundle_ids: [$b], version: $v, build_number: $n}')")"
  session_id="$(jq -r '.session_id' <<<"${created}")"
  [ "$(jq -r '.kind' <<<"${created}")" = developer-id ] || {
    echo "The vault policy for this workflow is not a Developer ID policy: ${created}" >&2
    exit 1
  }
  echo "Asked stupid vault for Developer ID session ${session_id}; approve it in the vault app."

  # As long as the vault keeps the request open (6 hours), up to what the job can afford.
  wait_minutes="${VAULT_APPROVAL_WAIT_MINUTES:-315}"
  vault_expires="$(jq -r '.approval_expires_at // empty' <<<"${created}")"
  if [ -n "${vault_expires}" ]; then
    vault_left=$(( $(date -u -j -f "%Y-%m-%dT%H:%M:%S" "${vault_expires%%.*}" +%s 2>/dev/null \
      || date -u -d "${vault_expires}" +%s) - $(date -u +%s) ))
    [ "${vault_left}" -lt $((wait_minutes * 60)) ] && wait_minutes=$((vault_left / 60))
  fi
  echo "Waiting up to ${wait_minutes} minutes for the approval."
  deadline=$((SECONDS + wait_minutes * 60))
  next_reminder=$((SECONDS + 900))
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    # A fresh token each time: GitHub's expire within minutes.
    reply="$(vault_call "${vault}/v1/release/sessions/${session_id}" \
      -H "Authorization: Bearer $(oidc_token)")"
    status="$(jq -r '.status' <<<"${reply}")"
    case "${status}" in
      APPROVED | ACTIVE)
        session_url="$(jq -r '.session_url // empty' <<<"${reply}")"
        [ -n "${session_url}" ] || {
          echo "Session ${session_id} is ${status} but its URL was already handed out." >&2
          exit 1
        }
        echo "::add-mask::${session_url}"
        echo "VAULT_RELEASE_SESSION=${session_url}" >> "${GITHUB_ENV}"
        echo "Session ${session_id} approved."
        return
        ;;
      PENDING_APPROVAL)
        if [ "${SECONDS}" -ge "${next_reminder}" ]; then
          echo "Still waiting for approval of ${session_id} ($(((deadline - SECONDS) / 60)) minutes left)."
          next_reminder=$((SECONDS + 900))
        fi
        sleep 5
        ;;
      *)
        echo "Session ${session_id} ended as ${status} without approval." >&2
        exit 1
        ;;
    esac
  done
  echo "Session ${session_id} was not approved within ${wait_minutes} minutes." >&2
  exit 1
}

close_session() {
  if [ -z "${VAULT_RELEASE_SESSION:-}" ]; then
    echo "No session to close."
    return
  fi
  # Closing deletes the session's grant; an already closed session answers 410, which is fine.
  curl -sS -o /dev/null -X DELETE "${VAULT_RELEASE_SESSION}" || true
  echo "Session closed."
}

case "${1:-}" in
  open)
    [ "$#" -eq 4 ] || { echo "Usage: $0 open <bundle id> <version> <build number>" >&2; exit 1; }
    open_session "$2" "$3" "$4"
    ;;
  close) close_session ;;
  *)
    echo "Usage: $0 open <bundle id> <version> <build number> | close" >&2
    exit 1
    ;;
esac
