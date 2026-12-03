#!/usr/bin/env bash
# Deploys the Nuxt frontend to the on-premise server over SSH.
#
#   ./deploy-app.sh            sync, build on the server, restart, health check
#   ./deploy-app.sh --check    only log in and run the pre-flight checks
#   ./deploy-app.sh --install  additionally run `npm ci` on the server
#
# The SSH/sudo password is always prompted for and is never written to disk.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

INSTALL=0
CHECK_ONLY=0

usage() {
    echo "Usage: $(basename "$0") [--check] [--install]"
    echo "  --check    log in and run pre-flight checks only; change nothing"
    echo "  --install  run 'npm ci' on the server before building"
}

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --check) CHECK_ONLY=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Error: unknown option '$arg'"; usage; exit 1 ;;
    esac
done

die() {
    echo "Error: $*" >&2
    exit 1
}

# ---------------------------------------------------------------- configuration

[ -f "$ENV_FILE" ] || die ".env file not found at $ENV_FILE. Copy .env.template to .env and fill in your values."

# shellcheck disable=SC1090
source "$ENV_FILE"

MISSING=()
[ -z "${DEPLOY_HOST:-}" ] && MISSING+=("DEPLOY_HOST")
[ -z "${DEPLOY_USER:-}" ] && MISSING+=("DEPLOY_USER")
[ -z "${DEPLOY_REMOTE_DIR:-}" ] && MISSING+=("DEPLOY_REMOTE_DIR")
[ -z "${SERVICE_NAME:-}" ] && MISSING+=("SERVICE_NAME")
[ -z "${HEALTH_URL:-}" ] && MISSING+=("HEALTH_URL")
[ -z "${APP_BASE_URL:-}" ] && MISSING+=("APP_BASE_URL")
[ -z "${APP_API_URL:-}" ] && MISSING+=("APP_API_URL")

