#!/usr/bin/env bash
#
# pterodactyl-v2-installer
# install, update or configure pterodactyl panel 2.0 + wings on ubuntu 22.04 / 24.04
#
# milan - virtcloud.net
# https://github.com/VirtCloud-net/pterodactyl-v2-installer
# license: polyform noncommercial 1.0.0
#
# usage: bash <(curl -fsSL https://raw.githubusercontent.com/VirtCloud-net/pterodactyl-v2-installer/main/pterodactyl-v2-installer.sh)

set -Eeuo pipefail
IFS=$'\n\t'
umask 027

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export COMPOSER_ALLOW_SUPERUSER=1
export COMPOSER_NO_INTERACTION=1

# --- config ---

INSTALLER_VERSION="1.2.0"
INSTALLER_CREDIT="by Milan · VirtCloud.net"
INSTALLER_URL="https://raw.githubusercontent.com/VirtCloud-net/pterodactyl-v2-installer/main/pterodactyl-v2-installer.sh"
PANEL_DIR="/var/www/pterodactyl"
CREDENTIALS_FILE="/root/pterodactyl_credentials.txt"
LOG_FILE="/var/log/pterodactyl-v2-installer.log"
MARKER_DIR="/etc/pterodactyl-installer"
MARKER_FILE="${MARKER_DIR}/pterodactyl-installed"
PANEL_COMMIT_FILE="${MARKER_DIR}/panel-commit"
PANEL_BRANCH="2.0-develop"
BACKUP_ROOT="/var/backups/pterodactyl"
BACKUP_KEEP=3
LOG_KEEP=3

NGINX_SITE="/etc/nginx/sites-available/pterodactyl.conf"
NGINX_ENABLED_SITE="/etc/nginx/sites-enabled/pterodactyl.conf"
PHP_VERSION="8.4"
NODE_MAJOR="24"
MARIADB_VERSION="11.8"
PHP_FPM_SOCKET="/run/php/php${PHP_VERSION}-fpm.sock"
LETSENCRYPT_WEBROOT="/var/www/letsencrypt"
LETSENCRYPT_DIR="/etc/letsencrypt"
WINGS_CONFIG="/etc/pterodactyl/config.yml"

DB_NAME="panel"
DB_USER="pterodactyl"
DB_HOST="127.0.0.1"

DBNODE_USER="pterodactyluser"
DBNODE_PORT="3306"

PANEL_HTTP_PORT="80"
PANEL_HTTPS_PORT="443"

LOCATION_SHORT="VirtCloud.net"
LOCATION_LONG="VirtCloud.net"
NODE_NAME="node01"
UPLOAD_SIZE_MB="250"
NODE_DESCRIPTION="Pterodactyl node"
NODE_DAEMON_PORT="8080"
NODE_SFTP_PORT="2022"
NODE_BASE="/var/lib/pterodactyl/volumes"

ALLOCATION_IP="0.0.0.0"
ALLOCATION_PORT_START="25565"
ALLOCATION_COUNT="50"
ALLOCATION_PORT_END="$((ALLOCATION_PORT_START + ALLOCATION_COUNT - 1))"

ADMIN_EMAIL="${ADMIN_EMAIL:-changethis@email.com}"
ADMIN_FIRST_NAME="${ADMIN_FIRST_NAME:-Admin}"
ADMIN_LAST_NAME="${ADMIN_LAST_NAME:-Admin}"
APP_TIMEZONE="${APP_TIMEZONE:-Europe/Amsterdam}"

# --- state ---

CONFIGURE_ACCESS="no"
ACCESS_MODE=""
BASE_DOMAIN=""
PANEL_FQDN=""
NODE_FQDN=""
ACCESS_IP=""
ACCESS_IP_NOTE=""
USE_SSL="no"
SSL_REQUESTED="no"
SSL_ACTIVE="no"
LE_EMAIL=""
PUBLIC_IP="${PUBLIC_IP:-}"
DNS_VERIFIED="no"
ACCESS_PANEL_HOST=""
ACCESS_NODE_HOST=""
ACCESS_PANEL_URL=""
ACCESS_NODE_URL=""
PANEL_URL=""
NODE_URL=""
NODE_ID="${NODE_ID:-}"
SERVER_IP="${SERVER_IP:-}"
DBNODE_HOST=""
ALLOCATION_ALIAS=""
SSL_FAILURE=""

APPLY_ACTIVE=0
ROLLBACK_RUNNING=0
declare -a ROLLBACK_FILES=()
NODE_ROLLBACK_ID=""
NODE_OLD_FQDN=""
NODE_OLD_SCHEME=""
NODE_OLD_BEHIND_PROXY=""
IN_APPLY_SUBSHELL=0
ACCESS_APPLY_STATUS=0
ACCESS_FAILURE=""
BACKUP_PATH=""
PANEL_SETTLE_ERROR=""
PTEROQ_STABLE=""

DNS_ANSWER=""
DNS_SOURCE=""
declare -a DNS_NOTES=()

RUN_CONTEXT=""
ROOT_PID="${BASHPID}"
MAIN_PID="${BASHPID}"
UI_IN="/dev/tty"
UI_TTY=0
UI_CHOICE=0
UI_ERROR=""
UI_RESIZED=0
LOG_READY=0
IN_STEP=0
STEP_NO=0
STEP_TOTAL=0
STEP_NOTE=""
STEP_SKIP=""
CURRENT_STEP=""
SPINNER_PID=""
VC_TMPDIR=""
ERROR_REPORTED=0
PANEL_COMMIT=""
PANEL_COMMIT_OLD=""
UPDATE_BACKUP=""
UPDATE_MAINTENANCE=0
APT_REFRESHED=0
PHP_SWITCHED=0
WINGS_VERSION_OLD=""
WINGS_VERSION_NEW=""
declare -a WARNINGS=()
declare -a BACKUPS=()
declare -A CHECKS=()
declare -a CHECK_ORDER=()

C_RESET="" C_BOLD="" C_DIM="" C_MUTED="" C_ACCENT="" C_GREEN="" C_YELLOW="" C_RED="" C_LINE=""

# --- ui ---

ui_init() {
    exec 3>&1 4>&2

    if [[ -t 1 ]]; then
        UI_TTY=1
        if [[ -z "${NO_COLOR:-}" ]]; then
            C_RESET=$'\033[0m'
            C_BOLD=$'\033[1m'
            C_DIM=$'\033[38;5;242m'
            C_MUTED=$'\033[38;5;247m'
            C_ACCENT=$'\033[38;5;75m'
            C_GREEN=$'\033[38;5;114m'
            C_YELLOW=$'\033[38;5;179m'
            C_RED=$'\033[38;5;203m'
            C_LINE=$'\033[38;5;239m'
        fi
    fi
}

ui_require_terminal() {
    if ! ( : <"${UI_IN}" ) 2>/dev/null; then
        fatal "This installer is interactive. Run it from an SSH terminal: bash <(curl -fsSL ${INSTALLER_URL})"
    fi
    exec 5<"${UI_IN}"
}

_term() {
    local IFS=' '
    if (( UI_TTY )); then
        printf '\r\033[2K%s\n' "$*" >&3
    else
        printf '%s\n' "$*" >&3
    fi
}

_to_log() {
    if (( LOG_READY )); then
        printf '[%s] %s\n' "$(date '+%F %T')" "$1" >>"${LOG_FILE}"
    fi
    return 0
}

_indent() {
    if (( IN_STEP )); then printf '      '; else printf '  '; fi
}

ui_header() {
    if (( UI_TTY )); then
        printf '\033[H\033[2J\033[3J' >&3
    fi
    ui_banner "${1:-}"
}

ui_banner() {
    local title="${1:-}"

    _term ""
    if [[ -n "${title}" ]]; then
        _term "  ${C_BOLD}Pterodactyl v2${C_RESET} ${C_DIM}·${C_RESET} ${title}"
    else
        _term "  ${C_BOLD}Pterodactyl v2 Installer${C_RESET} ${C_DIM}${INSTALLER_CREDIT}${C_RESET}"
    fi
    _term ""
}

ui_kv() {
    _term "    ${C_MUTED}$(printf '%-14s' "$1")${C_RESET}$2"
}

ui_info() {
    _term "  ${C_ACCENT}→${C_RESET} $1"
}

ui_note() {
    _term "  ${C_YELLOW}!${C_RESET} $1"
}

ui_cancel() {
    _term ""
    _term "  ${C_YELLOW}!${C_RESET} Cancelled. No changes were made."
    _term ""
    exit 0
}

