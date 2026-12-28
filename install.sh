#!/bin/bash
# TriView setup helper for macOS
# Provided by Own The Algo (https://ownthealgo.com)
# Independent community guide. Not affiliated with NomaDesk or Racer Tech.
#
# Downloads the official NomaDesk Mac driver, verifies it, installs it with
# the user's administrator approval, then walks through Screen Recording.

# bash 3.2 compatible (the /bin/bash that ships with macOS).

set -eu
set -o pipefail 2>/dev/null || true

# ---------------------------------------------------------------------------
# Pinned official driver (NomaDesk TriView Mac 2.0.1). Used when the live
# setup page cannot be read. A future official version is accepted only when
# NomaDesk publishes a new URL + SHA-256 and the package is still signed by
# Racer Tech Co., LTD (Team ID 4U399Q8N9C).
# ---------------------------------------------------------------------------
PINNED_MAC_VERSION="2.0.1"
PINNED_MAC_FILE="TriView-Driver-Mac-2.0.1.pkg"
PINNED_MAC_URL="https://cdn.shopify.com/s/files/1/0762/1853/2096/files/TriView-Driver-Mac-2.0.1.pkg"
PINNED_MAC_SHA256="b9d3faa469a32283fe2219a097b9687c23d1a26469cbe083e48e156b67b78a9f"
REQUIRED_TEAM_ID="4U399Q8N9C"
REQUIRED_LEAF_CERT="Developer ID Installer: Racer Tech Co.,LTD (4U399Q8N9C)"
REQUIRED_ROOT_CERT="Apple Root CA"
REQUIRED_STATUS_TEXT="signed by a developer certificate issued by Apple"
SAFE_PKG_FALLBACK="TriView-Driver-Mac.pkg"
INSTALLER_BIN="/usr/sbin/installer"
OFFICIAL_SETUP_PAGE="https://www.thenomadesk.com/pages/triview-setup"
OFFICIAL_DRIVER_PAGE="https://www.thenomadesk.com/driver"
OFFICIAL_SUPPORT="support@thenomadesk.com"
PAGES_URL="https://ownthealgo.github.io/nomadesk-triview-driver-fix/"
OTA_HOME="https://ownthealgo.com"
OTA_GITHUB="https://github.com/OwnTheAlgo"

USBDISPLAY_APP="${TRIVIEW_USBDISPLAY_APP:-/Applications/RacerUSB/UsbDisplay.app}"
USBDISPLAY_BUNDLE_ID="com.racertech.Neptunus"
LAUNCH_AGENT_PLIST="${TRIVIEW_LAUNCH_AGENT_PLIST:-/Library/LaunchAgents/com.racer.usbdisplay.plist}"
LAUNCH_AGENT_LABEL="com.racer.usbdisplay"
UNINSTALL_APP="/Applications/RacerUSB/UninstallGeneralUSBDisplay.app"

SCREEN_CAPTURE_URL="x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
SCREEN_CAPTURE_URL_LEGACY="x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
DISPLAYS_URL="x-apple.systempreferences:com.apple.Displays-Settings.extension"
DISPLAYS_URL_LEGACY="x-apple.systempreferences:com.apple.preference.displays"

# Runtime state
TRIVIEW_TMP=""
MAC_VERSION=""
MAC_FILE=""
MAC_URL=""
MAC_SHA256=""
CONFIG_SOURCE=""

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------
say() {
  printf '%s\n' "$*"
}

say_blank() {
  printf '\n'
}

banner() {
  say_blank
  say "============================================================"
  say "  TriView setup for Mac"
  say "  Provided by Own The Algo"
  say "  ${OTA_HOME}  ·  ${OTA_GITHUB}"
  say "============================================================"
  say "This is an independent community guide. It is not affiliated"
  say "with NomaDesk or Racer Tech. The driver itself is downloaded"
  say "from NomaDesk and is never bundled with this helper."
  say_blank
}

