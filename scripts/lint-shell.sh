#!/bin/sh
#
# Lint every shell script in a files/ overlay tree: POSIX syntax (sh -n), the
# executable bit, and shellcheck at warning level when it is installed.
# Scripts are found by their '#!/bin/sh' shebang. procd init scripts
# ('#!/bin/sh /etc/rc.common') skip the two checks rc.common makes
# meaningless: SC2034 (START/USE_PROCD are read by rc.common) and SC2154
# (variables filled by config_get).
#
# Used by the PR gate on ./files and by validate-static.sh on the merged
# public + site tree.
#
# Usage: scripts/lint-shell.sh <files-dir>
# Env:   REQUIRE_SHELLCHECK=1  fail instead of skipping when shellcheck is missing

set -eu

DIR="${1:?usage: lint-shell.sh <files-dir>}"

have_sc=""
command -v shellcheck >/dev/null 2>&1 && have_sc=1
if [ -z "${have_sc}" ]; then
  if [ "${REQUIRE_SHELLCHECK:-0}" = "1" ]; then
    echo "FAIL: shellcheck is not installed" >&2
    exit 1
  fi
  echo "  note: shellcheck not installed, syntax and mode checks only"
fi

LIST="$(mktemp)"
trap 'rm -f "${LIST}"' EXIT
find "${DIR}" -type f | sort > "${LIST}"

fail=0
count=0
while IFS= read -r f; do
  first="$(head -n 1 "${f}")"
  case "${first}" in
    '#!/bin/sh'*) ;;
    *) continue ;;
  esac
  count=$((count + 1))
  bad=""

  if ! sh -n "${f}"; then
    echo "FAIL: shell syntax error: ${f}" >&2
    fail=1
    continue
  fi
  # uci-defaults and hotplug.d scripts are sourced, so their mode is
  # irrelevant; everything else (init.d, rc.button, sbin, ...) is executed.
  case "${f}" in
    */etc/uci-defaults/*|*/etc/hotplug.d/*) ;;
    *)
      if [ ! -x "${f}" ]; then
        echo "FAIL: not executable: ${f}" >&2
        bad=1
      fi
      ;;
  esac
  if [ -n "${have_sc}" ]; then
    exclude=""
    [ "${first}" = '#!/bin/sh /etc/rc.common' ] && exclude="--exclude=SC2034,SC2154"
    # shellcheck disable=SC2086 # ${exclude} is empty or a single flag
    if ! shellcheck --shell=sh --severity=warning ${exclude} "${f}"; then
      echo "FAIL: shellcheck: ${f}" >&2
      bad=1
    fi
  fi
  if [ -n "${bad}" ]; then
    fail=1
  else
    echo "  ok: ${f#"${DIR}"/}"
  fi
done < "${LIST}"

[ "${fail}" -eq 0 ] || exit 1
echo "  ${count} shell scripts linted"