ui_columns() {
    local size cols=80
    size="$(stty size 2>/dev/null <&5 || true)"
    if [[ "${size}" =~ ^[0-9]+\ ([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 20 )); then
        cols=${BASH_REMATCH[1]}
    fi
    printf '%s' "${cols}"
}

ui_fit() {
    local text=$1 max=$2
    if (( max < 4 )); then max=4; fi
    if (( ${#text} > max )); then
        text="${text:0:$(( max - 1 ))}…"
    fi
    printf '%s' "${text}"
}

ui_select() {
    local question=$1
    shift

    local -a labels=() tags=()
    local option
    for option in "$@"; do
        labels+=("${option%%|*}")
        if [[ "${option}" == *"|"* ]]; then
            tags+=("${option#*|}")
        else
            tags+=("")
        fi
    done

    local count=${#labels[@]} selected=-1 width=0 i
    for (( i = 0; i < count; i++ )); do
        if (( ${#labels[i]} > width )); then width=${#labels[i]}; fi
        if (( selected < 0 )) && [[ -z "${tags[i]}" ]]; then selected=$i; fi
    done
    (( selected >= 0 )) || fatal "Menu has no selectable options."

    _term "  ${C_BOLD}${question}${C_RESET}"
    _term ""
    if (( UI_TTY )); then printf '\033[?25l' >&3; fi

    UI_RESIZED=0
    trap 'UI_RESIZED=1' WINCH

    local first=1 key rest step tries status cols line
    while true; do
        cols="$(ui_columns)"
        if (( UI_RESIZED )); then
            UI_RESIZED=0
            _term ""
        elif (( ! first && UI_TTY )); then
            printf '\033[%dA' $(( count + 2 )) >&3
        fi
        first=0

        for (( i = 0; i < count; i++ )); do
            if [[ -n "${tags[i]}" ]]; then
                line="$(printf "%-$(( width + 4 ))s%s" "${labels[i]}" "${tags[i]}")"
                _term "    ${C_DIM}$(ui_fit "${line}" $(( cols - 5 )))${C_RESET}"
            elif (( i == selected )); then
                _term "  ${C_ACCENT}❯ ${C_BOLD}$(ui_fit "${labels[i]}" $(( cols - 5 )))${C_RESET}"
            else
                _term "    $(ui_fit "${labels[i]}" $(( cols - 5 )))"
            fi
        done
        _term ""
        _term "  ${C_DIM}↑/↓ to move · Enter to select${C_RESET}"

        key=""
        rest=""
        status=0
        IFS= read -rsn1 -u 5 key || status=$?
        if (( status != 0 )); then
            if (( status > 128 )); then continue; fi
            fatal "Could not read from the terminal."
        fi
        if [[ "${key}" == $'\033' ]]; then
            IFS= read -rsn2 -t 0.1 -u 5 rest || true
            key+="${rest}"
        fi

        step=0
        case "${key}" in
            $'\033[A'|$'\033OA'|k) step=-1 ;;
            $'\033[B'|$'\033OB'|j) step=1 ;;
            "") break ;;
        esac

        if (( step != 0 )); then
            tries=0
            while (( tries < count )); do
                selected=$(( (selected + step + count) % count ))
                if [[ -z "${tags[selected]}" ]]; then break; fi
                tries=$(( tries + 1 ))
            done
        fi
    done

    trap - WINCH
    if (( UI_TTY )); then printf '\033[?25h' >&3; fi
    UI_CHOICE=${selected}
    _to_log "? ${question} -> ${labels[selected]}"
}

ui_confirm() {
    ui_select "$1" "Yes" "No"
    [[ "${UI_CHOICE}" -eq 0 ]]
}

ui_input() {
    local target=$1 label=$2 default=$3 validator=$4 error=$5 value status

    while true; do
        if [[ -n "${default}" ]]; then
            printf '  %s%s%s %s(%s)%s: ' "${C_BOLD}" "${label}" "${C_RESET}" "${C_DIM}" "${default}" "${C_RESET}" >&3
        else
            printf '  %s%s%s: ' "${C_BOLD}" "${label}" "${C_RESET}" >&3
        fi

        status=0
        IFS= read -r -u 5 value || status=$?
        if (( status > 128 )); then
            _term ""
            continue
        fi
        (( status == 0 )) || fatal "Could not read from the terminal."

        value="${value//[[:space:]]/}"
        value="${value:-${default}}"

        UI_ERROR=""
        if "${validator}" "${value}"; then
            printf -v "${target}" '%s' "${value}"
            _to_log "? ${label} -> ${value}"
            return 0
        fi
        _term "  ${C_RED}✕${C_RESET} ${UI_ERROR:-${error}}"
    done
}

# --- steps ---

spinner_start() {
    local label=$1

    if (( ! UI_TTY )); then
        printf '  -> %s\n' "${label}" >&3
        return 0
    fi

    printf '\033[?25l' >&3
    (
        trap - ERR INT TERM HUP EXIT
        set +e
        frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
        i=0
        start=${SECONDS}
        while :; do
            kill -0 "${MAIN_PID}" 2>/dev/null || exit 0
            printf '\r\033[2K  %s%s%s %s %s%ss%s' \
                "${C_ACCENT}" "${frames[i]}" "${C_RESET}" "${label}" \
                "${C_DIM}" "$(( SECONDS - start ))" "${C_RESET}" >&3
            i=$(( (i + 1) % ${#frames[@]} ))
            sleep 0.1
        done
    ) &
    SPINNER_PID=$!
}

spinner_stop() {
    if [[ -n "${SPINNER_PID}" ]]; then
        kill "${SPINNER_PID}" 2>/dev/null || true
        wait "${SPINNER_PID}" 2>/dev/null || true
        SPINNER_PID=""
        if (( UI_TTY )); then printf '\r\033[2K\033[?25h' >&3; fi
    fi
    return 0
}

run_step() {
    local label=$1
    shift

    STEP_NO=$(( STEP_NO + 1 ))
    STEP_NOTE=""
    STEP_SKIP=""
    CURRENT_STEP="${label}"
    IN_STEP=1

    local tag
    tag="$(printf '[%*d/%d]' "${#STEP_TOTAL}" "${STEP_NO}" "${STEP_TOTAL}")"
    local started=${SECONDS}

    _to_log "==== ${tag} ${label} ===="
    spinner_start "${C_DIM}${tag}${C_RESET} ${label}"

    "$@" >>"${LOG_FILE}" 2>&1 </dev/null

    spinner_stop
    IN_STEP=0
    CURRENT_STEP=""

    if [[ -n "${STEP_SKIP}" ]]; then
        _term "  ${C_DIM}✓ ${tag} ${label} · ${STEP_SKIP}${C_RESET}"
    elif [[ -n "${STEP_NOTE}" ]]; then
        _term "  ${C_YELLOW}!${C_RESET} ${C_DIM}${tag}${C_RESET} ${label} ${C_DIM}- ${STEP_NOTE}${C_RESET}"
    else
        _term "  ${C_GREEN}✓${C_RESET} ${C_DIM}${tag}${C_RESET} ${label} ${C_DIM}$(( SECONDS - started ))s${C_RESET}"
    fi
}

run_step_list() {
    local entry
    for entry in "$@"; do
        run_step "${entry%%|*}" "${entry#*|}"
    done
}

run_steps() {
    STEP_NO=0
    STEP_TOTAL=$#
    run_step_list "$@"
}

vc_mktemp() {
    mktemp -p "${VC_TMPDIR:-${TMPDIR:-/tmp}}"
}

# --- output ---

log() {
    local IFS=' ' msg="$*"
    _to_log "→ ${msg}"
    if (( ! IN_STEP )); then
        _term "  ${C_ACCENT}→${C_RESET} ${msg}"
    fi
}

success() {
    local IFS=' ' msg="$*"
    _to_log "✓ ${msg}"
    _term "$(_indent)${C_GREEN}✓${C_RESET} ${msg}"
}

warn() {
    local IFS=' ' msg="$*"
    WARNINGS+=("${msg}")
    _to_log "! ${msg}"
    _term "$(_indent)${C_YELLOW}!${C_RESET} ${msg}"
}

# --- errors ---

mark_reported() {
    ERROR_REPORTED=1
    if [[ -n "${VC_TMPDIR}" && -d "${VC_TMPDIR}" ]]; then
        : >"${VC_TMPDIR}/reported" 2>/dev/null || true
    fi
}

already_reported() {
    (( ERROR_REPORTED )) && return 0
    [[ -n "${VC_TMPDIR}" && -e "${VC_TMPDIR}/reported" ]]
}

report_failure() {
    local msg=$1 line=${2:-} code=${3:-} cmd=${4:-}

    _to_log "✕ ${CURRENT_STEP:-Installer}: ${msg:-failed}${cmd:+ | command: ${cmd}}${code:+ | exit code ${code}}${line:+ | line ${line}}"

    _term ""
    if [[ -n "${CURRENT_STEP}" ]]; then
        _term "  ${C_RED}✕${C_RESET} ${C_BOLD}${CURRENT_STEP}${C_RESET} ${C_RED}failed${C_RESET}"
    else
        _term "  ${C_RED}✕${C_RESET} ${C_BOLD}Installer stopped${C_RESET}"
    fi
    if [[ -n "${msg}" ]]; then
        _term "    ${msg}"
    fi
    if [[ -n "${cmd}" ]]; then
        _term "    ${C_MUTED}Command:${C_RESET} ${cmd}"
    fi
    if [[ -n "${code}${line}" ]]; then
        _term "    ${C_MUTED}Exit code ${code:-?} · line ${line:-?}${C_RESET}"
    fi

    if (( IN_STEP && LOG_READY )) && [[ -s "${LOG_FILE}" ]]; then
        _term ""
        _term "    ${C_DIM}Last lines of the log:${C_RESET}"
        tail -n 15 "${LOG_FILE}" 2>/dev/null | sed "s/^/      /" >&3 || true
    fi
}

finish_failure() {
    local code=$1 outcome

    IN_STEP=0
    if (( APPLY_ACTIVE )); then
        access_rollback
        outcome="The panel address/SSL changes were rolled back; the previous configuration is active again."
    elif [[ "${RUN_CONTEXT}" == "update" && -n "${UPDATE_BACKUP}" ]]; then
        outcome="$(update_failure_hint)"
    elif [[ "${RUN_CONTEXT}" == "install" && "${STEP_NO}" -gt 0 ]]; then
        outcome="Installation stopped. Components installed so far were left in place; reinstall on a fresh server after fixing the cause."
    else
        outcome="Installer stopped. No further changes were made."
    fi
    ACCESS_FAILURE="${ACCESS_FAILURE:-${CURRENT_STEP:-Installer} failed}"

    _term ""
    _term "  ${C_ACCENT}→${C_RESET} ${outcome}"
    if (( LOG_READY )); then
        _term "  ${C_DIM}Full log: ${LOG_FILE}${C_RESET}"
    fi
    _term ""

    if (( IN_APPLY_SUBSHELL )); then
        access_save_state partial
    fi
    exit "${code}"
}

fatal() {
    local IFS=' ' msg="$*"
    spinner_stop

    if [[ "${BASHPID}" != "${MAIN_PID}" ]]; then
        _to_log "✕ ${msg}"
        _term "  ${C_RED}✕${C_RESET} ${msg}"
        mark_reported
        exit 1
    fi

    mark_reported
    report_failure "${msg}"
    finish_failure 1
}

on_error() {
    local exit_code=$? line_no=$1 cmd=${2:-}

    if [[ "${BASHPID}" != "${MAIN_PID}" ]]; then
        exit "${exit_code}"
    fi
    if (( ROLLBACK_RUNNING )); then
        return 0
    fi

    spinner_stop
    if already_reported; then
        report_failure "" "${line_no}" "${exit_code}"
    else
        mark_reported
        report_failure "A command failed." "${line_no}" "${exit_code}" "${cmd}"
    fi
    finish_failure "${exit_code}"
}

on_interrupt() {
    local sig=$1

    trap '' INT TERM HUP
    trap - ERR
    set +e
    spinner_stop

    if [[ -n "${VC_TMPDIR}" && -e "${VC_TMPDIR}/interrupted" ]] && (( ! IN_APPLY_SUBSHELL )); then
        exit 130
    fi

    _term ""
    _term "  ${C_YELLOW}!${C_RESET} Interrupted (${sig})${CURRENT_STEP:+ during: ${CURRENT_STEP}}."
    _to_log "! Interrupted by ${sig}${CURRENT_STEP:+ during ${CURRENT_STEP}}"
    IN_STEP=0

    if (( APPLY_ACTIVE )); then
        access_rollback
        _term "  ${C_ACCENT}→${C_RESET} The panel address/SSL changes were rolled back."
    elif [[ "${RUN_CONTEXT}" == "update" && -n "${UPDATE_BACKUP}" ]]; then
        _term "  ${C_ACCENT}→${C_RESET} $(update_failure_hint)"
    elif [[ "${RUN_CONTEXT}" == "install" && "${STEP_NO}" -gt 0 ]]; then
        _term "  ${C_ACCENT}→${C_RESET} The installation is incomplete; reinstall on a fresh server."
    else
        _term "  ${C_ACCENT}→${C_RESET} No changes were made."
    fi
    if (( LOG_READY )); then
        _term "  ${C_DIM}Full log: ${LOG_FILE}${C_RESET}"
    fi
    _term ""

    if (( IN_APPLY_SUBSHELL )) && [[ -n "${VC_TMPDIR}" ]]; then
        : >"${VC_TMPDIR}/interrupted" 2>/dev/null
        access_save_state partial
    fi
    exit 130
}

on_exit() {
    spinner_stop
    [[ "${BASHPID}" == "${ROOT_PID}" ]] || return 0

    if (( UI_TTY )); then
        printf '\033[?25h' >&3 2>/dev/null || true
        stty echo icanon </dev/tty 2>/dev/null || true
    fi
    if [[ -n "${VC_TMPDIR}" && -d "${VC_TMPDIR}" ]]; then
        rm -rf "${VC_TMPDIR}"
    fi
}

trap 'on_error $LINENO "$BASH_COMMAND"' ERR
trap 'on_interrupt INT' INT
trap 'on_interrupt TERM' TERM
trap 'on_interrupt HUP' HUP
trap on_exit EXIT

# --- log file ---

rotate_log() {
    local i
    [[ -s "${LOG_FILE}" ]] || return 0
    for (( i = LOG_KEEP; i > 1; i-- )); do
        if [[ -e "${LOG_FILE}.$(( i - 1 ))" ]]; then
            mv -f "${LOG_FILE}.$(( i - 1 ))" "${LOG_FILE}.${i}"
        fi
    done
    mv -f "${LOG_FILE}" "${LOG_FILE}.1"
}

log_init() {
    rotate_log
    if [[ ! -e "${LOG_FILE}" ]]; then
        install -m 0600 /dev/null "${LOG_FILE}"
    fi
    LOG_READY=1
    _to_log "==== Pterodactyl v2 Installer ${INSTALLER_VERSION} started ===="
}

# --- preflight ---

require_root() {
    [[ "${EUID}" -eq 0 ]] || fatal "Run this installer as root."
}

check_os() {
    [[ -r /etc/os-release ]] || fatal "Cannot determine operating system."
    source /etc/os-release

    [[ "${ID:-}" == "ubuntu" ]] || fatal "This installer supports Ubuntu 22.04 and 24.04 only."
    case "${VERSION_ID:-}" in
        22.04|24.04) ;;
        *) fatal "Ubuntu 22.04 or 24.04 is required. Detected: ${PRETTY_NAME:-unknown}." ;;
    esac
}

check_fresh_install() {
    if [[ -e "${PANEL_DIR}/artisan" ]]; then
        fatal "${PANEL_DIR} already contains a Pterodactyl installation. This installer is for fresh installs only."
    fi
}

port_owner() {
    ss -Hltnp "sport = :$1" 2>/dev/null \
        | grep -o 'users:(("[^"]*"' | head -n1 | cut -d'"' -f2 || true
}

check_ports_available() {
    local port owner

    for port in "${PANEL_HTTP_PORT}" "${NODE_DAEMON_PORT}" "${NODE_SFTP_PORT}" "${DBNODE_PORT}"; do
        owner="$(port_owner "${port}")"

        case "${owner}" in
            ""|nginx|wings|mariadbd|mysqld) ;;
            *) fatal "TCP port ${port} is already in use by '${owner}'. Free it and run the installer again." ;;
        esac
    done
}

detect_ip() {
    local ip
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1; i<=NF; i++) if ($i=="src") {print $(i+1); exit}}')"

    if [[ -z "${ip}" ]]; then
        ip="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | head -n1 || true)"
    fi

    [[ -n "${ip}" ]] || fatal "Could not determine the server IPv4 address."
    printf '%s' "${ip}"
}

generate_passwords() {
    DB_PASSWORD="$(openssl rand -hex 24)"
    DBNODE_PASSWORD="$(openssl rand -hex 24)"
    ADMIN_PASSWORD="Vc!$(openssl rand -hex 16)A7"
}

# --- packages ---

install_dependencies() {
    rm -f /etc/apt/sources.list.d/redis.list /usr/share/keyrings/redis-archive-keyring.gpg

    log "Updating APT package lists..."
    apt-get update

    log "Installing base packages..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        software-properties-common \
        curl \
        apt-transport-https \
        ca-certificates \
        gnupg \
        lsb-release \
        unzip \
        tar \
        git \
        openssl

    add_php_repository
    add_mariadb_repository
    add_redis_repository
    apt-get update

    log "Installing Pterodactyl dependencies..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y $(php_packages) mariadb-server nginx redis-server
    use_php_cli

    systemctl enable --now mariadb
    systemctl enable --now redis-server
    systemctl enable --now "php${PHP_VERSION}-fpm"
    systemctl enable --now nginx
}

php_packages() {
    local ext
    printf 'php%s\n' "${PHP_VERSION}"
    for ext in common cli gd mysql mbstring bcmath xml fpm curl zip intl; do
        printf 'php%s-%s\n' "${PHP_VERSION}" "${ext}"
    done
}

use_php_cli() {
    if [[ -x "/usr/bin/php${PHP_VERSION}" ]]; then
        update-alternatives --set php "/usr/bin/php${PHP_VERSION}"
    fi
}

add_php_repository() {
    if ls /etc/apt/sources.list.d/ 2>/dev/null | grep -q 'ondrej.*php'; then
        return 0
    fi
    log "Adding PHP ${PHP_VERSION} repository..."
    ( umask 022; LC_ALL=C.UTF-8 add-apt-repository -y ppa:ondrej/php )
}

add_mariadb_repository() {
    log "Adding MariaDB ${MARIADB_VERSION} repository..."
    local setup
    setup="$(vc_mktemp)"
    curl -fsSL https://r.mariadb.com/downloads/mariadb_repo_setup -o "${setup}"
    ( umask 022; bash "${setup}" --mariadb-server-version="${MARIADB_VERSION}" --skip-maxscale )
    rm -f "${setup}"
}

add_redis_repository() {
    log "Adding official Redis repository..."
    install -d -m 0755 /usr/share/keyrings
    curl -fsSL https://packages.redis.io/gpg \
        | gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
    chmod 0644 /usr/share/keyrings/redis-archive-keyring.gpg

    echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" \
        > /etc/apt/sources.list.d/redis.list
    chmod 0644 /etc/apt/sources.list.d/redis.list
}

install_composer() {
    log "Installing Composer..."
    curl -fsSL https://getcomposer.org/installer -o "${VC_TMPDIR:-/tmp}/composer-setup.php"
    php "${VC_TMPDIR:-/tmp}/composer-setup.php" --install-dir=/usr/local/bin --filename=composer
    rm -f "${VC_TMPDIR:-/tmp}/composer-setup.php"

    composer --version
}

node_major() {
    node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0
}

install_nodejs() {
    log "Installing Node.js ${NODE_MAJOR}..."
    ( umask 022; curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash - )
    DEBIAN_FRONTEND=noninteractive apt-get install -y nodejs

    [[ "$(node_major)" -ge "${NODE_MAJOR}" ]] || fatal "Node.js ${NODE_MAJOR} or newer is required."

    node --version
    npm --version
}

# --- panel ---

panel_latest_commit() {
    curl -fsSL --max-time 15 -H 'Accept: application/vnd.github.sha' \
        "https://api.github.com/repos/pterodactyl/panel/commits/${PANEL_BRANCH}" 2>/dev/null \
        | grep -oE '^[0-9a-f]{40}$' || true
}

panel_fetch_source() {
    local ref src="${VC_TMPDIR:-/tmp}/panel-src"

    PANEL_COMMIT="${PANEL_COMMIT:-$(panel_latest_commit)}"
    ref="${PANEL_COMMIT:-${PANEL_BRANCH}}"

    rm -rf "${src}"
    mkdir -p "${src}" "${PANEL_DIR}"
    curl -fLo "${src}/panel.zip" "https://github.com/pterodactyl/panel/archive/${ref}.zip"
    unzip -q "${src}/panel.zip" -d "${src}"
    cp -r --no-preserve=ownership "${src}"/panel-*/. "${PANEL_DIR}/"
    rm -rf "${src}"

    chmod -R 755 "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache"
    if [[ -n "${PANEL_COMMIT}" ]]; then
        mkdir -p "${MARKER_DIR}"
        printf '%s\n' "${PANEL_COMMIT}" > "${PANEL_COMMIT_FILE}"
    fi
}

download_panel() {
    log "Downloading Pterodactyl Panel 2.0 development branch..."
    panel_fetch_source
}

build_frontend() {
    log "Building Pterodactyl frontend..."
    cd "${PANEL_DIR}"
    npm ci
    npm run build:production
}

configure_panel_database() {
    log "Creating Panel database..."

    mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'127.0.0.1' WITH GRANT OPTION;
FLUSH PRIVILEGES;
SQL
}

install_panel_php_dependencies() {
    log "Installing Panel PHP dependencies..."
    cd "${PANEL_DIR}"

    cp .env.example .env

    composer install \
        --no-dev \
        --optimize-autoloader \
        --no-interaction

    composer check-platform-reqs --no-dev

    php artisan key:generate --force
}

configure_panel_environment() {
    log "Configuring Pterodactyl environment..."

    cd "${PANEL_DIR}"

    php artisan p:environment:setup \
        --no-interaction \
        --author="${ADMIN_EMAIL}" \
        --url="http://${SERVER_IP}" \
        --timezone="${APP_TIMEZONE}" \
        --cache=redis \
        --session=redis \
        --queue=redis \
        --redis-host=127.0.0.1 \
        --redis-pass= \
        --redis-port=6379 \
        --settings-ui=true \
        --telemetry=false

    php artisan p:environment:database \
        --no-interaction \
        --host="${DB_HOST}" \
        --port=3306 \
        --database="${DB_NAME}" \
        --username="${DB_USER}" \
        --password="${DB_PASSWORD}"

    sed -i 's/^MAIL_MAILER=.*/MAIL_MAILER=log/' .env
    sed -i 's/^MAIL_FROM_ADDRESS=.*/MAIL_FROM_ADDRESS=no-reply@localhost/' .env
    sed -i 's/^MAIL_FROM_NAME=.*/MAIL_FROM_NAME="Pterodactyl Panel"/' .env

    if grep -q '^PTERODACTYL_TELEMETRY_ENABLED=' .env; then
        sed -i 's/^PTERODACTYL_TELEMETRY_ENABLED=.*/PTERODACTYL_TELEMETRY_ENABLED=false/' .env
    else
        echo 'PTERODACTYL_TELEMETRY_ENABLED=false' >> .env
    fi
}

migrate_panel() {
    log "Migrating Pterodactyl database..."
    cd "${PANEL_DIR}"
    php artisan migrate --seed --force --no-interaction
}

create_admin_user() {
    log "Creating default administrator..."

    ADMIN_USERNAME="$(hostname -s | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_.-' | cut -c1-30)"
    [[ -n "${ADMIN_USERNAME}" ]] || ADMIN_USERNAME="admin"

    cd "${PANEL_DIR}"
    php artisan p:user:make \
        --no-interaction \
        --email="${ADMIN_EMAIL}" \
        --username="${ADMIN_USERNAME}" \
        --name-first="${ADMIN_FIRST_NAME}" \
        --name-last="${ADMIN_LAST_NAME}" \
        --password="${ADMIN_PASSWORD}" \
        --admin=1
}

set_panel_permissions() {
    log "Setting Panel permissions..."
    chown -R www-data:www-data "${PANEL_DIR}"
    chmod -R 755 "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache"
}

configure_scheduler() {
    log "Configuring scheduler..."

    cat > /etc/cron.d/pterodactyl <<'EOF'
* * * * * www-data /usr/bin/php /var/www/pterodactyl/artisan schedule:run >> /dev/null 2>&1
EOF

    chmod 0644 /etc/cron.d/pterodactyl
}

configure_queue_worker() {
    log "Creating queue worker..."

    cat > /etc/systemd/system/pteroq.service <<'EOF'
# Managed by pterodactyl-v2-installer
[Unit]
Description=Pterodactyl Queue Worker
After=redis-server.service

[Service]
User=www-data
Group=www-data
Restart=always
ExecStart=/usr/bin/php /var/www/pterodactyl/artisan queue:work --queue=high,standard,low --sleep=3 --tries=3
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable --now redis-server
    systemctl enable --now pteroq.service
}

# --- rollback ---

rollback_track() {
    local file=$1 backup=$2 entry

    if (( ! APPLY_ACTIVE )); then
        return 0
    fi
    for entry in "${ROLLBACK_FILES[@]}"; do
        if [[ "${entry%%|*}" == "${file}" ]]; then
            return 0
        fi
    done
    ROLLBACK_FILES+=("${file}|${backup}")
}

backup_file() {
    local file=$1 base n=0

    BACKUP_PATH=""
    if [[ ! -f "${file}" ]]; then
        rollback_track "${file}" ""
        return 0
    fi

    base="${file}.bak-installer-$(date +%Y%m%d%H%M%S)"
    BACKUP_PATH="${base}"
    while [[ -e "${BACKUP_PATH}" ]]; do
        n=$(( n + 1 ))
        BACKUP_PATH="${base}.${n}"
    done

    cp -p "${file}" "${BACKUP_PATH}"
    BACKUPS+=("${BACKUP_PATH}")
    rollback_track "${file}" "${BACKUP_PATH}"
    log "Backup: ${BACKUP_PATH}"
}

discard_backup() {
    local backup=$1 i

    [[ -n "${backup}" ]] || return 0
    rm -f "${backup}"
    for i in "${!BACKUPS[@]}"; do
        if [[ "${BACKUPS[i]}" == "${backup}" ]]; then unset 'BACKUPS[i]'; fi
    done
    BACKUPS=("${BACKUPS[@]}")
    for i in "${!ROLLBACK_FILES[@]}"; do
        if [[ "${ROLLBACK_FILES[i]#*|}" == "${backup}" ]]; then unset 'ROLLBACK_FILES[i]'; fi
    done
    ROLLBACK_FILES=("${ROLLBACK_FILES[@]}")
}

# --- nginx ---

nginx_panel_locations() {
    cat <<EOF
    root ${PANEL_DIR}/public;
    index index.html index.htm index.php;
    charset utf-8;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    # Pterodactyl v2 assets/extensions.
    location ^~ /assets/ {
        location ~ /\\. {
            deny all;
        }

        try_files \$uri =404;
    }

    location = /favicon.ico {
        access_log off;
        log_not_found off;
    }

    location = /robots.txt {
        access_log off;
        log_not_found off;
    }

    access_log off;
    error_log /var/log/nginx/pterodactyl.app-error.log error;

    client_max_body_size ${UPLOAD_SIZE_MB}m;
    client_body_timeout 120s;
    sendfile off;

    location ~ \\.php\$ {
        fastcgi_split_path_info ^(.+\\.php)(/.+)\$;
        fastcgi_pass unix:${PHP_FPM_SOCKET};
        fastcgi_index index.php;

        include fastcgi_params;

        fastcgi_param PHP_VALUE "upload_max_filesize = ${UPLOAD_SIZE_MB}M \n post_max_size=${UPLOAD_SIZE_MB}M";
        fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name;
        fastcgi_param HTTP_PROXY "";
        fastcgi_intercept_errors off;

        fastcgi_buffer_size 16k;
        fastcgi_buffers 4 16k;
        fastcgi_connect_timeout 300;
        fastcgi_send_timeout 300;
        fastcgi_read_timeout 300;
    }

    location ~ /\\.ht {
        deny all;
    }
}
EOF
}

nginx_acme_location() {
    cat <<EOF
    location ^~ /.well-known/acme-challenge/ {
        root ${LETSENCRYPT_WEBROOT};
        default_type "text/plain";
    }
EOF
}

nginx_site_config() {
    local mode=$1 server_name=$2

    printf '# Managed by pterodactyl-v2-installer\n'

    if [[ "${mode}" == "https" ]]; then
        cat <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

$(nginx_acme_location)

    location / {
        return 301 https://${server_name}\$request_uri;
    }
}

server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name ${server_name};

    ssl_certificate ${LETSENCRYPT_DIR}/live/${server_name}/fullchain.pem;
    ssl_certificate_key ${LETSENCRYPT_DIR}/live/${server_name}/privkey.pem;
    ssl_session_cache shared:SSL:10m;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384";
    ssl_prefer_server_ciphers on;

    add_header X-Content-Type-Options nosniff;
    add_header X-XSS-Protection "1; mode=block";
    add_header X-Robots-Tag none;
    add_header Content-Security-Policy "frame-ancestors 'self'";
    add_header X-Frame-Options DENY;
    add_header Referrer-Policy same-origin;

EOF
    else
        cat <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name ${server_name} _;

$(nginx_acme_location)

EOF
    fi

    nginx_panel_locations
}

nginx_error_line() {
    grep -m1 -E '\[(emerg|error|crit)\]' <<<"$1" | sed 's/^nginx: //' || true
}

write_nginx_config() {
    local mode=$1 server_name=$2 tmp output backup="" created=0 link_created=0
    local enabled="${NGINX_ENABLED_SITE}" restore_msg

    tmp="$(vc_mktemp)"
    nginx_site_config "${mode}" "${server_name}" >"${tmp}"

    if [[ -f "${NGINX_SITE}" ]] && cmp -s "${tmp}" "${NGINX_SITE}"; then
        rm -f "${tmp}"
        log "NGINX configuration already up to date."
    else
        if [[ -f "${NGINX_SITE}" ]]; then
            backup_file "${NGINX_SITE}"
            backup="${BACKUP_PATH}"
        else
            created=1
            rollback_track "${NGINX_SITE}" ""
        fi
        install -m 0644 "${tmp}" "${NGINX_SITE}"
        rm -f "${tmp}"
    fi

    install -d -m 0755 "${LETSENCRYPT_WEBROOT}"
    if [[ ! -L "${enabled}" ]]; then
        if [[ -e "${enabled}" ]]; then
            backup_file "${enabled}"
        else
            link_created=1
            rollback_track "${enabled}" ""
        fi
        ln -sfn "${NGINX_SITE}" "${enabled}"
    fi

    if ! output="$(nginx -t 2>&1)"; then
        _to_log "${output}"

        if (( APPLY_ACTIVE )); then
            fatal "NGINX rejected the new configuration: $(nginx_error_line "${output}")"
        fi

        if [[ -n "${backup}" ]]; then
            cp -p "${backup}" "${NGINX_SITE}"
        elif (( created )); then
            rm -f "${NGINX_SITE}"
        fi
        if (( link_created )); then
            rm -f "${enabled}"
        fi

        if nginx -t >>"${LOG_FILE}" 2>&1; then
            systemctl reload-or-restart nginx || true
            restore_msg="The previous NGINX configuration was restored and is active."
        else
            restore_msg="nginx -t still fails with the previous configuration; the problem is elsewhere in /etc/nginx."
        fi
        fatal "NGINX rejected the new configuration: $(nginx_error_line "${output}"). ${restore_msg}"
    fi
    _to_log "${output}"

    systemctl reload-or-restart nginx
}

nginx_listening_on() {
    local port=$1
    for _ in 1 2 3 4 5; do
        if [[ "$(port_owner "${port}")" == "nginx" ]]; then
            return 0
        fi
        sleep 1
    done
    return 1
}

configure_nginx() {
    log "Configuring NGINX for http://${SERVER_IP}..."

    rm -f /etc/nginx/sites-enabled/default
    write_nginx_config http "${SERVER_IP}"

    systemctl restart "php${PHP_VERSION}-fpm"
    systemctl restart nginx
}

# --- docker / wings ---

check_virtualization() {
    local virt
    virt="$(systemd-detect-virt 2>/dev/null || true)"

    case "${virt}" in
        openvz|lxc)
            fatal "Detected ${virt} virtualization. Wings/Docker is not reliably supported on this virtualization type."
            ;;
        *)
            log "Virtualization check: ${virt:-unknown}"
            ;;
    esac
}