fail() {
  say_blank
  say "Sorry — setup could not finish."
  say "$*"
  say_blank
  say "You can download the official driver yourself here:"
  say "  ${OFFICIAL_DRIVER_PAGE}"
  say "NomaDesk support: ${OFFICIAL_SUPPORT}"
  say "This guide: ${PAGES_URL}"
  cleanup
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------
cleanup() {
  if [ -n "${TRIVIEW_TMP}" ] && [ -d "${TRIVIEW_TMP}" ]; then
    rm -rf "${TRIVIEW_TMP}"
  fi
  TRIVIEW_TMP=""
}

# ---------------------------------------------------------------------------
# Platform
# ---------------------------------------------------------------------------
is_macos() {
  [ "$(uname -s 2>/dev/null || true)" = "Darwin" ]
}

require_macos() {
  if [ "${TRIVIEW_SKIP_MACOS_CHECK:-}" = "1" ]; then
    return 0
  fi
  if ! is_macos; then
    fail "This installer is for a Mac. Open ${PAGES_URL} on your MacBook, then run the command there."
  fi
}

mac_arch() {
  uname -m 2>/dev/null || echo unknown
}

warn_if_unsupported_mac() {
  local arch major
  arch="$(mac_arch)"
  if [ "${arch}" != "arm64" ]; then
    say "Note: TriView is supported on Macs with an Apple chip (M1 or later)."
    say "This Mac reports architecture '${arch}'. Setup will continue, but the"
    say "screens may not work on an Intel Mac."
    say_blank
  fi
  major="$(sw_vers -productVersion 2>/dev/null | awk -F. '{print $1}')"
  if [ -n "${major}" ] && [ "${major}" -lt 12 ] 2>/dev/null; then
    say "Note: this guide was checked on a recent macOS. Your Mac reports"
    say "macOS ${major}. If a settings page does not open, use System Settings"
    say "or System Preferences by hand."
    say_blank
  fi
}

# ---------------------------------------------------------------------------
# Config parsing (portable — used by tests on Linux too)
# ---------------------------------------------------------------------------
# Write text to a temp file so later tools can read it without a pipeline.
# Piping into awk/sed/grep that exit early sends SIGPIPE to the writer;
# with pipefail that becomes status 141 and set -e aborts the installer.
write_temp_text() {
  local text="$1"
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/triview-text.XXXXXX")" || return 1
  printf '%s' "${text}" > "${tmp}"
  printf '%s' "${tmp}"
}

# Extract the JSON body of <script id="nd-setup-config"> from HTML.
# Reads from a file so awk can stop without SIGPIPE on a large page.
extract_setup_config_json() {
  local html="$1"
  local tmp json
  tmp="$(write_temp_text "${html}")" || return 1
  json="$(awk '
    BEGIN { grab=0 }
    {
      line=$0
      if (grab==0 && line ~ /id=["'\'']nd-setup-config["'\'']/) {
        grab=1
        sub(/^.*id=["'\'']nd-setup-config["'\''][^>]*>/, "", line)
      }
      if (grab==1) {
        if (line ~ /<\/script>/) {
          sub(/<\/script>.*$/, "", line)
          printf "%s", line
          exit
        }
        printf "%s", line
      }
    }
  ' "${tmp}")"
  rm -f "${tmp}"
  printf '%s' "${json}"
}

# Extract the {...} object for a top-level JSON key. Used by the fallback
# parser so a missing Mac field cannot pick up the Windows driver values.
json_object_slice() {
  local json="$1"
  local key="$2"
  local tmp slice status
  tmp="$(write_temp_text "${json}")" || return 1
  local had_errexit=0
  case $- in *e*) had_errexit=1 ;; esac
  set +e
  slice="$(awk -v key="${key}" '
    { s = s $0 }
    END {
      needle = "\"" key "\""
      pos = index(s, needle)
      if (pos == 0) exit 1
      rest = substr(s, pos + length(needle))
      sub(/^[[:space:]]*:[[:space:]]*/, "", rest)
      if (substr(rest, 1, 1) != "{") exit 1
      depth = 0
      out = ""
      for (i = 1; i <= length(rest); i++) {
        c = substr(rest, i, 1)
        out = out c
        if (c == "{") depth++
        else if (c == "}") {
          depth--
          if (depth == 0) {
            print out
            exit 0
          }
        }
      }
      exit 1
    }
  ' "${tmp}")"
  status=$?
  if [ "${had_errexit}" -eq 1 ]; then
    set -e
  fi
  rm -f "${tmp}"
  [ "${status}" -eq 0 ] || return 1
  printf '%s' "${slice}"
}

