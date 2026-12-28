#!/bin/bash
# Portable tests for the TriView Mac helper. Safe to run on Linux.
set -eu
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="${ROOT}/install.sh"
FIXTURES="${ROOT}/tests/fixtures"
PASS=0
FAIL=0

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [ "${expected}" = "${actual}" ]; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "${name}"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "${name}"
    printf '    expected: %s\n' "${expected}"
    printf '    actual:   %s\n' "${actual}"
  fi
}

assert_ok() {
  local name="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "${name}"
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  %s\n' "${name}"
  fi
}

assert_fail() {
  local name="$1"
  shift
  if "$@"; then
    FAIL=$((FAIL + 1))
    printf 'not ok  %s (expected failure)\n' "${name}"
  else
    PASS=$((PASS + 1))
    printf 'ok  %s\n' "${name}"
  fi
}

# Source helper functions without running the installer.
TRIVIEW_SETUP_LIB_ONLY=1
# shellcheck source=../install.sh disable=SC1091
. "${INSTALL}"
set +e
set +u
set +o pipefail

# --- config extraction ---
html="$(cat "${FIXTURES}/official-setup.html")"
json="$(extract_setup_config_json "${html}")"
assert_ok "extracts nd-setup-config JSON" test -n "${json}"
assert_eq "reads pinned mac url from official fixture" \
  "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg" \
  "$(json_get_string "${json}" "mac.url")"
assert_eq "reads pinned mac sha256 from official fixture" \
  "b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f" \
  "$(json_get_string "${json}" "mac.sha256")"
assert_eq "reads windows driver url from official fixture" \
  "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Windows-2024.9.13.exe" \
  "$(json_get_string "${json}" "win.url")"

missing_mac_json="$(cat "${FIXTURES}/mac-missing-win-present.json")"
if json_get_string "${missing_mac_json}" "mac.url" >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  missing mac.url must not fall through to the Windows url\n'
else
  PASS=$((PASS + 1))
  printf 'ok  missing mac.url must not fall through to the Windows url\n'
fi
assert_eq "fallback parser reads mac.file without using Windows fields" \
  "TriView-Driver-Mac-2.0.1.pkg" \
  "$(json_get_string_fallback "${missing_mac_json}" "mac.file")"
if json_get_string_fallback "${missing_mac_json}" "mac.url" >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  fallback parser must not return the Windows url for mac.url\n'
else
  PASS=$((PASS + 1))
  printf 'ok  fallback parser must not return the Windows url for mac.url\n'
fi
assert_eq "fallback parser can still read the Windows url when asked" \
  "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Windows-2024.9.13.exe" \
  "$(json_get_string_fallback "${missing_mac_json}" "win.url")"

if grep -Eq '(^|[^[:alnum:]_])python3([^[:alnum:]_]|$)' "${INSTALL}"; then
  FAIL=$((FAIL + 1))
  printf 'not ok  installer must not call python3\n'
else
  PASS=$((PASS + 1))
  printf 'ok  installer must not call python3\n'
fi

# --- URL and hash guards ---
assert_ok "accepts official shopify driver URL" \
  is_allowed_driver_url "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg"
assert_fail "rejects non-https driver URL" \
  is_allowed_driver_url "http://cdn.shopify.com/driver.pkg"
assert_fail "rejects unexpected download host" \
  is_allowed_driver_url "https://evil.example/driver.pkg"
assert_ok "accepts 64-char sha256" \
  is_sha256 "b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f"
assert_fail "rejects short hash" is_sha256 "abc123"

# --- live config handling ---
use_pinned_config
assert_eq "pinned version" "2.0.1" "${MAC_VERSION}"
assert_ok "applies official live config" apply_live_config "${json}"
assert_eq "live config keeps official hash" \
  "b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f" \
  "${MAC_SHA256}"

future_json="$(extract_setup_config_json "$(cat "${FIXTURES}/future-setup.html")")"
assert_ok "accepts a future official version from NomaDesk config" apply_live_config "${future_json}"
assert_eq "future version number" "2.1.0" "${MAC_VERSION}"
assert_eq "future hash is taken from official config" \
  "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" \
  "${MAC_SHA256}"