install_docker() {
    log "Installing Docker..."
    ( umask 022; curl -fsSL https://get.docker.com/ | CHANNEL=stable bash )
    systemctl enable --now docker
    docker --version
}

wings_download_url() {
    local arch
    case "$(uname -m)" in
        x86_64|amd64) arch="amd64" ;;
        aarch64|arm64) arch="arm64" ;;
        *) fatal "Unsupported CPU architecture: $(uname -m)" ;;
    esac
    printf 'https://github.com/pterodactyl/wings/releases/latest/download/wings_linux_%s' "${arch}"
}

wings_latest_version() {
    curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/pterodactyl/wings/releases/latest 2>/dev/null \
        | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+[^/]*$' || true
}

wings_version() {
    /usr/local/bin/wings version 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -n1 || true
}

install_wings() {
    log "Installing Wings..."

    mkdir -p /etc/pterodactyl "${NODE_BASE}"

    curl -fL -o /usr/local/bin/wings "$(wings_download_url)"
    chmod 0755 /usr/local/bin/wings

    cat > /etc/systemd/system/wings.service <<'EOF'
# Managed by pterodactyl-v2-installer
[Unit]
Description=Pterodactyl Wings Daemon
After=docker.service
Requires=docker.service
PartOf=docker.service

[Service]
User=root
WorkingDirectory=/etc/pterodactyl
LimitNOFILE=4096
PIDFile=/var/run/wings/daemon.pid
ExecStart=/usr/local/bin/wings
Restart=on-failure
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
}

# --- node ---

calculate_node_resources() {
    log "Calculating node resource limits..."

    local total_ram_mb available_disk_mb

    total_ram_mb="$(awk '/MemTotal:/ {printf "%d", $2/1024}' /proc/meminfo)"
    available_disk_mb="$(df -Pm "${NODE_BASE}" | awk 'NR==2 {print $4}')"

    if (( total_ram_mb > 4096 )); then
        NODE_MEMORY_MB=$((total_ram_mb - 2048))
    elif (( total_ram_mb > 2048 )); then
        NODE_MEMORY_MB=$((total_ram_mb - 1024))
    else
        NODE_MEMORY_MB=$((total_ram_mb * 75 / 100))
    fi

    NODE_DISK_MB=$((available_disk_mb * 90 / 100))

    (( NODE_MEMORY_MB >= 512 )) || fatal "Not enough RAM available for a Pterodactyl node."
    (( NODE_DISK_MB >= 1024 )) || fatal "Not enough disk space available for a Pterodactyl node."
}

create_location_and_node() {
    log "Creating location '${LOCATION_SHORT}'..."

    cd "${PANEL_DIR}"

    LOCATION_ID="$(mariadb --batch --skip-column-names \
        -h 127.0.0.1 -u"${DB_USER}" -p"${DB_PASSWORD}" "${DB_NAME}" \
        -e "SELECT id FROM locations WHERE short='${LOCATION_SHORT}' LIMIT 1;" 2>/dev/null || true)"

    if [[ -z "${LOCATION_ID}" ]]; then
        panel_artisan p:location:make \
            --no-interaction \
            --short="${LOCATION_SHORT}" \
            --long="${LOCATION_LONG}"

        LOCATION_ID="$(mariadb --batch --skip-column-names \
            -h 127.0.0.1 -u"${DB_USER}" -p"${DB_PASSWORD}" "${DB_NAME}" \
            -e "SELECT id FROM locations WHERE short='${LOCATION_SHORT}' ORDER BY id DESC LIMIT 1;")"
    fi

    [[ "${LOCATION_ID}" =~ ^[0-9]+$ ]] || fatal "Could not determine the location ID."

    log "Creating node '${NODE_NAME}'..."

    panel_artisan p:node:make \
        --no-interaction \
        --name="${NODE_NAME}" \
        --description="${NODE_DESCRIPTION}" \
        --locationId="${LOCATION_ID}" \
        --fqdn="${SERVER_IP}" \
        --public=1 \
        --scheme=http \
        --proxy=0 \
        --maintenance=0 \
        --maxMemory="${NODE_MEMORY_MB}" \
        --overallocateMemory=0 \
        --maxDisk="${NODE_DISK_MB}" \
        --overallocateDisk=0 \
        --uploadSize="${UPLOAD_SIZE_MB}" \
        --daemonListeningPort="${NODE_DAEMON_PORT}" \
        --daemonSFTPPort="${NODE_SFTP_PORT}" \
        --daemonBase="${NODE_BASE}"

    NODE_ID="$(mariadb --batch --skip-column-names \
        -h 127.0.0.1 -u"${DB_USER}" -p"${DB_PASSWORD}" "${DB_NAME}" \
        -e "SELECT id FROM nodes WHERE name='${NODE_NAME//\'/\'\'}' ORDER BY id DESC LIMIT 1;")"

    [[ "${NODE_ID}" =~ ^[0-9]+$ ]] || fatal "Could not determine the new node ID."

    log "Writing Wings configuration..."
    panel_artisan p:node:configuration "${NODE_ID}" --format=yaml > /etc/pterodactyl/config.yml
    chmod 0600 /etc/pterodactyl/config.yml
}

start_wings() {
    log "Starting Wings..."
    systemctl enable --now wings

    for _ in {1..30}; do
        if ip -4 addr show pterodactyl0 >/dev/null 2>&1 || docker network inspect pterodactyl_nw >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done

    systemctl is-active --quiet wings || {
        journalctl -u wings --no-pager -n 50 >&2
        fatal "Wings failed to start."
    }
}

create_allocations() {
    log "Creating ${ALLOCATION_COUNT} allocations (${ALLOCATION_PORT_START}-${ALLOCATION_PORT_END})..."

    export VC_NODE_ID="${NODE_ID}"
    export VC_ALLOC_IP="${ALLOCATION_IP}"
    export VC_ALLOC_ALIAS="${SERVER_IP}"
    export VC_ALLOC_PORTS="${ALLOCATION_PORT_START}-${ALLOCATION_PORT_END}"

    cat > "${VC_TMPDIR:-/tmp}/pterodactyl-create-allocations.php" <<'PHP'
<?php

declare(strict_types=1);

use Illuminate\Contracts\Console\Kernel;
use Pterodactyl\Actions\Allocations\CreateAllocations;
use Pterodactyl\Models\Allocation;
use Pterodactyl\Models\Node;

require '/var/www/pterodactyl/vendor/autoload.php';

$app = require '/var/www/pterodactyl/bootstrap/app.php';
$kernel = $app->make(Kernel::class);
$kernel->bootstrap();

$node = Node::query()->findOrFail((int) getenv('VC_NODE_ID'));

app(CreateAllocations::class)->create($node, [
    'allocation_ip' => getenv('VC_ALLOC_IP'),
    'allocation_alias' => getenv('VC_ALLOC_ALIAS'),
    'allocation_ports' => [getenv('VC_ALLOC_PORTS')],
]);

echo Allocation::query()->where('node_id', $node->id)->count() . " allocations on node.\n";
PHP

    panel_php < "${VC_TMPDIR:-/tmp}/pterodactyl-create-allocations.php"
    rm -f "${VC_TMPDIR:-/tmp}/pterodactyl-create-allocations.php"

    unset VC_NODE_ID VC_ALLOC_IP VC_ALLOC_ALIAS VC_ALLOC_PORTS
}

configure_game_database_host() {
    log "Configuring local MariaDB host for game-server databases..."

    cat > /etc/mysql/mariadb.conf.d/99-pterodactyl.cnf <<'EOF'
# Managed by pterodactyl-v2-installer
[mysqld]
bind-address=0.0.0.0
EOF

    systemctl restart mariadb

    mariadb <<SQL
CREATE USER IF NOT EXISTS '${DBNODE_USER}'@'${SERVER_IP}' IDENTIFIED BY '${DBNODE_PASSWORD}';
ALTER USER '${DBNODE_USER}'@'${SERVER_IP}' IDENTIFIED BY '${DBNODE_PASSWORD}';
GRANT ALL PRIVILEGES ON *.* TO '${DBNODE_USER}'@'${SERVER_IP}' WITH GRANT OPTION;

CREATE USER IF NOT EXISTS '${DBNODE_USER}'@'172.18.0.%' IDENTIFIED BY '${DBNODE_PASSWORD}';
ALTER USER '${DBNODE_USER}'@'172.18.0.%' IDENTIFIED BY '${DBNODE_PASSWORD}';
GRANT ALL PRIVILEGES ON *.* TO '${DBNODE_USER}'@'172.18.0.%' WITH GRANT OPTION;

FLUSH PRIVILEGES;
SQL

    export VC_DBHOST_NAME="Local Database"
    export VC_DBHOST_HOST="${DBNODE_HOST}"
    export VC_DBHOST_PORT="${DBNODE_PORT}"
    export VC_DBHOST_USER="${DBNODE_USER}"
    export VC_DBHOST_PASSWORD="${DBNODE_PASSWORD}"
    export VC_NODE_ID="${NODE_ID}"

    cat > "${VC_TMPDIR:-/tmp}/pterodactyl-create-dbhost.php" <<'PHP'
<?php

declare(strict_types=1);

use Illuminate\Contracts\Console\Kernel;
use Illuminate\Support\Facades\Crypt;
use Pterodactyl\Models\DatabaseHost;

require '/var/www/pterodactyl/vendor/autoload.php';

$app = require '/var/www/pterodactyl/bootstrap/app.php';
$kernel = $app->make(Kernel::class);
$kernel->bootstrap();

$name = getenv('VC_DBHOST_NAME');
$host = getenv('VC_DBHOST_HOST');
$port = (int) getenv('VC_DBHOST_PORT');
$username = getenv('VC_DBHOST_USER');
$password = getenv('VC_DBHOST_PASSWORD');
$nodeId = (int) getenv('VC_NODE_ID');

if (!$name || !$host || !$username || !$password || $nodeId < 1) {
    fwrite(STDERR, "Missing database-host environment data.\n");
    exit(1);
}

$record = DatabaseHost::query()->where('name', $name)->first();

$values = [
    'host' => $host,
    'port' => $port,
    'username' => $username,
    'password' => Crypt::encryptString($password),
    'max_databases' => null,
    'node_id' => $nodeId,
];

if ($record) {
    $record->fill($values);
    $record->save();
} else {
    DatabaseHost::query()->create(array_merge(['name' => $name], $values));
}

echo "Database host configured.\n";
PHP

    panel_php < "${VC_TMPDIR:-/tmp}/pterodactyl-create-dbhost.php"
    rm -f "${VC_TMPDIR:-/tmp}/pterodactyl-create-dbhost.php"

    unset VC_DBHOST_NAME VC_DBHOST_HOST VC_DBHOST_PORT VC_DBHOST_USER VC_DBHOST_PASSWORD VC_NODE_ID
}