# Nested fallback parser. Looks only inside the requested object, never at
# the first matching key in the whole document.
json_get_string_fallback() {
  local json="$1"
  local key="$2"
  local parent field slice value
  parent="${key%%.*}"
  field="${key#*.}"
  if [ "${parent}" = "${key}" ]; then
    slice="${json}"
    field="${key}"
  else
    slice="$(json_object_slice "${json}" "${parent}")" || return 1
  fi
  value="$(printf '%s\n' "${slice}" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p")"
  value="${value%%$'\n'*}"
  [ -n "${value}" ] || return 1
  printf '%s' "${value}"
}

json_get_string_plutil() {
  local json="$1"
  local key="$2"
  local tmp out
  [ -x /usr/bin/plutil ] || return 1
  tmp="$(mktemp "${TMPDIR:-/tmp}/triview-json.XXXXXX")" || return 1
  printf '%s' "${json}" > "${tmp}.json"
  if out="$(/usr/bin/plutil -extract "${key}" raw -o - "${tmp}.json" 2>/dev/null)"; then
    rm -f "${tmp}" "${tmp}.json"
    [ -n "${out}" ] || return 1
    printf '%s' "${out}"
    return 0
  fi
  rm -f "${tmp}" "${tmp}.json"
  return 1
}

json_get_string_osascript() {
  local json="$1"
  local key="$2"
  local out
  [ -x /usr/bin/osascript ] || return 1
  out="$(/usr/bin/osascript -l JavaScript -e '
    function run(argv) {
      var data = JSON.parse(argv[0]);
      var cur = data;
      var parts = argv[1].split(".");
      for (var i = 0; i < parts.length; i++) {
        if (cur === null || typeof cur !== "object" || cur[parts[i]] === undefined || cur[parts[i]] === null) {
          throw new Error("missing");
        }
        cur = cur[parts[i]];
      }
      return String(cur);
    }
  ' -- "${json}" "${key}" 2>/dev/null)" || return 1
  [ -n "${out}" ] || return 1
  printf '%s' "${out}"
}

json_get_string_perl() {
  local json="$1"
  local key="$2"
  local perl_bin=""
  if [ -x /usr/bin/perl ]; then
    perl_bin="/usr/bin/perl"
  elif command -v perl >/dev/null 2>&1; then
    perl_bin="$(command -v perl)"
  else
    return 1
  fi
  local tmp value status
  tmp="$(write_temp_text "${json}")" || return 1
  local had_errexit=0
  case $- in *e*) had_errexit=1 ;; esac
  # The Perl program must stay in single quotes so the shell does not expand it.
  set +e
  # shellcheck disable=SC2016
  value="$("${perl_bin}" -MJSON::PP -e '
    my $key = shift;
    my $path = shift;
    open my $fh, "<", $path or exit 1;
    local $/;
    my $raw = <$fh>;
    close $fh;
    my $data = eval { JSON::PP->new->decode($raw) };
    exit 1 unless $data && ref($data) eq "HASH";
    my $cur = $data;
    for my $part (split /\./, $key) {
      exit 1 unless ref($cur) eq "HASH" && exists $cur->{$part};
      $cur = $cur->{$part};
    }
    exit 1 unless defined $cur;
    print $cur;
  ' "${key}" "${tmp}")"
  status=$?
  if [ "${had_errexit}" -eq 1 ]; then
    set -e
  fi
  rm -f "${tmp}"
  [ "${status}" -eq 0 ] || return 1
  printf '%s' "${value}"
}