bad_json="$(extract_setup_config_json "$(cat "${FIXTURES}/untrusted-host-setup.html")")"
use_pinned_config
assert_fail "refuses a driver URL that is not from NomaDesk or Shopify" apply_live_config "${bad_json}"

# resolve_driver_config falls back when the live page is missing
TRIVIEW_SETUP_HTML_FILE="/tmp/triview-missing-setup-page.html"
rm -f "${TRIVIEW_SETUP_HTML_FILE}"
resolve_driver_config >/dev/null
assert_eq "falls back to pinned config when live page is missing" "pinned" "${CONFIG_SOURCE}"
assert_eq "fallback hash is the known official hash" \
  "b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f" \
  "${MAC_SHA256}"

TRIVIEW_SETUP_HTML_FILE="${FIXTURES}/future-setup.html"
resolve_driver_config >/dev/null
assert_eq "uses live config when the setup page is readable" "live" "${CONFIG_SOURCE}"
assert_eq "live resolve picks up future version" "2.1.0" "${MAC_VERSION}"

TRIVIEW_SETUP_HTML_FILE="${FIXTURES}/untrusted-host-setup.html"
resolve_driver_config >/dev/null
assert_eq "untrusted live URL falls back to pinned driver" "pinned" "${CONFIG_SOURCE}"
assert_eq "untrusted live URL does not replace the official download" \
  "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg" \
  "${MAC_URL}"

# Large-page regression: awk used to exit early, SIGPIPE + pipefail aborted
# the installer with status 141 on the real ~435 KB NomaDesk page.
large_html="${tmpdir:-/tmp}/triview-large-setup.html"
python3 - "${FIXTURES}/official-setup.html" "${large_html}" <<'PY'
from pathlib import Path
import sys
src = Path(sys.argv[1]).read_text()
pad = ("<!-- padding after config -->\n" + ("x" * 80 + "\n")) * 6000
Path(sys.argv[2]).write_text(src + pad)
PY
large_bytes="$(wc -c < "${large_html}" | tr -d ' ')"
if [ "${large_bytes}" -ge 500000 ]; then
  PASS=$((PASS + 1))
  printf 'ok  large setup page fixture is at least 500 KB\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  large setup page fixture is at least 500 KB (%s bytes)\n' "${large_bytes}"
fi

if bash -c '
  set -eu
  set -o pipefail
  TRIVIEW_SETUP_LIB_ONLY=1
  # shellcheck disable=SC1091
  . "$1"
  html="$(cat "$2")"
  json="$(extract_setup_config_json "$html")"
  url="$(json_get_string "$json" "mac.url")"
  test "$url" = "https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg"
' _ "${INSTALL}" "${large_html}"; then
  PASS=$((PASS + 1))
  printf 'ok  large setup page extracts Mac config under pipefail\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  large setup page extracts Mac config under pipefail\n'
fi

if bash -c '
  set -eu
  set -o pipefail
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_SETUP_HTML_FILE="$2"
  export TRIVIEW_SETUP_HTML_FILE
  # shellcheck disable=SC1091
  . "$1"
  resolve_driver_config >/dev/null
  test "$CONFIG_SOURCE" = "live"
  test "$MAC_SHA256" = "b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f"
' _ "${INSTALL}" "${large_html}"; then
  PASS=$((PASS + 1))
  printf 'ok  resolve_driver_config survives a large live setup page under pipefail\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  resolve_driver_config survives a large live setup page under pipefail\n'
fi

if bash -c '
  set -eu
  set -o pipefail
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_SETUP_HTML_FILE="$2"
  export TRIVIEW_SETUP_HTML_FILE
  # shellcheck disable=SC1091
  . "$1"
  resolve_driver_config >/dev/null
  test "$CONFIG_SOURCE" = "pinned"
' _ "${INSTALL}" "/tmp/triview-missing-setup-page.html"; then
  PASS=$((PASS + 1))
  printf 'ok  live config read failure falls back to the pinned driver under pipefail\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  live config read failure falls back to the pinned driver under pipefail\n'
fi

assert_eq "safe pkg filename is kept" \
  "TriView-Driver-Mac-2.0.1.pkg" \
  "$(sanitize_pkg_filename "TriView-Driver-Mac-2.0.1.pkg")"
assert_eq "path separators are stripped from the live file name" \
  "evil.pkg" \
  "$(sanitize_pkg_filename "../evil.pkg")"