# --- firewall ---

firewall_backend() {
    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
        echo ufw
    elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
        echo firewalld
    elif command -v iptables >/dev/null 2>&1 && ! iptables -S INPUT 2>/dev/null | grep -q '^-P INPUT ACCEPT'; then
        echo iptables
    else
        echo none
    fi
}

firewall_label() {
    if [[ "$1" == "ufw" ]]; then echo "UFW"; else echo "$1"; fi
}

firewall_allow() {
    local backend=$1 proto=$2 start=$3 end=${4:-}

    case "${backend}" in
        ufw)
            ufw allow "${start}${end:+:${end}}/${proto}" >/dev/null
            ;;
        firewalld)
            firewall-cmd --permanent --add-port="${start}${end:+-${end}}/${proto}" >/dev/null
            ;;
        iptables)
            iptables -C INPUT -p "${proto}" --dport "${start}${end:+:${end}}" -j ACCEPT 2>/dev/null \
                || iptables -I INPUT -p "${proto}" --dport "${start}${end:+:${end}}" -j ACCEPT
            ;;
    esac
}

firewall_commit() {
    case "$1" in
        firewalld)
            firewall-cmd --reload >/dev/null || warn "firewalld: reload failed."
            ;;
        iptables)
            if command -v netfilter-persistent >/dev/null 2>&1; then
                netfilter-persistent save >/dev/null 2>&1 || warn "iptables: could not save rules."
            else
                warn "iptables rules were added but will not survive a reboot (netfilter-persistent not installed)."
            fi
            ;;
    esac
    return 0
}

configure_firewall() {
    log "Checking host firewall for required ports..."

    local ports=("${PANEL_HTTP_PORT}" "${NODE_DAEMON_PORT}" "${NODE_SFTP_PORT}" "${DBNODE_PORT}")
    local port_list="${PANEL_HTTP_PORT}, ${NODE_DAEMON_PORT}, ${NODE_SFTP_PORT}, ${DBNODE_PORT}"
    local alloc_range="${ALLOCATION_PORT_START}-${ALLOCATION_PORT_END}"
    local backend label port proto

    backend="$(firewall_backend)"
    if [[ "${backend}" == "none" ]]; then
        log "No active host firewall found; TCP ${port_list} and TCP/UDP ${alloc_range} are not blocked on this server."
        return 0
    fi
    label="$(firewall_label "${backend}")"

    for port in "${ports[@]}"; do
        firewall_allow "${backend}" tcp "${port}" || warn "${label}: could not open TCP ${port}."
    done
    for proto in tcp udp; do
        firewall_allow "${backend}" "${proto}" "${ALLOCATION_PORT_START}" "${ALLOCATION_PORT_END}" \
            || warn "${label}: could not open ${proto^^} ${alloc_range}."
    done
    firewall_commit "${backend}"

    success "${label}: TCP ${port_list} and TCP/UDP ${alloc_range} open"
}

open_https_port() {
    local backend label

    backend="$(firewall_backend)"
    if [[ "${backend}" == "none" ]]; then
        return 0
    fi
    label="$(firewall_label "${backend}")"

    if firewall_allow "${backend}" tcp "${PANEL_HTTPS_PORT}"; then
        firewall_commit "${backend}"
        success "${label}: TCP ${PANEL_HTTPS_PORT} open"
    else
        warn "${label}: could not open TCP ${PANEL_HTTPS_PORT}."
    fi
}

# --- finish install ---

create_install_marker() {
    mkdir -p "${MARKER_DIR}"

    cat > "${MARKER_FILE}" <<EOF
Installed by: pterodactyl-v2-installer
Product: Pterodactyl V2
Installer version: ${INSTALLER_VERSION}
Hostname: $(hostname)
Server IP: ${SERVER_IP}
Installed at: $(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF

    chmod 0644 "${MARKER_FILE}"
}

write_credentials() {
    log "Writing credentials..."

    APP_KEY="$(grep '^APP_KEY=' "${PANEL_DIR}/.env" | cut -d= -f2- || true)"

    local ssl_line
    ssl_line="$(credentials_ssl_line)"

    cat > "${CREDENTIALS_FILE}" <<EOF
Pterodactyl v2 installation
===========================

Panel URL:
${PANEL_URL}

SSL: ${ssl_line}

IMPORTANT:
Change the default administrator email/login details after signing in.
Keep this file private.

Panel Administrator
-------------------
Username: ${ADMIN_USERNAME}
Email: ${ADMIN_EMAIL}
Password: ${ADMIN_PASSWORD}

Panel Database
--------------
Host: 127.0.0.1
Port: 3306
Database: ${DB_NAME}
Username: ${DB_USER}
Password: ${DB_PASSWORD}

Game Server Database Host
-------------------------
Name: Local Database
Host: ${DBNODE_HOST}
Port: ${DBNODE_PORT}
Username: ${DBNODE_USER}
Password: ${DBNODE_PASSWORD}

Pterodactyl Location / Node
---------------------------
Location: ${LOCATION_SHORT}
Node: ${NODE_NAME}
Node ID: ${NODE_ID}
Node address: ${NODE_URL}
SFTP port: ${NODE_SFTP_PORT}
Allocations: ${ALLOCATION_IP} (alias ${ALLOCATION_ALIAS}), ports ${ALLOCATION_PORT_START}-${ALLOCATION_PORT_END}
Server directory: ${NODE_BASE}

Application Key
---------------
APP_KEY: ${APP_KEY}

Installer
---------
pterodactyl-v2-installer ${INSTALLER_VERSION}, ${INSTALLER_CREDIT}
EOF

    chmod 0600 "${CREDENTIALS_FILE}"
}

credentials_ssl_line() {
    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        printf "Let's Encrypt (HTTP redirects to HTTPS)"
    else
        printf 'Off (HTTP)'
    fi
}

finalize_install() {
    create_install_marker
    write_credentials
    panel_fix_ownership
}

update_credentials() {
    if [[ -n "${ADMIN_PASSWORD:-}" ]]; then
        write_credentials
        return 0
    fi

    if [[ ! -f "${CREDENTIALS_FILE}" ]]; then
        log "No credentials file found; nothing to update."
        return 0
    fi

    sed -i "/^Panel URL:\$/{n;s|.*|${PANEL_URL}|}" "${CREDENTIALS_FILE}"
    sed -i "s|^SSL: .*|SSL: $(credentials_ssl_line)|" "${CREDENTIALS_FILE}"
    if [[ -n "${NODE_URL}" ]]; then
        sed -i "s|^Node address: .*|Node address: ${NODE_URL}|" "${CREDENTIALS_FILE}"
    fi
}

# --- validation ---

is_valid_ipv4() {
    local re='^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$' octet
    [[ "$1" =~ ${re} ]] || return 1
    for octet in "${BASH_REMATCH[@]:1}"; do
        (( 10#${octet} <= 255 )) || return 1
    done
    return 0
}

is_usable_ipv4() {
    if ! is_valid_ipv4 "$1"; then
        UI_ERROR="\"$1\" is not a valid IPv4 address. Example: 203.0.113.10"
        return 1
    fi
    case "$1" in
        0.*|127.*|169.254.*)
            UI_ERROR="$1 cannot be used for the panel (loopback, link-local or 0.x address)."
            return 1
            ;;
    esac
    if (( ${1%%.*} >= 224 )); then
        UI_ERROR="$1 is a multicast/reserved address."
        return 1
    fi
    return 0
}

normalize_domain() {
    local domain=${1,,}
    domain=${domain#http://}
    domain=${domain#https://}
    domain=${domain%%/*}
    domain=${domain%.}
    printf '%s' "${domain}"
}

is_valid_base_domain() {
    local domain re='^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$'

    domain="$(normalize_domain "$1")"
    if [[ -z "${domain}" ]]; then
        UI_ERROR="Enter a domain, e.g. example.com."
        return 1
    fi
    case "${domain}" in
        panel.*|node01.*)
            UI_ERROR="Enter only the root domain (${domain#*.}); panel. and node01. are added automatically."
            return 1
            ;;
    esac
    if is_valid_ipv4 "${domain}"; then
        UI_ERROR="Enter a domain, not an IP address. Choose \"IP address\" to use an IP."
        return 1
    fi
    if (( ${#domain} > 240 )) || ! [[ "${domain}" =~ ${re} ]]; then
        UI_ERROR="\"$1\" is not a valid domain. Use a domain such as example.com."
        return 1
    fi
    return 0
}

is_valid_optional_email() {
    local re='^[^@[:space:]]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'
    if [[ -z "$1" ]]; then
        return 0
    fi
    if [[ "$1" =~ ${re} ]]; then
        return 0
    fi
    UI_ERROR="\"$1\" is not a valid email address. Leave it empty to skip."
    return 1
}

# --- network / dns ---

detect_public_ip() {
    local url ip
    for url in https://api.ipify.org https://ipv4.icanhazip.com https://ifconfig.me/ip; do
        ip="$(curl -4 -fsS --max-time 5 "${url}" 2>/dev/null | tr -d '[:space:]')" || continue
        if is_valid_ipv4 "${ip}"; then
            printf '%s' "${ip}"
            return 0
        fi
    done
    return 1
}

resolve_public_ip() {
    if [[ -n "${PUBLIC_IP}" ]]; then
        is_valid_ipv4 "${PUBLIC_IP}" || fatal "PUBLIC_IP=${PUBLIC_IP} is not a valid IPv4 address."
        return 0
    fi

    log "Detecting public IP address..."
    if PUBLIC_IP="$(detect_public_ip)"; then
        _to_log "Public IP: ${PUBLIC_IP}"
        return 0
    fi

    PUBLIC_IP=""
    ui_note "Could not detect the public IP address automatically."
    ui_input PUBLIC_IP "Public IP of this server" "${SERVER_IP}" is_usable_ipv4 \
        "Enter a valid IPv4 address."
}

is_local_ipv4() {
    ip -4 -o addr show 2>/dev/null | awk '{ print $4 }' | cut -d/ -f1 | grep -qxF "$1"
}

is_local_ipv6_any() {
    local addr locals
    locals="$(ip -6 -o addr show scope global 2>/dev/null | awk '{ print $4 }' | cut -d/ -f1 || true)"
    while IFS= read -r addr; do
        if [[ -n "${addr}" ]] && grep -qixF "${addr}" <<<"${locals}"; then
            return 0
        fi
    done <<<"$1"
    return 1
}

dns_query_public() {
    local name=$1 type=$2 out status code=1
    DNS_ANSWER=""
    if [[ "${type}" == "AAAA" ]]; then code=28; fi

    if command -v dig >/dev/null 2>&1; then
        out="$(dig +time=3 +tries=1 +noall +comments +answer "${type}" "${name}" @1.1.1.1 2>/dev/null || true)"
        status="$(grep -oE 'status: [A-Z]+' <<<"${out}" | head -n1 | cut -d' ' -f2 || true)"
        if [[ "${status}" == "NOERROR" || "${status}" == "NXDOMAIN" ]]; then
            DNS_ANSWER="$(awk -v t="${type}" '$1 !~ /^;/ && $4 == t { print $5 }' <<<"${out}")"
            return 0
        fi
    fi

    out="$(curl -fsS --max-time 5 -H 'accept: application/dns-json' \
        "https://1.1.1.1/dns-query?name=${name}&type=${type}" 2>/dev/null || true)"
    status="$(grep -oE '"Status": *[0-9]+' <<<"${out}" | grep -oE '[0-9]+$' | head -n1 || true)"
    if [[ "${status}" == "0" || "${status}" == "3" ]]; then
        DNS_ANSWER="$(grep -oE "\"type\": *${code}, *\"TTL\": *[0-9]+, *\"data\": *\"[^\"]+\"" <<<"${out}" \
            | grep -oE '"data": *"[^"]+"' | cut -d'"' -f4 || true)"
        return 0
    fi
    return 1
}

dns_lookup() {
    local name=${1%.} type=$2 attempt re='^[0-9]+(\.[0-9]+){3}$'
    if [[ "${type}" == "AAAA" ]]; then re='^[0-9a-f:]*:[0-9a-f:]*$'; fi

    DNS_SOURCE=""
    for attempt in 1 2; do
        if dns_query_public "${name}" "${type}"; then
            DNS_SOURCE="1.1.1.1"
            break
        fi
        if (( attempt == 1 )); then sleep 1; fi
    done

    if [[ -z "${DNS_SOURCE}" ]]; then
        DNS_SOURCE="system resolver"
        if [[ "${type}" == "A" ]]; then
            DNS_ANSWER="$(getent ahostsv4 "${name}" 2>/dev/null | awk '{ print $1 }' || true)"
        else
            DNS_ANSWER="$(getent ahostsv6 "${name}" 2>/dev/null | awk '$1 !~ /^::ffff:/ { print $1 }' || true)"
        fi
    fi

    DNS_ANSWER="$(printf '%s\n' "${DNS_ANSWER}" | tr 'A-F' 'a-f' | sed 's/\.$//' | grep -E "${re}" | sort -u || true)"
}

dns_check_records() {
    local mode=${1:-show} name ips line prefix failed=0 width
    local -a rows=()

    width=$(( ${#NODE_FQDN} + 2 ))
    prefix="$(_indent)"
    DNS_NOTES=()

    for name in "${PANEL_FQDN}" "${NODE_FQDN}"; do
        dns_lookup "${name}" A
        ips="$(paste -sd ' ' <<<"${DNS_ANSWER}")"
        _to_log "DNS A ${name} via ${DNS_SOURCE}: ${ips:-none} (expected ${PUBLIC_IP})"

        if [[ -z "${DNS_ANSWER}" ]]; then
            rows+=("${C_RED}✕${C_RESET} $(printf "%-${width}s" "${name}")${C_DIM}no A record found${C_RESET}")
            failed=1
        elif grep -qxF "${PUBLIC_IP}" <<<"${DNS_ANSWER}"; then
            rows+=("${C_GREEN}✓${C_RESET} $(printf "%-${width}s" "${name}")${C_ACCENT}→${C_RESET} ${ips}")
            if [[ "${ips}" != "${PUBLIC_IP}" ]]; then
                DNS_NOTES+=("${name} also has other A records (${ips}). Let's Encrypt may check any of them; remove the ones that are not this server.")
            fi
        else
            rows+=("${C_RED}✕${C_RESET} $(printf "%-${width}s" "${name}")${C_ACCENT}→${C_RESET} ${ips}")
            failed=1
        fi

        dns_lookup "${name}" AAAA
        if [[ -n "${DNS_ANSWER}" ]] && ! is_local_ipv6_any "${DNS_ANSWER}"; then
            DNS_NOTES+=("${name} has an AAAA (IPv6) record ($(paste -sd ' ' <<<"${DNS_ANSWER}")) that is not on this server. Let's Encrypt prefers IPv6; remove it or point it here.")
        fi
    done

    if (( failed )); then DNS_VERIFIED="no"; else DNS_VERIFIED="yes"; fi
    if [[ "${mode}" == "quiet" ]]; then
        return "${failed}"
    fi

    if (( failed )) && [[ "${mode}" == "expected" ]]; then
        _term "${prefix}${C_BOLD}Expected${C_RESET}"
        _term "${prefix}  $(printf "%-$(( width + 2 ))s" "${PANEL_FQDN}")${C_ACCENT}→${C_RESET} ${PUBLIC_IP}"
        _term "${prefix}  $(printf "%-$(( width + 2 ))s" "${NODE_FQDN}")${C_ACCENT}→${C_RESET} ${PUBLIC_IP}"
        _term ""
    fi
    _term "${prefix}${C_BOLD}Detected${C_RESET}"
    for line in "${rows[@]}"; do
        _term "${prefix}  ${line}"
    done
    for line in "${DNS_NOTES[@]}"; do
        _term "${prefix}  ${C_YELLOW}!${C_RESET} ${line}"
    done
    return "${failed}"
}

dns_show_required() {
    local width=$(( ${#NODE_FQDN} + 4 ))

    _term "  Before continuing, make sure these DNS records exist:"
    _term ""
    _term "  ${C_BOLD}Expected${C_RESET}"
    _term "    $(printf "%-${width}s" "${PANEL_FQDN}")${C_ACCENT}→${C_RESET} ${PUBLIC_IP}   ${C_DIM}A record${C_RESET}"
    _term "    $(printf "%-${width}s" "${NODE_FQDN}")${C_ACCENT}→${C_RESET} ${PUBLIC_IP}   ${C_DIM}A record${C_RESET}"
    _term ""
    _term "  ${C_DIM}Using Cloudflare? Set both records to \"DNS only\" (grey cloud).${C_RESET}"
}

# --- panel helpers ---

detect_php_fpm_socket() {
    local socket=""

    if [[ -f "${NGINX_SITE}" ]]; then
        socket="$(grep -oE 'unix:/run/php/php[0-9.]+-fpm\.sock' "${NGINX_SITE}" | head -n1 | cut -d: -f2 || true)"
    fi
    if [[ -z "${socket}" ]]; then
        socket="$(find /run/php -maxdepth 1 -name 'php*-fpm.sock' 2>/dev/null | sort -V | tail -n1 || true)"
    fi

    [[ -n "${socket}" ]] || fatal "Could not find a PHP-FPM socket in /run/php. Is PHP-FPM running?"
    PHP_FPM_SOCKET="${socket}"
}

env_get() {
    grep -m1 "^$1=" "${PANEL_DIR}/.env" 2>/dev/null | cut -d= -f2- | tr -d '"' || true
}

env_set() {
    local key=$1 value=$2 file="${PANEL_DIR}/.env"
    if grep -q "^${key}=" "${file}"; then
        sed -i "s|^${key}=.*|${key}=${value}|" "${file}"
    else
        printf '%s=%s\n' "${key}" "${value}" >>"${file}"
    fi
}

panel_owner() {
    local ver conf user group
    ver="$(basename "${PHP_FPM_SOCKET}" .sock)"
    ver="${ver#php}"
    ver="${ver%-fpm}"
    conf="/etc/php/${ver}/fpm/pool.d/www.conf"
    user="$(sed -nE 's/^[[:space:]]*user[[:space:]]*=[[:space:]]*([^[:space:];]+).*/\1/p' "${conf}" 2>/dev/null | head -n1 || true)"
    group="$(sed -nE 's/^[[:space:]]*group[[:space:]]*=[[:space:]]*([^[:space:];]+).*/\1/p' "${conf}" 2>/dev/null | head -n1 || true)"
    if [[ -z "${user}" || "${user}" == "root" ]]; then user="www-data"; fi
    if [[ -z "${group}" || "${group}" == "root" ]]; then group="${user}"; fi
    printf '%s:%s' "${user}" "${group}"
}

panel_artisan() {
    local owner
    owner="$(panel_owner)"
    ( cd "${PANEL_DIR}" && runuser -u "${owner%%:*}" -- php artisan "$@" )
}

panel_php() {
    local owner
    owner="$(panel_owner)"
    ( cd "${PANEL_DIR}" && env "$@" runuser -u "${owner%%:*}" -- php )
}

panel_fix_ownership() {
    local owner
    owner="$(panel_owner)"
    chown -R "${owner}" "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache"
    find "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache" -type d -exec chmod u+rwx {} +
    find "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache" -type f -exec chmod u+rw {} +
}

panel_access_problems() {
    local user out
    user="$(panel_owner)"
    user="${user%%:*}"
    if ! out="$(find "${PANEL_DIR}/bootstrap/cache" "${PANEL_DIR}/storage" \
        \( ! -user "${user}" -o \( -type f ! -perm -u=r \) -o \( -type d ! -perm -u=rwx \) \) \
        -print 2>&1)"; then
        printf 'could not check file ownership (%s)\n' "$(head -n1 <<<"${out}")"
        return 0
    fi
    head -n 5 <<<"${out}" | sed '/^$/d'
}

service_wait_stable() {
    local unit=$1 timeout=${2:-30} calm_needed=${3:-5} waited=0 calm=0 restarts last

    last="$(systemctl show -p NRestarts --value "${unit}" 2>/dev/null || echo 0)"
    while (( waited < timeout )); do
        sleep 1
        waited=$(( waited + 1 ))
        restarts="$(systemctl show -p NRestarts --value "${unit}" 2>/dev/null || echo 0)"
        if systemctl is-active --quiet "${unit}" && [[ "${restarts}" == "${last}" ]]; then
            calm=$(( calm + 1 ))
        else
            calm=0
            last="${restarts}"
        fi
        if (( calm >= calm_needed )); then
            return 0
        fi
    done
    return 1
}

restart_pteroq_stable() {
    local attempt

    for attempt in 1 2; do
        systemctl restart pteroq
        if service_wait_stable pteroq 30 5; then
            log "pteroq is running and stable."
            return 0
        fi
        log "pteroq did not stay up (attempt ${attempt}):"
        journalctl -u pteroq --no-pager -n 20 || true
    done
    return 1
}

panel_settle() {
    local config_cached=0 problems

    PANEL_SETTLE_ERROR=""
    if [[ -f "${PANEL_DIR}/bootstrap/cache/config.php" ]]; then config_cached=1; fi

    if ! panel_artisan optimize:clear; then
        PANEL_SETTLE_ERROR="php artisan optimize:clear failed"
        return 1
    fi
    if (( config_cached )) && ! panel_artisan config:cache; then
        PANEL_SETTLE_ERROR="php artisan config:cache failed"
        return 1
    fi
    if ! panel_artisan package:discover; then
        PANEL_SETTLE_ERROR="php artisan package:discover failed"
        return 1
    fi

    if ! panel_fix_ownership; then
        PANEL_SETTLE_ERROR="could not set ownership of ${PANEL_DIR}/storage and bootstrap/cache"
        return 1
    fi

    problems="$(panel_access_problems)"
    if [[ -n "${problems}" ]]; then
        PANEL_SETTLE_ERROR="the panel user $(panel_owner) cannot use: $(paste -sd ' ' <<<"${problems}")"
        return 1
    fi

    if ! systemctl cat pteroq.service >/dev/null 2>&1; then
        warn "Queue worker pteroq.service not found. Restart your queue worker so it uses the new settings."
        return 0
    fi
    if ! restart_pteroq_stable; then
        PANEL_SETTLE_ERROR="pteroq keeps restarting (see: journalctl -u pteroq)"
        return 1
    fi
}

# --- domain / ssl ---

cert_valid_for() {
    local name=$1 dir="${LETSENCRYPT_DIR}/live/$1"
    [[ -r "${dir}/fullchain.pem" && -r "${dir}/privkey.pem" ]] || return 1
    openssl x509 -in "${dir}/fullchain.pem" -noout -checkend 604800 >/dev/null 2>&1 || return 1
    openssl x509 -in "${dir}/fullchain.pem" -noout -checkhost "${name}" 2>/dev/null | grep -q ' does match '
}

cert_expiry() {
    openssl x509 -in "${LETSENCRYPT_DIR}/live/$1/fullchain.pem" -noout -enddate 2>/dev/null | cut -d= -f2 || true
}

access_compute_urls() {
    local scheme="http"
    if [[ "$1" == "yes" ]]; then scheme="https"; fi

    if [[ "${ACCESS_MODE}" == "domain" ]]; then
        ACCESS_PANEL_HOST="${PANEL_FQDN}"
        ACCESS_NODE_HOST="${NODE_FQDN}"
    else
        ACCESS_PANEL_HOST="${ACCESS_IP}"
        ACCESS_NODE_HOST="${ACCESS_IP}"
    fi
    ACCESS_PANEL_URL="${scheme}://${ACCESS_PANEL_HOST}"
    ACCESS_NODE_URL="${scheme}://${ACCESS_NODE_HOST}:${NODE_DAEMON_PORT}"
}

dns_confirm() {
    while true; do
        ui_header "DNS check"
        dns_show_required
        _term ""
        dns_check_records show || true
        _term ""

        ui_select "Have you created these DNS A records and do they point to this server?" "Yes" "No"

        if (( UI_CHOICE == 0 )); then
            if [[ "${DNS_VERIFIED}" == "yes" ]]; then
                return 0
            fi

            _term ""
            ui_note "The records do not point to ${PUBLIC_IP} yet. DNS changes can take a few minutes."
            ui_note "SSL stays unavailable until DNS is correct."
            _term ""
            ui_select "How would you like to continue?" \
                "Check again" \
                "Continue without SSL" \
                "Back" \
                "Cancel"
            case "${UI_CHOICE}" in
                0) continue ;;
                1) return 0 ;;
                2) return 1 ;;
                *) ui_cancel ;;
            esac
        else
            ui_header "DNS check"
            ui_note "Configuration paused until these DNS records exist."
            _term ""
            dns_show_required
            _term ""

            ui_select "What would you like to do?" "Check again" "Back" "Cancel"
            case "${UI_CHOICE}" in
                0) continue ;;
                1) return 1 ;;
                *) ui_cancel ;;
            esac
        fi
    done
}