# Pull a string field from a JSON object using tools that ship with macOS.
# Do not call the system Python stub: on a stock Mac it asks to install
# Xcode Command Line Tools.
json_get_string() {
  local json="$1"
  local key="$2"
  local value=""
  if value="$(json_get_string_plutil "${json}" "${key}")"; then
    printf '%s' "${value}"
    return 0
  fi
  if value="$(json_get_string_osascript "${json}" "${key}")"; then
    printf '%s' "${value}"
    return 0
  fi
  if value="$(json_get_string_perl "${json}" "${key}")"; then
    printf '%s' "${value}"
    return 0
  fi
  json_get_string_fallback "${json}" "${key}"
}

sanitize_pkg_filename() {
  local name="$1"
  name="${name##*/}"
  name="${name##*\\}"
  case "${name}" in
    ""|*[!A-Za-z0-9._-]*)
      printf '%s' "${SAFE_PKG_FALLBACK}"
      return 0
      ;;
  esac
  case "${name}" in
    *.pkg) printf '%s' "${name}" ;;
    *) printf '%s' "${SAFE_PKG_FALLBACK}" ;;
  esac
}

posix_single_quote() {
  local raw quoted
  raw="$1"
  quoted="$(printf '%s' "${raw}" | sed "s/'/'\\\\''/g")"
  printf "'%s'" "${quoted}"
}

is_sha256() {
  case "$1" in
    *[!0-9a-fA-F]*|"") return 1 ;;
  esac
  [ "${#1}" -eq 64 ]
}

is_https_url() {
  case "$1" in
    https://?*) return 0 ;;
    *) return 1 ;;
  esac
}

# Only download from NomaDesk / Shopify CDN hosts used by the official page.
is_allowed_driver_url() {
  local url="$1"
  is_https_url "${url}" || return 1
  case "${url}" in
    https://cdn.shopify.com/*|https://www.thenomadesk.com/*|https://thenomadesk.com/*) return 0 ;;
    *) return 1 ;;
  esac
}

normalize_sha256() {
  printf '%s' "$1" | tr 'A-F' 'a-f'
}

use_pinned_config() {
  MAC_VERSION="${PINNED_MAC_VERSION}"
  MAC_FILE="${PINNED_MAC_FILE}"
  MAC_URL="${PINNED_MAC_URL}"
  MAC_SHA256="${PINNED_MAC_SHA256}"
  CONFIG_SOURCE="pinned"
}

# Apply live NomaDesk config when it is complete and safe. Always keep the
# Racer Tech Team ID requirement; the live page cannot change that.
apply_live_config() {
  local json="$1"
  local url sha file version
  url="$(json_get_string "${json}" "mac.url" || true)"
  sha="$(json_get_string "${json}" "mac.sha256" || true)"
  file="$(json_get_string "${json}" "mac.file" || true)"
  version="$(json_get_string "${json}" "mac.version" || true)"

  if [ -z "${url}" ] || [ -z "${sha}" ]; then
    return 1
  fi
  sha="$(normalize_sha256 "${sha}")"
  if ! is_sha256 "${sha}"; then
    return 1
  fi
  if ! is_allowed_driver_url "${url}"; then
    return 1
  fi
  MAC_URL="${url}"
  MAC_SHA256="${sha}"
  MAC_FILE="$(sanitize_pkg_filename "${file:-$SAFE_PKG_FALLBACK}")"
  MAC_VERSION="${version:-unknown}"
  CONFIG_SOURCE="live"
  return 0
}

fetch_live_setup_html() {
  if [ -n "${TRIVIEW_SETUP_HTML_FILE:-}" ]; then
    cat "${TRIVIEW_SETUP_HTML_FILE}"
    return 0
  fi
  if [ -n "${TRIVIEW_SETUP_HTML:-}" ]; then
    printf '%s' "${TRIVIEW_SETUP_HTML}"
    return 0
  fi
  need_cmd curl || return 1
  curl -fsSL --max-time 25 "${OFFICIAL_SETUP_PAGE}"
}

fallback_to_pinned_config() {
  local reason="$1"
  use_pinned_config
  say "${reason}"
  say "Using Mac driver ${PINNED_MAC_VERSION}."
  return 0
}