assert_eq "shell-special characters are rejected in the live file name" \
  "TriView-Driver-Mac.pkg" \
  "$(sanitize_pkg_filename "TriView;rm -rf.pkg")"

TRIVIEW_SETUP_HTML_FILE="${FIXTURES}/unsafe-filename-setup.html"
resolve_driver_config >/dev/null
assert_eq "unsafe live file name is replaced with a safe local name" \
  "TriView-Driver-Mac.pkg" \
  "${MAC_FILE}"

# --- checksum ---
tmpdir="$(mktemp -d /tmp/triview-test.XXXXXX)"
printf 'triview-test-bytes' > "${tmpdir}/sample.bin"
sample_hash="$(sha256_file "${tmpdir}/sample.bin")"
assert_ok "sha256 helper returns a hash" is_sha256 "${sample_hash}"

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_sha256 "${tmpdir}/sample.bin" "${sample_hash}"
) >/dev/null; then
  PASS=$((PASS + 1))
  printf 'ok  matching checksum is accepted\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  matching checksum is accepted\n'
fi

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_sha256 "${tmpdir}/sample.bin" "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
) >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  mismatched checksum is refused\n'
else
  PASS=$((PASS + 1))
  printf 'ok  mismatched checksum is refused\n'
fi

# --- signature ---
assert_ok "trusts the real macOS 27.3 Racer Tech pkgutil output" \
  signature_output_is_trusted "$(cat "${FIXTURES}/pkgutil-ok.txt")"
assert_fail "refuses a different Team ID" \
  signature_output_is_trusted "$(cat "${FIXTURES}/pkgutil-wrong-team.txt")"
assert_fail "refuses an unsigned package" \
  signature_output_is_trusted "$(cat "${FIXTURES}/pkgutil-unsigned.txt")"
assert_fail "refuses a forged leaf certificate that only mentions the Team ID" \
  signature_output_is_trusted "$(cat "${FIXTURES}/pkgutil-forged.txt")"
assert_fail "refuses an untrusted signature status" \
  signature_output_is_trusted "$(cat "${FIXTURES}/pkgutil-untrusted.txt")"

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_MOCK_SIGNATURE_FILE="${FIXTURES}/pkgutil-ok.txt"
  export TRIVIEW_MOCK_SIGNATURE_FILE
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_pkg_signature "${tmpdir}/sample.bin"
) >/dev/null; then
  PASS=$((PASS + 1))
  printf 'ok  verify_pkg_signature accepts mocked Racer Tech signature\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  verify_pkg_signature accepts mocked Racer Tech signature\n'
fi

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_MOCK_SIGNATURE_FILE="${FIXTURES}/pkgutil-wrong-team.txt"
  export TRIVIEW_MOCK_SIGNATURE_FILE
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_pkg_signature "${tmpdir}/sample.bin"
) >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  verify_pkg_signature refuses the wrong signer\n'
else
  PASS=$((PASS + 1))
  printf 'ok  verify_pkg_signature refuses the wrong signer\n'
fi

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_MOCK_SIGNATURE_FILE="${FIXTURES}/pkgutil-forged.txt"
  export TRIVIEW_MOCK_SIGNATURE_FILE
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_pkg_signature "${tmpdir}/sample.bin"
) >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  verify_pkg_signature refuses a forged signature\n'
else
  PASS=$((PASS + 1))
  printf 'ok  verify_pkg_signature refuses a forged signature\n'
fi

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_MOCK_SIGNATURE_FILE="${FIXTURES}/pkgutil-ok.txt"
  TRIVIEW_MOCK_SIGNATURE_STATUS=1
  export TRIVIEW_MOCK_SIGNATURE_FILE TRIVIEW_MOCK_SIGNATURE_STATUS
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  verify_pkg_signature "${tmpdir}/sample.bin"
) >/dev/null 2>&1; then
  FAIL=$((FAIL + 1))
  printf 'not ok  verify_pkg_signature refuses a failed pkgutil status\n'
else
  PASS=$((PASS + 1))
  printf 'ok  verify_pkg_signature refuses a failed pkgutil status\n'
fi