choose_ssl() {
    local yes_option="Yes, use Let's Encrypt" default_email

    ui_header "SSL"
    if [[ "${DNS_VERIFIED}" != "yes" ]]; then
        yes_option+="|Requires correct DNS"
    fi

    ui_select "Secure the panel with HTTPS?" "${yes_option}" "No, use HTTP"

    if (( UI_CHOICE == 0 )); then
        USE_SSL="yes"
        default_email="${LE_EMAIL}"
        if [[ -z "${default_email}" && "${ADMIN_EMAIL}" != "changethis@email.com" ]] \
            && is_valid_optional_email "${ADMIN_EMAIL}"; then
            default_email="${ADMIN_EMAIL}"
        fi

        _term ""
        _term "  ${C_DIM}Let's Encrypt uses this address for important certificate notices. Optional.${C_RESET}"
        ui_input LE_EMAIL "Email" "${default_email}" is_valid_optional_email \
            "Enter a valid email address, or leave it empty."
    else
        USE_SSL="no"
        LE_EMAIL=""
    fi
}

confirm_access_ip() {
    ACCESS_IP_NOTE=""

    if is_local_ipv4 "${ACCESS_IP}"; then
        return 0
    fi
    if [[ "${ACCESS_IP}" == "${PUBLIC_IP}" ]]; then
        ACCESS_IP_NOTE="${ACCESS_IP} is the public IP; this server itself uses ${SERVER_IP} (NAT). Forward the panel, Wings and game ports to it."
        return 0
    fi

    _term ""
    ui_note "${ACCESS_IP} is not configured on this server and is not its public IP (${PUBLIC_IP})."
    ui_note "The panel and Wings are unreachable if this IP does not route to this server."
    _term ""
    ui_select "How would you like to continue?" "Enter a different IP" "Use ${ACCESS_IP} anyway"
    if (( UI_CHOICE == 1 )); then
        ACCESS_IP_NOTE="${ACCESS_IP} is not configured on this server; make sure it routes here."
        return 0
    fi
    return 1
}

access_review() {
    local context=$1

    access_compute_urls "${USE_SSL}"

    ui_header "Review"
    ui_kv "Panel" "${ACCESS_PANEL_URL}"
    if [[ "${context}" == "configure" && ! -f "${WINGS_CONFIG}" ]]; then
        ui_kv "Node" "${C_DIM}unchanged (Wings is not installed on this server)${C_RESET}"
    else
        ui_kv "Node" "${ACCESS_NODE_URL}"
    fi
    if [[ "${USE_SSL}" == "yes" ]]; then
        ui_kv "SSL" "Let's Encrypt · HTTP → HTTPS redirect"
        ui_kv "Email" "${LE_EMAIL:-none}"
    elif [[ "${ACCESS_MODE}" == "ip" ]]; then
        ui_kv "SSL" "off (Let's Encrypt requires a domain)"
    else
        ui_kv "SSL" "off (HTTP)"
    fi
    if [[ "${ACCESS_MODE}" == "domain" ]]; then
        if [[ "${DNS_VERIFIED}" == "yes" ]]; then
            ui_kv "DNS" "${C_GREEN}✓${C_RESET} points to ${PUBLIC_IP}"
        else
            ui_kv "DNS" "${C_YELLOW}!${C_RESET} not verified"
        fi
    fi
    _term ""

    if [[ -n "${ACCESS_IP_NOTE}" ]]; then
        ui_note "${ACCESS_IP_NOTE}"
    fi
    if [[ "${context}" == "install" ]]; then
        ui_info "These settings are applied at the end of the installation."
        if [[ "${USE_SSL}" == "yes" ]]; then
            ui_info "DNS is checked again right before the certificate is requested."
        fi
    else
        ui_info "Changed files are backed up first and restored automatically if a step fails."
    fi
    _term ""

    ui_select "Continue with these settings?" "Continue" "Change settings" "Cancel"
    case "${UI_CHOICE}" in
        0) return 0 ;;
        1) return 1 ;;
        *) ui_cancel ;;
    esac
}

collect_access_config() {
    local context=$1

    while true; do
        ui_header "Panel address"
        ui_select "How should the panel be reached?" "Domain name" "IP address"

        if (( UI_CHOICE == 0 )); then
            ACCESS_MODE="domain"
            ACCESS_IP=""
            ACCESS_IP_NOTE=""
            _term ""
            _term "  ${C_DIM}Enter only the root domain, e.g. example.com.${C_RESET}"
            _term "  ${C_DIM}The panel uses panel.<domain>, the node uses node01.<domain>.${C_RESET}"
            ui_input BASE_DOMAIN "Domain" "${BASE_DOMAIN}" is_valid_base_domain \
                "Enter a valid domain such as example.com."
            BASE_DOMAIN="$(normalize_domain "${BASE_DOMAIN}")"
            PANEL_FQDN="panel.${BASE_DOMAIN}"
            NODE_FQDN="node01.${BASE_DOMAIN}"

            _term ""
            resolve_public_ip
            if ! dns_confirm; then
                continue
            fi
            choose_ssl
        else
            ACCESS_MODE="ip"
            BASE_DOMAIN=""
            PANEL_FQDN=""
            NODE_FQDN=""
            DNS_VERIFIED="no"
            USE_SSL="no"
            LE_EMAIL=""

            _term ""
            resolve_public_ip
            while true; do
                ui_input ACCESS_IP "IP address" "${ACCESS_IP:-${PUBLIC_IP}}" is_usable_ipv4 \
                    "Enter a valid IPv4 address, e.g. 203.0.113.10."
                if confirm_access_ip; then
                    break
                fi
                _term ""
            done
        fi

        if access_review "${context}"; then
            return 0
        fi
    done
}

access_begin() {
    APPLY_ACTIVE=1
    ROLLBACK_FILES=()
    NODE_ROLLBACK_ID=""
}

access_commit() {
    APPLY_ACTIVE=0
    ROLLBACK_FILES=()
    NODE_ROLLBACK_ID=""
}