resolve_driver_config() {
  local html="" json=""
  use_pinned_config
  if ! html="$(fetch_live_setup_html 2>/dev/null)"; then
    fallback_to_pinned_config "Could not read the live NomaDesk setup page."
    return 0
  fi
  if [ -z "${html}" ]; then
    fallback_to_pinned_config "Could not read the live NomaDesk setup page."
    return 0
  fi
  if ! json="$(extract_setup_config_json "${html}")"; then
    fallback_to_pinned_config "The live NomaDesk driver details could not be read."
    return 0
  fi
  if [ -z "${json}" ]; then
    fallback_to_pinned_config "The NomaDesk setup page did not include driver details."
    return 0
  fi
  if apply_live_config "${json}"; then
    if [ "${MAC_SHA256}" != "${PINNED_MAC_SHA256}" ] || [ "${MAC_URL}" != "${PINNED_MAC_URL}" ]; then
      say "NomaDesk lists Mac driver ${MAC_VERSION}. This helper will download"
      say "that official file and still require the Racer Tech signature."
    else
      say "NomaDesk lists Mac driver ${MAC_VERSION}."
    fi
    return 0
  fi
  fallback_to_pinned_config "The live NomaDesk driver details looked incomplete."
  return 0
}

# ---------------------------------------------------------------------------
# Download + verify
# ---------------------------------------------------------------------------
sha256_file() {
  local path="$1"
  local line=""
  if need_cmd shasum; then
    line="$(shasum -a 256 "${path}")" || return 1
  elif need_cmd sha256sum; then
    line="$(sha256sum "${path}")" || return 1
  else
    return 1
  fi
  printf '%s' "${line%% *}"
}

verify_sha256() {
  local path="$1"
  local expected="$2"
  local actual
  expected="$(normalize_sha256 "${expected}")"
  actual="$(sha256_file "${path}" || true)"
  actual="$(normalize_sha256 "${actual}")"
  if [ -z "${actual}" ]; then
    fail "This Mac could not check the download. Nothing was installed."
  fi
  if [ "${actual}" != "${expected}" ]; then
    fail "The downloaded driver did not match the official checksum, so it was not installed.
Expected: ${expected}
Got:      ${actual}
Please download the driver from ${OFFICIAL_DRIVER_PAGE}"
  fi
  say "Checksum matches the official NomaDesk driver."
}

# Parse pkgutil --check-signature output. A substring match on the Team ID
# is not enough: the leaf certificate, Apple status, and root CA must match.
signature_output_is_trusted() {
  local text="$1"
  local line trimmed
  local status_ok=0
  local leaf=""
  local last_cert=""
  local cert_name

  while IFS= read -r line || [ -n "${line}" ]; do
    trimmed="${line#"${line%%[![:space:]]*}"}"
    trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
    case "${trimmed}" in
      Status:*)
        case "${trimmed}" in
          *"${REQUIRED_STATUS_TEXT}"*) status_ok=1 ;;
        esac
        ;;
    esac
    case "${trimmed}" in
      [0-9]*.*)
        cert_name="${trimmed#*. }"
        if [ -z "${leaf}" ]; then
          leaf="${cert_name}"
        fi
        last_cert="${cert_name}"
        ;;
    esac
  done <<EOF
${text}
EOF

  [ "${status_ok}" -eq 1 ] || return 1
  [ "${leaf}" = "${REQUIRED_LEAF_CERT}" ] || return 1
  [ "${last_cert}" = "${REQUIRED_ROOT_CERT}" ] || return 1
  return 0
}

# Kept for older tests; now requires the full pkgutil checks.
signature_text_is_trusted() {
  signature_output_is_trusted "$1"
}

read_pkg_signature() {
  local path="$1"
  if [ -n "${TRIVIEW_MOCK_SIGNATURE:-}" ]; then
    printf '%s' "${TRIVIEW_MOCK_SIGNATURE}"
    return "${TRIVIEW_MOCK_SIGNATURE_STATUS:-0}"
  fi
  if [ -n "${TRIVIEW_MOCK_SIGNATURE_FILE:-}" ]; then
    cat "${TRIVIEW_MOCK_SIGNATURE_FILE}"
    return "${TRIVIEW_MOCK_SIGNATURE_STATUS:-0}"
  fi
  if [ -x /usr/sbin/pkgutil ]; then
    /usr/sbin/pkgutil --check-signature "${path}"
  else
    pkgutil --check-signature "${path}"
  fi
}