# --- already installed / idempotent detection ---
mkdir -p "${tmpdir}/UsbDisplay.app"
touch "${tmpdir}/com.racer.usbdisplay.plist"
if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_USBDISPLAY_APP="${tmpdir}/UsbDisplay.app"
  TRIVIEW_LAUNCH_AGENT_PLIST="${tmpdir}/com.racer.usbdisplay.plist"
  export TRIVIEW_SETUP_LIB_ONLY TRIVIEW_USBDISPLAY_APP TRIVIEW_LAUNCH_AGENT_PLIST
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  driver_is_installed
) ; then
  PASS=$((PASS + 1))
  printf 'ok  detects an existing driver install\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  detects an existing driver install\n'
fi

if (
  TRIVIEW_SETUP_LIB_ONLY=1
  TRIVIEW_USBDISPLAY_APP="${tmpdir}/missing.app"
  TRIVIEW_LAUNCH_AGENT_PLIST="${tmpdir}/missing.plist"
  export TRIVIEW_SETUP_LIB_ONLY TRIVIEW_USBDISPLAY_APP TRIVIEW_LAUNCH_AGENT_PLIST
  # shellcheck source=../install.sh disable=SC1091
  . "${INSTALL}"
  driver_is_installed
) ; then
  FAIL=$((FAIL + 1))
  printf 'not ok  reports driver missing when files are absent\n'
else
  PASS=$((PASS + 1))
  printf 'ok  reports driver missing when files are absent\n'
fi

# --- non-macOS main path ---
if [ "$(uname -s)" != "Darwin" ]; then
  output="$(bash "${INSTALL}" 2>&1 || true)"
  if printf '%s\n' "${output}" | grep -q "This installer is for a Mac"; then
    PASS=$((PASS + 1))
    printf 'ok  refuses to install on non-macOS with a plain-language error\n'
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  refuses to install on non-macOS with a plain-language error\n'
    printf '%s\n' "${output}"
  fi
  if printf '%s\n' "${output}" | grep -q "Own The Algo"; then
    PASS=$((PASS + 1))
    printf 'ok  installer output names Own The Algo\n'
  else
    FAIL=$((FAIL + 1))
    printf 'not ok  installer output names Own The Algo\n'
  fi
fi

# --- help ---
help_out="$(bash "${INSTALL}" --help)"
if printf '%s\n' "${help_out}" | grep -q "Own The Algo"; then
  PASS=$((PASS + 1))
  printf 'ok  --help names Own The Algo\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  --help names Own The Algo\n'
fi

# --- installer must not disable Gatekeeper or SIP ---
if grep -Eq 'spctl --master-disable|csrutil disable' "${INSTALL}"; then
  FAIL=$((FAIL + 1))
  printf 'not ok  installer must not disable Gatekeeper or SIP\n'
else
  PASS=$((PASS + 1))
  printf 'ok  installer does not disable Gatekeeper or SIP\n'
fi

if grep -q 'INSTALLER_BIN="/usr/sbin/installer"' "${INSTALL}" && grep -q 'INSTALLER_BIN} -pkg' "${INSTALL}" && grep -q 'administrator privileges' "${INSTALL}"; then
  PASS=$((PASS + 1))
  printf 'ok  installer uses /usr/sbin/installer -pkg with administrator privileges\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  installer uses /usr/sbin/installer -pkg with administrator privileges\n'
fi

assert_eq "counts USB DISP side screens from system_profiler output" \
  "2" \
  "$(TRIVIEW_MOCK_DISPLAYS_FILE="${FIXTURES}/displays-usb-disp.txt" count_usb_disp_screens)"
assert_eq "does not treat the built-in display as a TriView screen" \
  "0" \
  "$(TRIVIEW_MOCK_DISPLAYS="Color LCD:
          Resolution: 3024 x 1964 Retina" count_usb_disp_screens)"

if grep -q 'launchctl kickstart -k' "${INSTALL}"; then
  PASS=$((PASS + 1))
  printf 'ok  installer restarts the driver with launchctl kickstart -k\n'
else
  FAIL=$((FAIL + 1))
  printf 'not ok  installer restarts the driver with launchctl kickstart -k\n'
fi

rm -rf "${tmpdir}"
rm -f "${large_html:-}"

printf '\n%s passed, %s failed\n' "${PASS}" "${FAIL}"
if [ "${FAIL}" -ne 0 ]; then
  exit 1
fi