access_save_state() {
    local mode=$1 file name

    [[ -n "${VC_TMPDIR}" && -d "${VC_TMPDIR}" ]] || return 0
    file="${VC_TMPDIR}/access-state"
    {
        if (( ${#WARNINGS[@]} )); then
            printf 'WARNINGS=('; printf '%q ' "${WARNINGS[@]}"; printf ')\n'
        fi
        if (( ${#BACKUPS[@]} )); then
            printf 'BACKUPS=('; printf '%q ' "${BACKUPS[@]}"; printf ')\n'
        fi
        for name in SSL_FAILURE ACCESS_FAILURE USE_SSL; do
            printf '%s=%q\n' "${name}" "${!name}"
        done
        if [[ "${mode}" == "full" ]]; then
            for name in PANEL_URL NODE_URL SSL_ACTIVE DNS_VERIFIED NODE_ID DBNODE_HOST ALLOCATION_ALIAS; do
                printf '%s=%q\n' "${name}" "${!name}"
            done
        fi
    } >"${file}" 2>/dev/null || true
}

rb_line() {
    if [[ "$1" == "ok" ]]; then
        _term "    ${C_GREEN}✓${C_RESET} $2"
        _to_log "✓ rollback: $2"
    else
        _term "    ${C_RED}✕${C_RESET} $2"
        _to_log "✕ rollback: $2"
    fi
}

access_rollback() {
    local i entry file backup env_restored=0 wings_restored=0 nginx_touched=0

    (( APPLY_ACTIVE )) || return 0
    ROLLBACK_RUNNING=1
    trap - ERR
    set +e
    spinner_stop
    IN_STEP=0

    _term ""
    _term "  ${C_ACCENT}→${C_RESET} Rolling back the panel address/SSL changes..."
    _to_log "→ Rolling back the panel address/SSL changes"

    if (( ${#ROLLBACK_FILES[@]} == 0 )) && [[ -z "${NODE_ROLLBACK_ID}" ]]; then
        rb_line ok "Nothing had been changed yet"
    fi

    for (( i = ${#ROLLBACK_FILES[@]} - 1; i >= 0; i-- )); do
        entry="${ROLLBACK_FILES[i]}"
        file="${entry%%|*}"
        backup="${entry#*|}"

        if [[ -n "${backup}" ]]; then
            if cp -p "${backup}" "${file}"; then
                rb_line ok "Restored ${file}"
            else
                rb_line fail "Could not restore ${file} from ${backup}"
            fi
        elif rm -f "${file}"; then
            rb_line ok "Removed ${file}"
        else
            rb_line fail "Could not remove ${file}"
        fi

        case "${file}" in
            "${WINGS_CONFIG}") wings_restored=1 ;;
            "${PANEL_DIR}/.env") env_restored=1 ;;
            /etc/nginx/*) nginx_touched=1 ;;
        esac
    done

    if [[ -n "${NODE_ROLLBACK_ID}" ]]; then
        if node_php restore "${NODE_ROLLBACK_ID}" "${NODE_OLD_FQDN}" "${NODE_OLD_SCHEME}" "${NODE_OLD_BEHIND_PROXY}" \
            >>"${LOG_FILE}" 2>&1; then
            rb_line ok "Node restored to ${NODE_OLD_SCHEME}://${NODE_OLD_FQDN}"
        else
            rb_line fail "Could not restore the node; set it back to ${NODE_OLD_SCHEME}://${NODE_OLD_FQDN} in the admin area"
        fi
    fi

    if (( env_restored )); then
        IN_STEP=1
        panel_settle >>"${LOG_FILE}" 2>&1
        local settled=$?
        IN_STEP=0
        if (( settled == 0 )); then
            rb_line ok "Panel settings restored, caches rebuilt, queue worker stable"
        else
            rb_line fail "Panel settings restored, but: ${PANEL_SETTLE_ERROR}"
        fi
    fi

    if (( nginx_touched )); then
        if nginx -t >>"${LOG_FILE}" 2>&1 && systemctl reload-or-restart nginx >>"${LOG_FILE}" 2>&1; then
            rb_line ok "NGINX reloaded with the previous configuration"
        else
            rb_line fail "NGINX does not accept the restored configuration; check: nginx -t"
        fi
    fi

    if (( wings_restored )); then
        systemctl restart wings >>"${LOG_FILE}" 2>&1
        sleep 3
        if systemctl is-active --quiet wings; then
            rb_line ok "Wings restarted with the previous configuration"
        else
            rb_line fail "Wings is not running after the rollback; check: journalctl -u wings"
        fi
    fi

    APPLY_ACTIVE=0
    ROLLBACK_FILES=()
    NODE_ROLLBACK_ID=""
    ROLLBACK_RUNNING=0
}

access_apply() {
    local state

    if [[ -z "${VC_TMPDIR}" ]]; then
        VC_TMPDIR="$(mktemp -d /tmp/pterodactyl-installer.XXXXXX)"
    fi
    state="${VC_TMPDIR}/access-state"
    rm -f "${state}" "${VC_TMPDIR}/reported" "${VC_TMPDIR}/interrupted"

    trap - ERR
    set +e
    (
        set -eE
        MAIN_PID=${BASHPID}
        IN_APPLY_SUBSHELL=1
        trap 'on_error $LINENO "$BASH_COMMAND"' ERR
        trap 'on_interrupt INT' INT
        trap 'on_interrupt TERM' TERM
        trap 'on_interrupt HUP' HUP

        access_begin
        run_step_list "$@"
        access_commit
        access_save_state full
    )
    ACCESS_APPLY_STATUS=$?
    set -e
    trap 'on_error $LINENO "$BASH_COMMAND"' ERR

    if [[ -f "${state}" ]]; then
        source "${state}"
    fi
    if (( ACCESS_APPLY_STATUS == 130 )); then
        exit 130
    fi
    return 0
}

ssl_unavailable() {
    local reason=$1

    USE_SSL="no"
    SSL_FAILURE="${reason}"
    if [[ "${RUN_CONTEXT}" == "configure" ]]; then
        fatal "${reason}. SSL was requested, so the panel configuration was not changed."
    fi
    warn "${reason}. SSL was skipped and the panel uses HTTP. Add SSL later via \"Configure existing panel\"."
    STEP_NOTE="continuing without SSL"
}

access_verify_dns() {
    log "Checking DNS right before requesting certificates..."
    if dns_check_records expected; then
        return 0
    fi
    ssl_unavailable "DNS for ${PANEL_FQDN} / ${NODE_FQDN} does not point to ${PUBLIC_IP}"
}

install_renewal_hook() {
    local hook="${LETSENCRYPT_DIR}/renewal-hooks/deploy/pterodactyl-v2-installer.sh" tmp

    install -d -m 0755 "$(dirname "${hook}")"
    tmp="$(vc_mktemp)"
    cat >"${tmp}" <<'EOF'
#!/bin/sh
# Managed by pterodactyl-v2-installer: reload NGINX and Wings after a certificate renewal.
systemctl reload nginx
if systemctl is-enabled --quiet wings 2>/dev/null; then
    systemctl restart wings
fi
EOF
    if ! cmp -s "${tmp}" "${hook}"; then
        install -m 0755 "${tmp}" "${hook}"
    fi
    rm -f "${tmp}"
}

obtain_ssl_certificates() {
    local name failed=""
    local -a missing=() account=()

    SSL_ACTIVE="no"
    if [[ "${USE_SSL}" != "yes" ]]; then
        log "No certificate requested."
        STEP_NOTE="skipped"
        return 0
    fi
    if [[ "${ACCESS_MODE}" != "domain" ]] || is_valid_ipv4 "${PANEL_FQDN}" || is_valid_ipv4 "${NODE_FQDN}"; then
        ssl_unavailable "Let's Encrypt needs a domain name"
        return 0
    fi

    for name in "${PANEL_FQDN}" "${NODE_FQDN}"; do
        if cert_valid_for "${name}"; then
            log "Reusing the valid certificate for ${name} (expires $(cert_expiry "${name}"))."
        else
            missing+=("${name}")
        fi
    done

    if (( ${#missing[@]} )); then
        if ! command -v certbot >/dev/null 2>&1; then
            log "Installing certbot..."
            if ! { apt-get update && apt-get install -y certbot; }; then
                ssl_unavailable "certbot could not be installed"
                return 0
            fi
        fi

        if ! grep -q 'acme-challenge' "${NGINX_SITE}" 2>/dev/null; then
            write_nginx_config http "${PANEL_FQDN}"
        fi
        install -d -m 0755 "${LETSENCRYPT_WEBROOT}"

        account=(--register-unsafely-without-email)
        if [[ -n "${LE_EMAIL}" ]]; then
            account=(--email "${LE_EMAIL}")
        fi

        for name in "${missing[@]}"; do
            log "Requesting a certificate for ${name}..."
            if ! ( umask 022; certbot certonly --webroot -w "${LETSENCRYPT_WEBROOT}" \
                    --cert-name "${name}" -d "${name}" \
                    --non-interactive --agree-tos --keep-until-expiring "${account[@]}" ); then
                failed="${name}"
                break
            fi
            if ! cert_valid_for "${name}"; then
                failed="${name}"
                break
            fi
        done
    fi

    if [[ -n "${failed}" ]]; then
        ssl_unavailable "Let's Encrypt could not issue a valid certificate for ${failed} (details in ${LOG_FILE})"
        return 0
    fi

    install_renewal_hook
    SSL_ACTIVE="yes"
}

apply_nginx_access() {
    local owner

    access_compute_urls "${SSL_ACTIVE}"

    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        owner="$(port_owner "${PANEL_HTTPS_PORT}")"
        case "${owner}" in
            ""|nginx) ;;
            *) fatal "TCP port ${PANEL_HTTPS_PORT} is already in use by '${owner}'." ;;
        esac

        write_nginx_config https "${PANEL_FQDN}"
        nginx_listening_on "${PANEL_HTTPS_PORT}" \
            || fatal "NGINX does not listen on TCP ${PANEL_HTTPS_PORT} after the reload."
        open_https_port
    else
        write_nginx_config http "${ACCESS_PANEL_HOST}"
    fi

    nginx_listening_on "${PANEL_HTTP_PORT}" \
        || fatal "NGINX does not listen on TCP ${PANEL_HTTP_PORT} after the reload."
}

update_panel_url() {
    local env_file="${PANEL_DIR}/.env" owner secure="false" current_secure

    access_compute_urls "${SSL_ACTIVE}"
    if [[ "${SSL_ACTIVE}" == "yes" ]]; then secure="true"; fi
    current_secure="$(env_get SESSION_SECURE_COOKIE)"

    if [[ "$(env_get APP_URL)" == "${ACCESS_PANEL_URL}" ]] \
        && [[ "${current_secure}" == "${secure}" || ( -z "${current_secure}" && "${secure}" == "false" ) ]]; then
        log "APP_URL is already ${ACCESS_PANEL_URL}."
    else
        owner="$(stat -c '%U:%G' "${env_file}")"
        backup_file "${env_file}"

        env_set APP_URL "${ACCESS_PANEL_URL}"
        if [[ "${secure}" == "true" || -n "${current_secure}" ]]; then
            env_set SESSION_SECURE_COOKIE "${secure}"
        fi
        chown "${owner}" "${env_file}"

        [[ "$(env_get APP_URL)" == "${ACCESS_PANEL_URL}" ]] || fatal "Could not set APP_URL in ${env_file}."
        log "APP_URL set to ${ACCESS_PANEL_URL} (SESSION_SECURE_COOKIE=${secure})."
    fi

    panel_settle || fatal "The panel did not come back cleanly after the URL change: ${PANEL_SETTLE_ERROR}."

    PANEL_URL="${ACCESS_PANEL_URL}"
}

patch_wings_config() {
    local remote=$1 enabled=$2 cert=$3 key=$4 tmp

    tmp="$(vc_mktemp)"
    if ! awk -v remote="${remote}" -v enabled="${enabled}" -v cert="${cert}" -v key="${key}" '
        /^[^[:space:]#]/ { top = $1; sub(/:.*/, "", top); child = "" }
        top == "api" && /^  [^[:space:]]/ { child = $1; sub(/:.*/, "", child) }
        top == "api" && child == "ssl" && /^    enabled:/ { print "    enabled: " enabled; n++; next }
        top == "api" && child == "ssl" && /^    cert:/    { print "    cert: " cert; n++; next }
        top == "api" && child == "ssl" && /^    key:/     { print "    key: " key; n++; next }
        /^remote:/ { print "remote: " remote; n++; next }
        { print }
        END { exit (n == 4 ? 0 : 3) }
    ' "${WINGS_CONFIG}" >"${tmp}"; then
        rm -f "${tmp}"
        return 1
    fi

    if cmp -s "${tmp}" "${WINGS_CONFIG}"; then
        rm -f "${tmp}"
        return 0
    fi
    install -m 0600 "${tmp}" "${WINGS_CONFIG}"
    rm -f "${tmp}"
}

wings_config_valid() {
    if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1; then
        python3 - "${WINGS_CONFIG}" <<'PY'
import sys
import yaml

with open(sys.argv[1]) as handle:
    data = yaml.safe_load(handle)
ok = isinstance(data, dict) and data.get("uuid") and data.get("remote") and isinstance(data.get("api"), dict)
sys.exit(0 if ok else 1)
PY
        return
    fi
    grep -q '^uuid:' "${WINGS_CONFIG}" && grep -q '^remote:' "${WINGS_CONFIG}" && grep -q '^api:' "${WINGS_CONFIG}"
}

wings_wait_stable() {
    local i up=0
    for (( i = 0; i < 40; i++ )); do
        sleep 1
        if systemctl is-active --quiet wings; then
            up=$(( up + 1 ))
            (( up < 8 )) || return 0
        else
            up=0
        fi
    done
    return 1
}

restart_wings() {
    systemctl restart wings
    if wings_wait_stable; then
        log "Wings restarted."
        return 0
    fi

    journalctl -u wings --no-pager -n 60 | grep -vE 'wings\[[0-9]+\]: +(github\.com|runtime|main\.|[a-z0-9_./-]+\.go:[0-9]+)' || true
    fatal "Wings did not start with the new configuration (see: journalctl -u wings)."
}

node_php() {
    local script="${VC_TMPDIR:-/tmp}/pterodactyl-node.php"

    if [[ ! -f "${script}" ]]; then
        cat >"${script}" <<'PHP'
<?php

declare(strict_types=1);

use Illuminate\Contracts\Console\Kernel;
use Pterodactyl\Contracts\Nodes\UpdatesNodes;
use Pterodactyl\Exceptions\Service\Node\ConfigurationNotPersistedException;
use Pterodactyl\Models\Allocation;
use Pterodactyl\Models\DatabaseHost;
use Pterodactyl\Models\Node;

require '/var/www/pterodactyl/vendor/autoload.php';

$app = require '/var/www/pterodactyl/bootstrap/app.php';
$app->make(Kernel::class)->bootstrap();

$mode = (string) getenv('VC_MODE');
$ref = (string) getenv('VC_NODE_REF');

$node = ctype_digit($ref)
    ? Node::query()->find((int) $ref)
    : Node::query()->where('uuid', $ref)->first();

if ($node === null) {
    fwrite(STDERR, "No node {$ref} found in this panel.\n");
    exit(1);
}

$old = ['fqdn' => $node->fqdn, 'scheme' => $node->scheme, 'behind_proxy' => (bool) $node->behind_proxy];
$wings = 'skipped';
$synced = 0;

if ($mode === 'update' || $mode === 'restore') {
    $data = [
        'fqdn' => (string) getenv('VC_NODE_FQDN'),
        'scheme' => (string) getenv('VC_NODE_SCHEME'),
        'behind_proxy' => getenv('VC_NODE_BEHIND_PROXY') === '1',
    ];

    if ($mode === 'update') {
        // Official v2 logic (Actions\Nodes\UpdateNode): stores the node and pushes the new
        // configuration to Wings, which merges it into its own config.yml.
        try {
            $node = app(UpdatesNodes::class)->update($node, $data);
            $wings = 'updated';
        } catch (ConfigurationNotPersistedException) {
            // Saved in the panel, but Wings could not be reached at the new address.
            $node->refresh();
            $wings = 'unreachable';
        }
    } else {
        // Rollback: restore the stored values only; the installer puts Wings' previous
        // config.yml back itself, so nothing is pushed to Wings here.
        $node->forceFill($data)->save();
    }

    // When the node moves from one IP to another, allocation aliases and database hosts
    // that still show the old IP follow, so customers are not shown an address that no
    // longer belongs to the node. Domains and other values are never touched.
    if ($old['fqdn'] !== $data['fqdn']
        && filter_var($old['fqdn'], FILTER_VALIDATE_IP) !== false
        && filter_var($data['fqdn'], FILTER_VALIDATE_IP) !== false) {
        $synced = Allocation::query()->where('node_id', $node->id)->where('ip_alias', $old['fqdn'])->update(['ip_alias' => $data['fqdn']])
            + DatabaseHost::query()->where('node_id', $node->id)->where('host', $old['fqdn'])->update(['host' => $data['fqdn']]);
    }
}

printf(
    "node_id=%d\nold_fqdn=%s\nold_scheme=%s\nold_behind_proxy=%d\nfqdn=%s\nscheme=%s\nwings=%s\nsynced=%d\n",
    $node->id,
    $old['fqdn'],
    $old['scheme'],
    $old['behind_proxy'] ? 1 : 0,
    $node->fqdn,
    $node->scheme,
    $wings,
    $synced,
);
PHP
    fi

    panel_php VC_MODE="$1" VC_NODE_REF="$2" VC_NODE_FQDN="${3:-}" VC_NODE_SCHEME="${4:-}" \
        VC_NODE_BEHIND_PROXY="${5:-0}" < "${script}"
}

update_node_access() {
    local node_ref="${NODE_ID}" scheme="http" enabled="false" cert key result original k v
    local wings_state="" synced=0

    access_compute_urls "${SSL_ACTIVE}"

    if [[ ! -f "${WINGS_CONFIG}" ]]; then
        warn "Wings is not installed on this server (${WINGS_CONFIG} not found), so the node address was not changed."
        STEP_NOTE="skipped, Wings is not installed on this server"
        return 0
    fi
    if [[ -z "${node_ref}" ]]; then
        node_ref="$(awk '/^uuid:/ { gsub(/["\047]/, "", $2); print $2; exit }' "${WINGS_CONFIG}")"
        [[ -n "${node_ref}" ]] || fatal "Could not read the node UUID from ${WINGS_CONFIG}."
    fi

    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        scheme="https"
        enabled="true"
        cert_valid_for "${ACCESS_NODE_HOST}" \
            || fatal "There is no valid certificate for ${ACCESS_NODE_HOST}, so Wings cannot use HTTPS."
    fi
    cert="${LETSENCRYPT_DIR}/live/${ACCESS_NODE_HOST,,}/fullchain.pem"
    key="${LETSENCRYPT_DIR}/live/${ACCESS_NODE_HOST,,}/privkey.pem"

    backup_file "${WINGS_CONFIG}"
    original="${BACKUP_PATH}"

    log "Updating node ${node_ref} to ${scheme}://${ACCESS_NODE_HOST} through the panel..."
    if ! result="$(node_php update "${node_ref}" "${ACCESS_NODE_HOST}" "${scheme}" 0)"; then
        fatal "The panel could not update node ${node_ref} (details in ${LOG_FILE})."
    fi
    _to_log "${result}"

    while IFS='=' read -r k v; do
        case "${k}" in
            node_id) NODE_ID="${v}" ;;
            old_fqdn) NODE_OLD_FQDN="${v}" ;;
            old_scheme) NODE_OLD_SCHEME="${v}" ;;
            old_behind_proxy) NODE_OLD_BEHIND_PROXY="${v}" ;;
            wings) wings_state="${v}" ;;
            synced) synced="${v}" ;;
        esac
    done <<<"${result}"
    [[ "${NODE_ID}" =~ ^[0-9]+$ ]] || fatal "Could not determine the node ID after updating it."
    NODE_ROLLBACK_ID="${NODE_ID}"

    if [[ "${wings_state}" == "updated" ]]; then
        log "The panel pushed the new configuration to Wings."
    else
        log "Wings was not reachable at ${ACCESS_NODE_HOST}:${NODE_DAEMON_PORT} from the panel; updating its config locally."
    fi

    patch_wings_config "${ACCESS_PANEL_URL}" "${enabled}" "${cert}" "${key}" \
        || fatal "${WINGS_CONFIG} does not contain the expected remote/api.ssl settings; it was left unchanged."
    wings_config_valid || fatal "${WINGS_CONFIG} is not valid after the update."

    if cmp -s "${original}" "${WINGS_CONFIG}"; then
        log "Wings configuration unchanged."
        discard_backup "${original}"
    else
        restart_wings
    fi

    if (( synced > 0 )); then
        if [[ "${DBNODE_HOST}" == "${NODE_OLD_FQDN}" ]]; then DBNODE_HOST="${ACCESS_NODE_HOST}"; fi
        if [[ "${ALLOCATION_ALIAS}" == "${NODE_OLD_FQDN}" ]]; then ALLOCATION_ALIAS="${ACCESS_NODE_HOST}"; fi
    fi

    NODE_URL="${ACCESS_NODE_URL}"
}