verify_pkg_signature() {
  local path="$1"
  local text status had_errexit=0
  case $- in *e*) had_errexit=1 ;; esac
  set +e
  text="$(read_pkg_signature "${path}" 2>&1)"
  status=$?
  if [ "${had_errexit}" -eq 1 ]; then
    set -e
  fi
  if [ "${status}" -ne 0 ] || [ -z "${text}" ]; then
    fail "The driver package signature could not be verified, so it was not installed.
Please download the driver from ${OFFICIAL_DRIVER_PAGE}"
  fi
  if ! signature_output_is_trusted "${text}"; then
    fail "The driver is not signed by Racer Tech Co., LTD (Team ID ${REQUIRED_TEAM_ID}), so it was not installed.
Please download the driver from ${OFFICIAL_DRIVER_PAGE}"
  fi
  say "Signature is from Racer Tech Co., LTD (Team ID ${REQUIRED_TEAM_ID})."
}

download_driver() {
  local dest="$1"
  say "Downloading the official Mac driver from NomaDesk..."
  if [ -n "${TRIVIEW_MOCK_PKG:-}" ]; then
    cp "${TRIVIEW_MOCK_PKG}" "${dest}"
    return 0
  fi
  if ! curl -fL --retry 3 --retry-delay 2 --max-time 120 -o "${dest}" "${MAC_URL}"; then
    fail "The driver could not be downloaded. Check your internet connection and try again."
  fi
  if [ ! -s "${dest}" ]; then
    fail "The download was empty. Nothing was installed."
  fi
}

# ---------------------------------------------------------------------------
# Install state
# ---------------------------------------------------------------------------
driver_is_installed() {
  [ -d "${USBDISPLAY_APP}" ] && [ -f "${LAUNCH_AGENT_PLIST}" ]
}

# ---------------------------------------------------------------------------
# macOS actions
# ---------------------------------------------------------------------------
run_as_admin() {
  local script="$1"
  # Shows the normal macOS password prompt. Does not disable Gatekeeper or SIP.
  osascript - "${script}" <<'APPLESCRIPT'
on run argv
  set cmd to item 1 of argv
  do shell script cmd with administrator privileges
end run
APPLESCRIPT
}

install_pkg() {
  local pkg="$1"
  local quoted
  quoted="$(posix_single_quote "${pkg}")"
  say "macOS will ask for your Mac password so the driver can be installed."
  say "This is the same password you use to unlock this Mac."
  if ! run_as_admin "${INSTALLER_BIN} -pkg ${quoted} -target /"; then
    fail "The driver was not installed. If you cancelled the password prompt, run this helper again when you are ready."
  fi
  if ! driver_is_installed; then
    fail "The installer finished, but UsbDisplay was not found in Applications. Please try the official driver page: ${OFFICIAL_DRIVER_PAGE}"
  fi
  say "The driver is installed."
}

gui_domain() {
  printf 'gui/%s' "$(id -u)"
}