if [ ${#MISSING[@]} -gt 0 ]; then
    die "Missing required variables in .env: ${MISSING[*]}"
fi

HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-90}"
SSH_TARGET="$DEPLOY_USER@$DEPLOY_HOST"

command -v ssh >/dev/null || die "ssh not found"
command -v rsync >/dev/null || die "rsync not found"
command -v curl >/dev/null || die "curl not found"
[ -f "$APP_DIR/package.json" ] || die "package.json not found in $APP_DIR"

DIR_Q="$(printf '%q' "$DEPLOY_REMOTE_DIR")"
SERVICE_Q="$(printf '%q' "$SERVICE_NAME")"

# Values baked into the client and server bundles by `nuxt build`.
BUILD_ENV="API_URL=$(printf '%q' "$APP_API_URL") BASE_URL=$(printf '%q' "$APP_BASE_URL")"
if [ -n "${BUILD_NODE_OPTIONS:-}" ]; then
    BUILD_ENV="$BUILD_ENV NODE_OPTIONS=$(printf '%q' "$BUILD_NODE_OPTIONS")"
fi

# ----------------------------------------------------------- password and SSH

CTL_DIR="$(mktemp -d "${TMPDIR:-/tmp}/seiyuu-deploy.XXXXXX")"
chmod 700 "$CTL_DIR"
DEPLOY_PASSWORD=""

SSH_OPTS=(
    -o ControlMaster=auto
    -o "ControlPath=$CTL_DIR/c"
    -o ControlPersist=20m
    -o StrictHostKeyChecking=accept-new
    -o NumberOfPasswordPrompts=1
)
if [ -n "${DEPLOY_SSH_KEY:-}" ]; then
    DEPLOY_SSH_KEY="${DEPLOY_SSH_KEY/#\~/$HOME}"
    [ -f "$DEPLOY_SSH_KEY" ] || die "SSH key not found at $DEPLOY_SSH_KEY"
    SSH_OPTS+=(-i "$DEPLOY_SSH_KEY")
fi

cleanup() {
    ssh "${SSH_OPTS[@]}" -O exit "$SSH_TARGET" >/dev/null 2>&1 || true
    rm -rf "$CTL_DIR"
    DEPLOY_PASSWORD=""
}
trap cleanup EXIT

remote() {
    ssh -n "${SSH_OPTS[@]}" "$SSH_TARGET" "$1"
}

# Runs a command with sudo, feeding the password through stdin (never argv).
remote_sudo() {
    printf '%s\n' "$DEPLOY_PASSWORD" | ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "sudo -S -p '' $1"
}

read -rsp "Password for $SSH_TARGET: " DEPLOY_PASSWORD
echo
[ -n "$DEPLOY_PASSWORD" ] || die "Empty password"

# ssh asks for the password through a throwaway askpass helper. The password
# reaches only the first (master) ssh process; later calls reuse its connection.
ASKPASS="$CTL_DIR/askpass.sh"
printf '#!/bin/sh\nprintf "%%s\\n" "$DEPLOY_PASSWORD"\n' > "$ASKPASS"
chmod 700 "$ASKPASS"

echo "==> Connecting to $SSH_TARGET..."
if ! DEPLOY_PASSWORD="$DEPLOY_PASSWORD" SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force \
    ssh -n "${SSH_OPTS[@]}" "$SSH_TARGET" true; then
    die "SSH login failed"
fi

echo "==> Verifying sudo..."
remote_sudo "true" || die "sudo rejected the password"

# ------------------------------------------------------------- pre-flight

echo "==> Pre-flight checks..."

LOCAL_NUXT_MAJOR="$(sed -nE 's/^[[:space:]]*"nuxt":[[:space:]]*"[^0-9]*([0-9]+).*/\1/p' "$APP_DIR/package.json" | head -1)"
[ -n "$LOCAL_NUXT_MAJOR" ] || die "Could not read the nuxt version from package.json"

PREFLIGHT_OUT="$CTL_DIR/preflight.out"
ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "bash -s -- $DIR_Q $(printf '%q' "$DEPLOY_USER") $SERVICE_Q" > "$PREFLIGHT_OUT" <<'EOS' || die "Remote pre-flight failed (see message above)"
dir="$1"; user="$2"; svc="$3"
[ -d "$dir" ] || { echo "Remote directory not found: $dir" >&2; exit 1; }
systemctl cat "$svc" >/dev/null 2>&1 || { echo "systemd unit '$svc' not found. Install App/Deploy/seiyuu-moe-app.service first." >&2; exit 1; }
foreign="$(find "$dir" \( -path "$dir/node_modules" -o -path "$dir/dist" \) -prune -o ! -user "$user" -print -quit)"
[ -z "$foreign" ] || { echo "Not owned by $user (fix with: sudo chown -R $user:$user $dir): $foreign" >&2; exit 1; }
[ -f "$dir/node_modules/nuxt/package.json" ] || { echo "node_modules/nuxt missing on the server. Run once with --install." >&2; exit 1; }
sed -nE 's/^[[:space:]]*"version":[[:space:]]*"([0-9]+).*/\1/p' "$dir/node_modules/nuxt/package.json" | head -1
EOS
REMOTE_NUXT_MAJOR="$(cat "$PREFLIGHT_OUT")"

if [ "$INSTALL" -eq 0 ] && [ "$LOCAL_NUXT_MAJOR" != "$REMOTE_NUXT_MAJOR" ]; then
    die "package.json wants Nuxt $LOCAL_NUXT_MAJOR but the server has Nuxt $REMOTE_NUXT_MAJOR installed. Fix package.json or deploy with --install."
fi

if [ "$INSTALL" -eq 1 ]; then
    LOCK_NUXT_MAJOR="$(awk '/^    "(node_modules\/)?nuxt": \{/{f=1;next} f&&/"version"/{gsub(/[^0-9.]/,"",$2); split($2,a,"."); print a[1]; exit}' "$APP_DIR/package-lock.json")"
    if [ "$LOCK_NUXT_MAJOR" != "$LOCAL_NUXT_MAJOR" ]; then
        die "package-lock.json pins Nuxt $LOCK_NUXT_MAJOR but package.json wants Nuxt $LOCAL_NUXT_MAJOR. Regenerate the lockfile before using --install."
    fi
fi

echo "    Nuxt $LOCAL_NUXT_MAJOR (repo) / $REMOTE_NUXT_MAJOR (server), API_URL=$APP_API_URL"

if [ "$CHECK_ONLY" -eq 1 ]; then
    echo "==> Pre-flight passed (--check, nothing was changed)."
    exit 0
fi

# ------------------------------------------------------------------ sync

echo "==> Syncing files to $SSH_TARGET:$DEPLOY_REMOTE_DIR..."
rsync -azv --delete \
    --exclude '/node_modules/' \
    --exclude '/.nuxt/' \
    --exclude '/.nuxt.prev/' \
    --exclude '/dist/' \
    --exclude '/Deploy/' \
    --exclude '/.env' \
    --exclude '.git/' \
    --exclude '.vscode/' \
    --exclude '.DS_Store' \
    --exclude '._*' \
    --exclude '*.log' \
    -e "ssh -o ControlMaster=auto -o ControlPath=$CTL_DIR/c" \
    "$APP_DIR/" \
    "$SSH_TARGET:$DEPLOY_REMOTE_DIR/"

# ------------------------------------------------- stop, build, start

# Puts the previous build back and restarts the service.
rollback() {
    echo "==> Rolling back to the previous build..."
    remote_sudo "systemctl stop $SERVICE_Q" || true
    remote "cd $DIR_Q && rm -rf .nuxt && if [ -d .nuxt.prev ]; then mv .nuxt.prev .nuxt; fi" || true
    remote_sudo "systemctl start $SERVICE_Q" || true
}

echo "==> Stopping $SERVICE_NAME..."
remote_sudo "systemctl stop $SERVICE_Q"

remote "cd $DIR_Q && rm -rf .nuxt.prev && if [ -d .nuxt ]; then mv .nuxt .nuxt.prev; fi"

if [ "$INSTALL" -eq 1 ]; then
    echo "==> Installing dependencies (npm ci)..."
    if ! remote "cd $DIR_Q && env $BUILD_ENV npm ci --no-audit --no-fund"; then
        rollback
        die "npm ci failed. node_modules may be incomplete; fix it on the server."
    fi
fi

echo "==> Building on the server..."
if ! remote "cd $DIR_Q && env $BUILD_ENV npm run build"; then
    rollback
    die "Build failed; the previous build was restored."
fi

echo "==> Checking that $APP_API_URL is baked into the bundle..."
if ! remote "cd $DIR_Q && grep -rqF -- $(printf '%q' "$APP_API_URL") .nuxt/dist"; then
    rollback
    die "Built bundle does not contain APP_API_URL; the previous build was restored."
fi

echo "==> Starting $SERVICE_NAME..."
remote_sudo "systemctl start $SERVICE_Q"

# ---------------------------------------------------------- health check

echo "==> Waiting for $HEALTH_URL (up to ${HEALTH_TIMEOUT}s)..."
deadline=$((SECONDS + HEALTH_TIMEOUT))
healthy=0
while :; do
    state="$(remote "systemctl is-active $SERVICE_Q" || true)"
    code="$(curl -s -o /dev/null -L --max-time 10 -w '%{http_code}' "$HEALTH_URL" || true)"
    if [ "$state" = "active" ] && [ "$code" = "200" ]; then
        healthy=1
        break
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
        break
    fi
    sleep 3
done

if [ "$healthy" -ne 1 ]; then
    echo "Health check failed (service: ${state:-unknown}, HTTP: ${code:-n/a}). Recent logs:" >&2
    remote "journalctl -u $SERVICE_Q -n 30 --no-pager" >&2 || true
    rollback
    die "New version did not become healthy; the previous build was restored."
fi

remote "cd $DIR_Q && rm -rf .nuxt.prev" || true

echo "==> Deploy complete: $HEALTH_URL is up (HTTP $code)."