access_apply_steps() {
    local -n list=$1

    if [[ "${ACCESS_MODE}" == "domain" && "${USE_SSL}" == "yes" ]]; then
        list+=(
            "Checking DNS before SSL|access_verify_dns"
            "Requesting SSL certificates|obtain_ssl_certificates"
        )
    fi
    list+=(
        "Configuring NGINX|apply_nginx_access"
        "Updating panel URL|update_panel_url"
        "Updating node and Wings|update_node_access"
        "Updating credentials|update_credentials"
    )
}

# --- health checks ---

check_result() {
    local name=$1 status=$2 detail=${3:-} color

    case "${status}" in
        OK) color="${C_GREEN}" ;;
        WARN) color="${C_YELLOW}" ;;
        *) color="${C_RED}" ;;
    esac
    if [[ -z "${CHECKS[${name}]+x}" ]]; then
        CHECK_ORDER+=("${name}")
    fi
    CHECKS["${name}"]="${status}"

    if [[ "${status}" != "OK" ]]; then
        _term "  ${color}$(printf '%-7s' "[${status}]")${C_RESET}$(printf '%-14s' "${name}")${C_DIM}${detail}${C_RESET}"
    fi
    _to_log "[${status}] ${name}${detail:+ - ${detail}}"
    if [[ "${status}" != "OK" ]]; then
        WARNINGS+=("${name}: ${detail:-${status}}")
    fi
}