start_launch_agent() {
  local domain
  domain="$(gui_domain)"
  say "Starting the TriView display helper..."
  if [ ! -f "${LAUNCH_AGENT_PLIST}" ]; then
    fail "The driver launch helper is missing (${LAUNCH_AGENT_PLIST}). Try installing again."
  fi
  launchctl bootstrap "${domain}" "${LAUNCH_AGENT_PLIST}" >/dev/null 2>&1 || true
  launchctl enable "${domain}/${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || true
  launchctl kickstart "${domain}/${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || \
    launchctl start "${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || true
}

restart_launch_agent() {
  local domain
  domain="$(gui_domain)"
  say "Restarting the TriView display helper..."
  launchctl kickstart -k "${domain}/${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || \
    launchctl start "${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || true
}

open_url() {
  local url="$1"
  local fallback="${2:-}"
  if open "${url}" >/dev/null 2>&1; then
    return 0
  fi
  if [ -n "${fallback}" ]; then
    open "${fallback}" >/dev/null 2>&1 || true
  fi
}

prompt_tty() {
  local message="$1"
  local reply=""
  say_blank
  say "${message}"
  if [ "${TRIVIEW_ASSUME_YES:-}" = "1" ]; then
    say "(Continuing automatically.)"
    return 0
  fi
  if [ -r /dev/tty ]; then
    printf 'Press Return to continue... '
    IFS= read -r reply </dev/tty || true
  else
    printf 'Press Return to continue... '
    IFS= read -r reply || true
  fi
  : "${reply}"
}

displays_text() {
  if [ -n "${TRIVIEW_MOCK_DISPLAYS:-}" ]; then
    printf '%s' "${TRIVIEW_MOCK_DISPLAYS}"
    return 0
  fi
  if [ -n "${TRIVIEW_MOCK_DISPLAYS_FILE:-}" ]; then
    cat "${TRIVIEW_MOCK_DISPLAYS_FILE}"
    return 0
  fi
  if need_cmd system_profiler; then
    system_profiler SPDisplaysDataType 2>/dev/null || true
  fi
}

count_usb_disp_screens() {
  # The side screens appear as "USB DISP:" entries in SPDisplaysDataType.
  local text count
  text="$(displays_text)"
  count=0
  while IFS= read -r line || [ -n "${line}" ]; do
    case "${line}" in
      *"USB DISP:"*) count=$((count + 1)) ;;
    esac
  done <<EOF
${text}
EOF
  printf '%s' "${count}"
}

usb_triview_displays_present() {
  local text=""
  if need_cmd ioreg; then
    text="$(ioreg -p IOUSB -l -w0 2>/dev/null || true)"
    case "${text}" in
      *"USB DISP"*) return 0 ;;
    esac
  fi
  if need_cmd system_profiler; then
    text="$(system_profiler SPUSBDataType 2>/dev/null || true)"
    case "${text}" in
      *"USB DISP"*) return 0 ;;
    esac
  fi
  return 1
}

wait_for_side_screens() {
  local i=0
  local count=0
  local attempts=15
  if [ -n "${TRIVIEW_MOCK_DISPLAYS:-}" ] || [ -n "${TRIVIEW_MOCK_DISPLAYS_FILE:-}" ]; then
    attempts=1
  fi
  while [ "${i}" -lt "${attempts}" ]; do
    count="$(count_usb_disp_screens)"
    if [ "${count}" -ge 2 ] 2>/dev/null; then
      printf '%s' "${count}"
      return 0
    fi
    i=$((i + 1))
    if [ "${i}" -lt "${attempts}" ]; then
      sleep 1
    fi
  done
  printf '%s' "${count}"
}

report_screen_status() {
  local screens usb_ok
  screens="$(wait_for_side_screens)"
  usb_ok=0
  if usb_triview_displays_present; then
    usb_ok=1
  fi
  say_blank
  if [ "${screens}" -ge 2 ] 2>/dev/null; then
    say "Both TriView side screens look online."
  elif [ "${screens}" -eq 1 ] 2>/dev/null; then
    say "Only one TriView side screen is showing so far."
    say "If the other stays dark, confirm Screen Recording is allowed for UsbDisplay,"
    say "then run this helper again."
  elif [ "${usb_ok}" -eq 1 ]; then
    say "The TriView is plugged in, but macOS is not showing both extra screens yet."
    say "If they stay dark, confirm Screen Recording is allowed for UsbDisplay,"
    say "then run this helper again."
  else
    say "The extra screens are not showing yet."
    say "Check that the cable is in the TriView port marked V (not P), then"
    say "wait a few seconds. Port P is power only."
  fi
}