local_http_status() {
    local url=$1 scheme host port path

    scheme="${url%%://*}"
    host="${url#*://}"
    path="/${host#*/}"
    if [[ "${host}" != */* ]]; then path="/"; fi
    host="${host%%/*}"
    port="${host##*:}"
    if [[ "${port}" == "${host}" ]]; then
        if [[ "${scheme}" == "https" ]]; then port=443; else port=80; fi
    fi
    host="${host%%:*}"

    if is_valid_ipv4 "${host}"; then
        curl -s -o /dev/null -w '%{http_code}' --max-time 10 -k -H "Host: ${host}" \
            "${scheme}://127.0.0.1:${port}${path}" 2>>"${LOG_FILE}" || true
    else
        curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
            --resolve "${host}:${port}:127.0.0.1" "${url}" 2>>"${LOG_FILE}" || true
    fi
}

final_checks() {
    local context=$1 entry label unit code port host fqdn scheme info
    local -a services=() ports=("${PANEL_HTTP_PORT}")

    CURRENT_STEP="Health checks"
    _term ""

    log "Finalizing panel caches, file ownership and the queue worker..."
    IN_STEP=1
    PTEROQ_STABLE="yes"
    if ! panel_settle >>"${LOG_FILE}" 2>&1; then
        PTEROQ_STABLE="no"
    fi
    if [[ "${context}" == "install" ]]; then
        { systemctl restart "php${PHP_VERSION}-fpm"; systemctl reload-or-restart nginx; } >>"${LOG_FILE}" 2>&1 || true
    fi
    IN_STEP=0

    if [[ -z "${PANEL_SETTLE_ERROR}" || "${PANEL_SETTLE_ERROR}" == pteroq* ]]; then
        check_result "Panel files" OK "caches rebuilt, owned by $(panel_owner)"
    else
        check_result "Panel files" FAIL "${PANEL_SETTLE_ERROR}"
    fi

    if [[ "${context}" == "install" ]]; then
        services=("MariaDB|mariadb" "Redis|redis-server" "PHP-FPM|php${PHP_VERSION}-fpm" "NGINX|nginx" "pteroq|pteroq" "Docker|docker" "Wings|wings")
        ports+=("${NODE_DAEMON_PORT}" "${NODE_SFTP_PORT}" "${DBNODE_PORT}")
    else
        services=("NGINX|nginx" "PHP-FPM|$(basename "${PHP_FPM_SOCKET}" .sock)")
        for entry in "MariaDB|mariadb" "Redis|redis-server" "pteroq|pteroq"; do
            if systemctl cat "${entry#*|}.service" >/dev/null 2>&1; then services+=("${entry}"); fi
        done
        if [[ -f "${WINGS_CONFIG}" ]]; then
            services+=("Docker|docker" "Wings|wings")
            ports+=("${NODE_DAEMON_PORT}")
        fi
    fi
    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        ports+=("${PANEL_HTTPS_PORT}")
    fi

    for entry in "${services[@]}"; do
        label="${entry%%|*}"
        unit="${entry#*|}"
        if [[ "${unit}" == "pteroq" && "${PTEROQ_STABLE}" != "yes" ]]; then
            check_result "${label}" FAIL "${PANEL_SETTLE_ERROR:-not stable}"
        elif systemctl is-active --quiet "${unit}"; then
            check_result "${label}" OK "running"
        else
            check_result "${label}" FAIL "${unit} is not running"
        fi
    done

    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        code="$(local_http_status "http://${PANEL_FQDN}/")"
        if [[ "${code}" == "301" || "${code}" == "308" ]]; then
            check_result "HTTP" OK "redirects to HTTPS"
        else
            check_result "HTTP" FAIL "expected a redirect to HTTPS, got ${code}"
        fi
        code="$(local_http_status "https://${PANEL_FQDN}/")"
        if [[ "${code}" =~ ^[23][0-9][0-9]$ ]]; then
            check_result "HTTPS" OK "${PANEL_URL} responds (${code})"
        else
            check_result "HTTPS" FAIL "${PANEL_URL} returned ${code}"
        fi
    else
        code="$(local_http_status "${PANEL_URL}/")"
        if [[ "${code}" =~ ^[23][0-9][0-9]$ ]]; then
            check_result "HTTP" OK "${PANEL_URL} responds (${code})"
        else
            check_result "HTTP" FAIL "${PANEL_URL} returned ${code}"
        fi
    fi

    if [[ "$(env_get APP_URL)" == "${PANEL_URL}" ]]; then
        check_result "APP_URL" OK "${PANEL_URL}"
    else
        check_result "APP_URL" FAIL "is $(env_get APP_URL), expected ${PANEL_URL}"
    fi

    if [[ -f "${WINGS_CONFIG}" && -n "${NODE_ID}" && -n "${NODE_URL}" ]]; then
        host="${NODE_URL#*://}"
        host="${host%%:*}"
        info="$(node_php show "${NODE_ID}" 2>>"${LOG_FILE}" || true)"
        fqdn="$(sed -n 's/^fqdn=//p' <<<"${info}")"
        scheme="$(sed -n 's/^scheme=//p' <<<"${info}")"
        if [[ "${fqdn}" == "${host}" && "${scheme}" == "${NODE_URL%%://*}" ]]; then
            check_result "Node FQDN" OK "${scheme}://${fqdn}"
        else
            check_result "Node FQDN" FAIL "panel has ${scheme:-?}://${fqdn:-?}, expected ${NODE_URL%:*}"
        fi

        code="$(local_http_status "${NODE_URL}/api/system")"
        if [[ "${code}" == "401" || "${code}" == "200" ]]; then
            check_result "Wings API" OK "${NODE_URL} responds"
        else
            check_result "Wings API" FAIL "${NODE_URL} returned ${code}"
        fi
    fi

    if [[ "${ACCESS_MODE}" == "domain" ]]; then
        if dns_check_records quiet; then
            check_result "DNS" OK "${PANEL_FQDN}, ${NODE_FQDN} → ${PUBLIC_IP}"
        else
            check_result "DNS" WARN "${PANEL_FQDN} / ${NODE_FQDN} do not point to ${PUBLIC_IP}"
        fi
    fi

    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        for host in "${PANEL_FQDN}" "${NODE_FQDN}"; do
            if cert_valid_for "${host}"; then
                check_result "SSL ${host%%.*}" OK "valid until $(cert_expiry "${host}")"
            else
                check_result "SSL ${host%%.*}" FAIL "no valid certificate for ${host}"
            fi
        done
    elif [[ "${SSL_REQUESTED}" == "yes" ]]; then
        check_result "SSL" WARN "not active: ${SSL_FAILURE:-${ACCESS_FAILURE:-see log}}"
    fi

    for port in "${ports[@]}"; do
        if ss -Hltn "sport = :${port}" | grep -q .; then
            check_result "TCP ${port}" OK "listening"
        else
            check_result "TCP ${port}" FAIL "nothing listens on this port"
        fi
    done

    local name problems=0
    for name in "${CHECK_ORDER[@]}"; do
        [[ "${CHECKS[${name}]}" == "OK" ]] || problems=$(( problems + 1 ))
    done
    if (( problems == 0 )); then
        success "All ${#CHECK_ORDER[@]} health checks passed"
    fi

    CURRENT_STEP=""
}

checks_failed() {
    local name
    for name in "${CHECK_ORDER[@]}"; do
        if [[ "${CHECKS[${name}]}" == "FAIL" ]]; then
            return 0
        fi
    done
    return 1
}

# --- summary ---

ui_warnings() {
    local item

    if (( ${#WARNINGS[@]} == 0 )); then
        return 0
    fi

    _term ""
    for item in "${WARNINGS[@]}"; do
        _term "  ${C_YELLOW}!${C_RESET} ${item}"
    done
}

ui_summary_title() {
    _term ""
    if checks_failed; then
        _term "  ${C_RED}✕${C_RESET} ${C_BOLD}$1 with errors${C_RESET}"
    elif (( ${#WARNINGS[@]} )); then
        _term "  ${C_YELLOW}!${C_RESET} ${C_BOLD}$1 with warnings${C_RESET}"
    else
        _term "  ${C_GREEN}✓${C_RESET} ${C_BOLD}$1${C_RESET}"
    fi
    _term ""
}

ssl_summary_value() {
    if [[ "${SSL_ACTIVE}" == "yes" ]]; then
        printf "Let's Encrypt"
    elif [[ "${SSL_REQUESTED}" == "yes" ]]; then
        printf '%snot active%s' "${C_YELLOW}" "${C_RESET}"
    else
        printf 'off'
    fi
}

print_install_summary() {
    local ports="${PANEL_HTTP_PORT}"

    if [[ "${SSL_ACTIVE}" == "yes" ]]; then ports+=", ${PANEL_HTTPS_PORT}"; fi
    ports+=", ${NODE_DAEMON_PORT}, ${NODE_SFTP_PORT}, ${DBNODE_PORT}"

    ui_summary_title "Installation complete"
    ui_kv "Panel" "${C_ACCENT}${PANEL_URL}${C_RESET}"
    ui_kv "Node" "${NODE_URL}"
    ui_kv "SSL" "$(ssl_summary_value)"
    ui_kv "Admin" "${ADMIN_USERNAME} (${ADMIN_EMAIL})"
    ui_kv "Stack" "$(stack_versions)"
    ui_kv "Credentials" "${CREDENTIALS_FILE}"
    ui_kv "Log" "${LOG_FILE}"
    ui_kv "Ports" "TCP ${ports} · TCP/UDP ${ALLOCATION_PORT_START}-${ALLOCATION_PORT_END}"

    ui_warnings

    _term ""
    if [[ "${SSL_ACTIVE}" != "yes" ]]; then
        _term "  ${C_DIM}Pterodactyl 2.0 is pre-release. Add a domain + HTTPS before public use (run again → Configure).${C_RESET}"
    else
        _term "  ${C_DIM}Pterodactyl 2.0 is pre-release.${C_RESET}"
    fi
    _term ""
}

print_configure_summary() {
    local item

    ui_summary_title "Panel configured"
    ui_kv "Panel" "${C_ACCENT}${PANEL_URL}${C_RESET}"
    if [[ -n "${NODE_URL}" ]]; then
        ui_kv "Node" "${NODE_URL}"
    else
        ui_kv "Node" "${C_DIM}unchanged (Wings is not installed here)${C_RESET}"
    fi
    ui_kv "SSL" "$(ssl_summary_value)"
    ui_kv "Log" "${LOG_FILE}"
    for item in "${BACKUPS[@]}"; do
        ui_kv "Backup" "${C_DIM}${item}${C_RESET}"
    done

    ui_warnings
    _term ""
}

# --- install / configure ---

run_install() {
    RUN_CONTEXT="install"
    check_fresh_install
    check_ports_available

    SERVER_IP="${SERVER_IP:-$(detect_ip)}"
    DBNODE_HOST="${SERVER_IP}"
    ALLOCATION_ALIAS="${SERVER_IP}"
    HOSTNAME_SHORT="$(hostname -s)"
    PANEL_URL="http://${SERVER_IP}"
    NODE_URL="http://${SERVER_IP}:${NODE_DAEMON_PORT}"

    ui_header "Install"
    ui_select "Would you like to configure the panel domain/IP and SSL during installation?" "Yes" "No"

    if (( UI_CHOICE == 0 )); then
        CONFIGURE_ACCESS="yes"
        collect_access_config install
        SSL_REQUESTED="${USE_SSL}"
    else
        ui_header "Install"
        ui_kv "Server" "${HOSTNAME_SHORT} (${SERVER_IP})"
        ui_kv "Panel" "${PANEL_URL}"
        _term ""
        ui_info "Add a domain and SSL later with \"Configure existing panel\"."
        _term ""
        ui_select "Start the installation?" "Start installation" "Cancel"
        (( UI_CHOICE == 0 )) || ui_cancel
    fi

    generate_passwords

    local -a steps=(
        "Installing system packages|install_dependencies"
        "Installing Composer|install_composer"
        "Installing Node.js ${NODE_MAJOR}|install_nodejs"
        "Downloading Pterodactyl Panel 2.0|download_panel"
        "Building panel frontend|build_frontend"
        "Creating panel database|configure_panel_database"
        "Installing PHP dependencies|install_panel_php_dependencies"
        "Configuring panel environment|configure_panel_environment"
        "Migrating database|migrate_panel"
        "Creating administrator|create_admin_user"
        "Setting file permissions|set_panel_permissions"
        "Configuring scheduler|configure_scheduler"
        "Configuring queue worker|configure_queue_worker"
        "Configuring NGINX|configure_nginx"
        "Checking virtualization|check_virtualization"
        "Installing Docker|install_docker"
        "Installing Wings|install_wings"
        "Calculating node resources|calculate_node_resources"
        "Creating location and node|create_location_and_node"
        "Creating allocations|create_allocations"
        "Starting Wings|start_wings"
        "Configuring database host|configure_game_database_host"
        "Configuring firewall|configure_firewall"
        "Saving credentials|finalize_install"
    )
    local -a apply=()
    if [[ "${CONFIGURE_ACCESS}" == "yes" ]]; then
        access_apply_steps apply
    fi

    ui_header "Installing"
    ui_kv "Server" "${HOSTNAME_SHORT} (${SERVER_IP})"
    ui_kv "Log" "${LOG_FILE}"
    _term ""

    STEP_NO=0
    STEP_TOTAL=$(( ${#steps[@]} + ${#apply[@]} ))
    run_step_list "${steps[@]}"

    if (( ${#apply[@]} )); then
        access_apply "${apply[@]}"
        if (( ACCESS_APPLY_STATUS != 0 )); then
            warn "The panel address/SSL settings could not be applied (${ACCESS_FAILURE:-see log}) and were rolled back; the panel stays at ${PANEL_URL}."
            IN_STEP=1
            write_credentials >>"${LOG_FILE}" 2>&1
            IN_STEP=0
        fi
    fi

    final_checks install
    print_install_summary
}

run_configure() {
    RUN_CONTEXT="configure"
    [[ -f "${PANEL_DIR}/artisan" && -f "${PANEL_DIR}/.env" ]] \
        || fatal "No Pterodactyl panel found in ${PANEL_DIR}. Choose \"Install Pterodactyl v2\" instead."
    command -v nginx >/dev/null 2>&1 \
        || fatal "NGINX is not installed. This option supports NGINX-based panels only."

    detect_php_fpm_socket
    SERVER_IP="${SERVER_IP:-$(detect_ip)}"
    PANEL_URL="$(env_get APP_URL)"

    collect_access_config configure
    SSL_REQUESTED="${USE_SSL}"

    local -a apply=()
    access_apply_steps apply

    ui_header "Configuring panel"
    ui_kv "Current URL" "${PANEL_URL:-unknown}"
    ui_kv "New URL" "${ACCESS_PANEL_URL}"
    ui_kv "Log" "${LOG_FILE}"
    _term ""

    STEP_NO=0
    STEP_TOTAL=${#apply[@]}
    access_apply "${apply[@]}"
    if (( ACCESS_APPLY_STATUS != 0 )); then
        exit "${ACCESS_APPLY_STATUS}"
    fi

    final_checks configure
    print_configure_summary
}

APT_KEEP_CONFIG=(-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

# --- update ---

stack_versions() {
    local php mariadb node nginx redis
    php="$(php -r 'echo PHP_VERSION;' 2>/dev/null || true)"
    mariadb="$(mariadb --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+-MariaDB' | cut -d- -f1 || true)"
    node="$(node -v 2>/dev/null | tr -d v || true)"
    nginx="$(nginx -v 2>&1 | grep -oE 'nginx/[0-9.]+' | cut -d/ -f2 || true)"
    redis="$(redis-server --version 2>/dev/null | grep -oE 'v=[0-9.]+' | cut -d= -f2 || true)"
    printf 'PHP %s · MariaDB %s · Node %s · NGINX %s · Redis %s' \
        "${php:-?}" "${mariadb:-?}" "${node:-?}" "${nginx:-?}" "${redis:-?}"
}

version_lt() {
    [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n1)" == "$1" ]]
}

apt_refresh() {
    (( APT_REFRESHED )) && return 0
    apt-get update
    APT_REFRESHED=1
}

apt_pending() {
    local out
    out="$(apt-get -s install "${APT_KEEP_CONFIG[@]}" "$@" 2>/dev/null)" || return 0
    grep -q '^Inst ' <<<"${out}"
}

update_php() {
    local current old_unit
    current="$(basename "${PHP_FPM_SOCKET}" .sock)"
    current="${current#php}"
    current="${current%-fpm}"

    add_php_repository
    apt_refresh
    if [[ "${current}" == "${PHP_VERSION}" ]] && ! apt_pending $(php_packages); then
        use_php_cli
        STEP_SKIP="already up to date"
        return 0
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y "${APT_KEEP_CONFIG[@]}" $(php_packages)
    use_php_cli
    systemctl enable --now "php${PHP_VERSION}-fpm"

    if [[ "${current}" == "${PHP_VERSION}" ]]; then
        return 0
    fi

    if [[ ! -f "${NGINX_SITE}" ]]; then
        warn "${NGINX_SITE} not found; point your NGINX config to /run/php/php${PHP_VERSION}-fpm.sock yourself."
        STEP_NOTE="PHP ${PHP_VERSION} installed, NGINX not switched"
        return 0
    fi
    log "Switching NGINX from PHP ${current} to PHP ${PHP_VERSION}..."
    cp -a "${NGINX_SITE}" "${UPDATE_BACKUP}/$(basename "${NGINX_SITE}")"
    sed -i "s#unix:/run/php/php[0-9.]*-fpm\.sock#unix:/run/php/php${PHP_VERSION}-fpm.sock#g" "${NGINX_SITE}"
    if ! nginx -t; then
        cp -a "${UPDATE_BACKUP}/$(basename "${NGINX_SITE}")" "${NGINX_SITE}"
        fatal "NGINX rejected the PHP ${PHP_VERSION} socket; the old configuration was restored."
    fi
    systemctl reload nginx
    PHP_FPM_SOCKET="/run/php/php${PHP_VERSION}-fpm.sock"
    PHP_SWITCHED=1

    old_unit="php${current}-fpm"
    if [[ -n "${current}" ]] && systemctl cat "${old_unit}.service" >/dev/null 2>&1; then
        systemctl disable --now "${old_unit}" || true
    fi
}

update_mariadb() {
    local current
    if ! systemctl cat mariadb.service >/dev/null 2>&1; then
        STEP_NOTE="MariaDB is not installed on this server"
        return 0
    fi
    current="$(mariadb --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+-MariaDB' | cut -d- -f1 || true)"

    if ! grep -qs "mariadb-server/${MARIADB_VERSION}/" /etc/apt/sources.list.d/mariadb.list /etc/apt/sources.list.d/mariadb.sources; then
        add_mariadb_repository
        APT_REFRESHED=0
    fi
    apt_refresh
    if [[ -n "${current}" ]] && ! version_lt "${current}" "${MARIADB_VERSION}" \
        && ! apt_pending mariadb-server mariadb-client; then
        STEP_SKIP="already up to date"
        return 0
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y "${APT_KEEP_CONFIG[@]}" mariadb-server mariadb-client
    systemctl enable mariadb
    systemctl restart mariadb
    if [[ -n "${current}" ]] && version_lt "${current}" "${MARIADB_VERSION}"; then
        mariadb-upgrade --force
    fi
    systemctl is-active --quiet mariadb || fatal "MariaDB did not start after the upgrade (see: journalctl -u mariadb)."
}

update_other_packages() {
    local changed=0 out

    if version_lt "$(node_major)" "${NODE_MAJOR}"; then
        ( umask 022; curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash - )
        APT_REFRESHED=0
    fi
    apt_refresh

    if apt_pending nodejs; then
        DEBIAN_FRONTEND=noninteractive apt-get install -y "${APT_KEEP_CONFIG[@]}" nodejs
        changed=1
    fi
    if apt_pending --only-upgrade nginx redis-server; then
        DEBIAN_FRONTEND=noninteractive apt-get install -y --only-upgrade "${APT_KEEP_CONFIG[@]}" nginx redis-server
        nginx -t
        systemctl reload-or-restart nginx
        if systemctl cat redis-server.service >/dev/null 2>&1; then
            systemctl restart redis-server
        fi
        changed=1
    fi
    if [[ -x /usr/local/bin/composer ]]; then
        out="$(composer self-update --no-interaction 2>&1)"
        printf '%s\n' "${out}"
        grep -qi 'already using the latest' <<<"${out}" || changed=1
    fi

    (( changed )) || STEP_SKIP="already up to date"
}

update_failure_hint() {
    if (( UPDATE_MAINTENANCE )); then
        printf 'Update stopped; the panel is still in maintenance mode. Backup: %s (panel.tar.gz = panel files, panel.sql.gz = database). To bring the panel back online: cd %s && php artisan up' \
            "${UPDATE_BACKUP}" "${PANEL_DIR}"
    else
        printf 'Update stopped; the panel itself is updated and online. Backup: %s (panel.tar.gz = panel files, panel.sql.gz = database).' \
            "${UPDATE_BACKUP}"
    fi
}

db_dump() {
    local dump=$1 db=$2
    if "${dump}" --single-transaction --quick "${db}" > "${UPDATE_BACKUP}/panel.sql" 2>>"${LOG_FILE}"; then
        return 0
    fi
    MYSQL_PWD="$(env_get DB_PASSWORD)" "${dump}" --single-transaction --quick \
        -h "$(env_get DB_HOST)" -P "$(env_get DB_PORT)" -u "$(env_get DB_USERNAME)" "${db}" \
        > "${UPDATE_BACKUP}/panel.sql"
}

update_backup() {
    local db dump

    UPDATE_BACKUP="${BACKUP_ROOT}/$(date +%Y%m%d-%H%M%S)"
    install -d -m 0700 "${UPDATE_BACKUP}"

    tar -czf "${UPDATE_BACKUP}/panel.tar.gz" \
        --exclude="${PANEL_DIR#/}/node_modules" \
        --exclude="${PANEL_DIR#/}/vendor" \
        -C / "${PANEL_DIR#/}"

    db="$(env_get DB_DATABASE)"
    [[ -n "${db}" ]] || fatal "DB_DATABASE is not set in ${PANEL_DIR}/.env."
    dump="$(command -v mariadb-dump || command -v mysqldump || true)"
    [[ -n "${dump}" ]] || fatal "mariadb-dump/mysqldump not found; cannot back up the database."

    db_dump "${dump}" "${db}"
    gzip -f "${UPDATE_BACKUP}/panel.sql"
    chmod 0600 "${UPDATE_BACKUP}"/*
    log "Backup saved to ${UPDATE_BACKUP}."
}

prune_update_backups() {
    local dir count
    local -a dirs=()

    [[ -d "${BACKUP_ROOT}" ]] || return 0
    while IFS= read -r dir; do
        dirs+=("${dir}")
    done < <(find "${BACKUP_ROOT}" -mindepth 1 -maxdepth 1 -type d \
        -regextype posix-extended -regex '.*/[0-9]{8}-[0-9]{6}(-[0-9]+)?' | sort)
    count=$(( ${#dirs[@]} - BACKUP_KEEP ))
    (( count > 0 )) || return 0
    for dir in "${dirs[@]:0:count}"; do
        [[ "${dir}" != "${UPDATE_BACKUP}" ]] || continue
        rm -rf -- "${dir}"
        _to_log "Removed old backup ${dir}"
    done
}

update_maintenance_on() {
    UPDATE_MAINTENANCE=1
    panel_artisan down
}

panel_up_to_date() {
    [[ -n "${PANEL_COMMIT}" && "${PANEL_COMMIT}" == "${PANEL_COMMIT_OLD}" ]] \
        && (( ! PHP_SWITCHED )) \
        && [[ -f "${PANEL_DIR}/vendor/autoload.php" && -f "${PANEL_DIR}/public/assets/manifest.json" ]]
}

update_download_panel() {
    if panel_up_to_date; then STEP_SKIP="already on the latest commit"; return 0; fi
    panel_fetch_source
}

update_php_dependencies() {
    if panel_up_to_date; then STEP_SKIP="already up to date"; return 0; fi
    cd "${PANEL_DIR}"
    composer install --no-dev --optimize-autoloader --no-interaction
}

update_build_frontend() {
    if panel_up_to_date; then STEP_SKIP="already up to date"; return 0; fi
    build_frontend
}

update_migrate() {
    if panel_up_to_date; then STEP_SKIP="already up to date"; return 0; fi
    panel_artisan migrate --seed --force --no-interaction
}

update_permissions() {
    chown -R "$(panel_owner)" "${PANEL_DIR}"
    chmod -R 755 "${PANEL_DIR}/storage" "${PANEL_DIR}/bootstrap/cache"
}

update_maintenance_off() {
    systemctl restart "$(basename "${PHP_FPM_SOCKET}" .sock)"
    systemctl reload-or-restart nginx
    panel_artisan up
    UPDATE_MAINTENANCE=0
}

update_wings() {
    local tmp=/usr/local/bin/.wings.new latest

    latest="$(wings_latest_version)"
    if [[ -n "${latest}" && "${latest#v}" == "${WINGS_VERSION_OLD#v}" ]]; then
        if systemctl is-active --quiet wings; then
            STEP_SKIP="already on ${WINGS_VERSION_OLD}"
            return 0
        fi
        systemctl reset-failed wings 2>/dev/null || true
        systemctl restart wings
        wings_wait_stable || fatal "Wings does not start (see: journalctl -u wings)."
        return 0
    fi

    curl -fL -o "${tmp}" "$(wings_download_url)"
    chmod 0755 "${tmp}"
    if ! "${tmp}" version >/dev/null 2>&1; then
        rm -f "${tmp}"
        fatal "The downloaded Wings binary does not run."
    fi
    cp -f /usr/local/bin/wings "${UPDATE_BACKUP}/wings" 2>/dev/null || true
    mv -f "${tmp}" /usr/local/bin/wings
    systemctl restart wings
    if ! wings_wait_stable; then
        journalctl -u wings --no-pager -n 60 | grep -vE 'wings\[[0-9]+\]: +(github\.com|runtime|main\.|[a-z0-9_./-]+\.go:[0-9]+)' || true
        if [[ -f "${UPDATE_BACKUP}/wings" ]]; then
            cp -f "${UPDATE_BACKUP}/wings" /usr/local/bin/wings
            systemctl restart wings || true
        fi
        fatal "The new Wings did not start; the previous Wings binary was put back (see: journalctl -u wings)."
    fi
    WINGS_VERSION_NEW="$(wings_version)"
}

short_commit() {
    if [[ -n "$1" ]]; then printf '%s' "${1:0:7}"; else printf 'unknown'; fi
}

print_update_summary() {
    ui_summary_title "Update complete"
    ui_kv "Panel" "${C_ACCENT}${PANEL_URL}${C_RESET}"
    ui_kv "Version" "${PANEL_BRANCH} @ $(short_commit "${PANEL_COMMIT}")"
    if [[ -n "${WINGS_VERSION_NEW}" ]]; then
        ui_kv "Wings" "${WINGS_VERSION_OLD:-unknown} → ${WINGS_VERSION_NEW}"
    fi
    ui_kv "Stack" "$(stack_versions)"
    ui_kv "Backup" "${UPDATE_BACKUP} ${C_DIM}(last ${BACKUP_KEEP} kept)${C_RESET}"
    ui_kv "Log" "${LOG_FILE}"

    ui_warnings
    _term ""
}

run_update() {
    local tool

    RUN_CONTEXT="update"
    [[ -f "${PANEL_DIR}/artisan" && -f "${PANEL_DIR}/.env" ]] \
        || fatal "No Pterodactyl panel found in ${PANEL_DIR}. Choose \"Install Pterodactyl v2\" instead."
    for tool in composer npm node unzip; do
        command -v "${tool}" >/dev/null 2>&1 || fatal "${tool} is not installed; it is needed to update the panel."
    done

    detect_php_fpm_socket
    PANEL_URL="$(env_get APP_URL)"
    PANEL_COMMIT_OLD="$(cat "${PANEL_COMMIT_FILE}" 2>/dev/null || true)"
    PANEL_COMMIT="$(panel_latest_commit)"
    if [[ -x /usr/local/bin/wings && -f "${WINGS_CONFIG}" ]]; then
        WINGS_VERSION_OLD="$(wings_version)"
        WINGS_VERSION_OLD="${WINGS_VERSION_OLD:-unknown}"
    fi

    ui_header "Update"
    ui_kv "Panel" "${PANEL_URL:-unknown}"
    ui_kv "Current" "${PANEL_BRANCH} @ $(short_commit "${PANEL_COMMIT_OLD}")"
    ui_kv "Latest" "${PANEL_BRANCH} @ $(short_commit "${PANEL_COMMIT}")"
    ui_kv "Stack" "$(stack_versions)"
    ui_kv "Target" "PHP ${PHP_VERSION} · MariaDB ${MARIADB_VERSION} · Node ${NODE_MAJOR} · latest NGINX/Redis/Composer"
    if [[ -n "${WINGS_VERSION_OLD}" ]]; then
        ui_kv "Wings" "${WINGS_VERSION_OLD} → latest release"
    fi
    _term ""
    if [[ -n "${PANEL_COMMIT}" && "${PANEL_COMMIT}" == "${PANEL_COMMIT_OLD}" ]]; then
        ui_info "The panel is already on the latest commit."
    fi
    ui_info "The panel files and database are backed up to ${BACKUP_ROOT} first."
    _term ""
    ui_select "Start the update?" "Start update" "Cancel"
    (( UI_CHOICE == 0 )) || ui_cancel

    local -a steps=(
        "Backing up panel and database|update_backup"
        "Enabling maintenance mode|update_maintenance_on"
        "Updating PHP to ${PHP_VERSION}|update_php"
        "Updating MariaDB to ${MARIADB_VERSION}|update_mariadb"
        "Updating Node.js, NGINX, Redis and Composer|update_other_packages"
        "Downloading Pterodactyl Panel 2.0|update_download_panel"
        "Installing PHP dependencies|update_php_dependencies"
        "Building panel frontend|update_build_frontend"
        "Migrating database|update_migrate"
        "Setting file permissions|update_permissions"
        "Disabling maintenance mode|update_maintenance_off"
    )
    if [[ -n "${WINGS_VERSION_OLD}" ]]; then
        steps+=("Updating Wings|update_wings")
    fi

    _term ""
    run_steps "${steps[@]}"

    final_checks update
    if ! checks_failed; then
        prune_update_backups
    fi
    print_update_summary
}

# --- main ---

main() {
    ui_init
    require_root
    log_init
    VC_TMPDIR="$(mktemp -d /tmp/pterodactyl-installer.XXXXXX)"
    check_os
    ui_require_terminal

    ui_header
    _term "  ${C_DIM}v${INSTALLER_VERSION} · ${PRETTY_NAME:-Ubuntu} · $(hostname -s)${C_RESET}"
    _term ""
    ui_select "What would you like to do?" \
        "Install Pterodactyl v2" \
        "Update Pterodactyl v2" \
        "Configure existing panel"

    case "${UI_CHOICE}" in
        0) run_install ;;
        1) run_update ;;
        2) run_configure ;;
    esac
}

main "$@"