guide_screen_recording() {
  say_blank
  say "------------------------------------------------------------"
  say "Allow Screen Recording for UsbDisplay"
  say "------------------------------------------------------------"
  say "macOS needs your permission before the side screens can show"
  say "your desktop. Nothing is recorded or saved. The driver copies"
  say "the picture and sends it down the USB cable."
  say_blank
  say "System Settings will open to Screen & System Audio Recording."
  say "On recent macOS, UsbDisplay is often missing from the list."
  say "If you do not see it:"
  say "  1. Click the + button under the top list."
  say "  2. Open Applications, then RacerUSB, then UsbDisplay."
  say "  3. Click Open, then turn UsbDisplay on."
  say "  4. Enter your Mac password if asked."
  say_blank
  say "UsbDisplay is a background app (${USBDISPLAY_BUNDLE_ID})."
  say "Double-clicking it will not open a window. That is normal."
  say_blank
  say "You do not need Full Disk Access. Accessibility is optional;"
  say "the screens worked with Screen Recording alone."
  open_url "${SCREEN_CAPTURE_URL}" "${SCREEN_CAPTURE_URL_LEGACY}"
  prompt_tty "When UsbDisplay is allowed, come back here."
}

finish_arrangement() {
  say_blank
  say "Displays settings will open so you can drag the screens into"
  say "left, center, and right to match your desk."
  open_url "${DISPLAYS_URL}" "${DISPLAYS_URL_LEGACY}"
  say_blank
  say "You're ready. Next time, plug in one cable and the screens"
  say "should come on by themselves."
  say_blank
  say "Need help? ${OFFICIAL_SUPPORT}"
  say "Guide by Own The Algo: ${PAGES_URL}"
  say_blank
  say "To remove the driver later, open:"
  say "  ${UNINSTALL_APP}"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
print_usage() {
  say "TriView Mac setup helper, provided by Own The Algo."
  say "Usage: bash install.sh"
  say "This downloads and installs the official NomaDesk Mac driver."
}

on_unexpected_error() {
  local status="${1:-1}"
  trap - ERR
  say_blank
  say "Sorry — setup stopped unexpectedly."
  say "Nothing else was changed after this point."
  say "You can download the official driver yourself here:"
  say "  ${OFFICIAL_DRIVER_PAGE}"
  say "NomaDesk support: ${OFFICIAL_SUPPORT}"
  say "This guide: ${PAGES_URL}"
  cleanup
  exit "${status}"
}

triview_main() {
  local pkg

  case "${1:-}" in
    -h|--help)
      print_usage
      return 0
      ;;
  esac

  banner
  require_macos
  warn_if_unsupported_mac

  trap 'on_unexpected_error $?' ERR
  set -E
  TRIVIEW_TMP="$(mktemp -d "${TMPDIR:-/tmp}/triview-setup.XXXXXX")"
  trap cleanup EXIT INT TERM

  say "Before you start:"
  say "  • Unfold both side screens."
  say "  • Plug the cable into the TriView port marked V."
  say "  • Port P is power only. A charger there is optional."
  say_blank

  resolve_driver_config
  say "Driver file: ${MAC_FILE} (version ${MAC_VERSION})"
  if [ "${CONFIG_SOURCE}" = "live" ]; then
    say "Driver details came from the current NomaDesk setup page."
  else
    say "Driver details came from the version this guide already knows."
  fi
  say_blank

  if driver_is_installed; then
    say "The TriView driver is already installed on this Mac."
    say "Setup will skip the download and continue with permissions."
  else
    pkg="${TRIVIEW_TMP}/${MAC_FILE}"
    download_driver "${pkg}"
    verify_sha256 "${pkg}" "${MAC_SHA256}"
    verify_pkg_signature "${pkg}"
    install_pkg "${pkg}"
  fi

  start_launch_agent
  guide_screen_recording
  restart_launch_agent
  say "Waiting for the side screens to come on..."
  report_screen_status
  finish_arrangement
  cleanup
  trap - EXIT INT TERM ERR
}

# Tests set TRIVIEW_SETUP_LIB_ONLY=1 before sourcing this file.
if [ "${TRIVIEW_SETUP_LIB_ONLY:-}" != "1" ]; then
  triview_main "$@"
fi
