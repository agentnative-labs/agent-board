#!/usr/bin/env bash
# Renders the Homebrew cask for a published release zip and pushes it to the tap.
#
# Read from the environment only:
#   VERSION             Release version, x.y.z (required)
#   ZIP_PATH            The published AgentBoard-<version>.zip (required)
#   TAP_GITHUB_TOKEN    Token with Contents read and write on the tap (required unless DRY_RUN=1)
#   TAP_REPO            owner/repo of the tap (default agentnative-labs/homebrew-tap)
#   ALLOW_DOWNGRADE=1   Publish a version lower than the one in the tap
#   DRY_RUN=1           Print the decision and the rendered cask, then stop; no clone, no token
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP_NAME="AgentBoard"
CASK_TOKEN="agent-board"
CASK_FILE="Casks/$CASK_TOKEN.rb"
COMMIT_USER_NAME="github-actions[bot]"
COMMIT_USER_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
PUSH_ATTEMPTS=5
RETRY_DELAY_SECONDS=3
# codesign exits with 3 when the signature is valid but the requirement is not met.
CODESIGN_REQUIREMENT_FAILED=3

VERSION="${VERSION:-}"
ZIP_PATH="${ZIP_PATH:-}"
TAP_REPO="${TAP_REPO:-agentnative-labs/homebrew-tap}"
ALLOW_DOWNGRADE="${ALLOW_DOWNGRADE:-0}"
DRY_RUN="${DRY_RUN:-0}"
TAP_URL="https://github.com/$TAP_REPO.git"

export GIT_TERMINAL_PROMPT=0

fail() {
    echo "::error::$*" >&2
    exit 1
}

log() {
    echo "$*" >&2
}

[[ -n "$VERSION" ]] || fail "VERSION is required"
[[ -f "$ZIP_PATH" ]] || fail "ZIP_PATH '$ZIP_PATH' does not exist"
if [[ "$DRY_RUN" != "1" && -z "${TAP_GITHUB_TOKEN:-}" ]]; then
    fail "TAP_GITHUB_TOKEN is empty; see docs/RELEASING.md"
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

# The helper reads the token from the environment when git asks, so it never reaches argv, a URL or a config file.
# The empty first helper drops inherited ones such as osxkeychain, which would store the token.
tap_git() {
    # shellcheck disable=SC2016
    git -c credential.helper= \
        -c credential.helper='!f() { echo username=x-access-token; echo "password=$TAP_GITHUB_TOKEN"; }; f' \
        "$@"
}

# Homebrew's audit adds --check-notarization, which forces an online lookup; release.sh staples the ticket, so skip it.
is_notarized() {
    local app="$1" status=0
    codesign --verify -R=notarized "$app" >&2 || status=$?
    case "$status" in
        0) return 0 ;;
        "$CODESIGN_REQUIREMENT_FAILED") return 1 ;;
        *) log "::warning::codesign exited with $status during the notarization check; treating the build as not notarized"; return 1 ;;
    esac
}

is_lower_version() {
    [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1)" == "$1" ]]
}

SHA256="$(shasum -a 256 "$ZIP_PATH" | cut -d ' ' -f 1)"

APP_DIR="$WORK_DIR/app"
mkdir "$APP_DIR"
ditto -x -k "$ZIP_PATH" "$APP_DIR"
APP_PATH="$APP_DIR/$APP_NAME.app"
[[ -d "$APP_PATH" ]] || fail "$ZIP_PATH does not contain $APP_NAME.app"

RENDER_ARGS=(--version "$VERSION" --sha256 "$SHA256")
if is_notarized "$APP_PATH"; then
    DECISION="notarized: yes, stopgap included: no"
else
    DECISION="notarized: no, stopgap included: yes"
    RENDER_ARGS+=(--unsigned)
fi
log "$CASK_TOKEN $VERSION, sha256 $SHA256"
log "$DECISION"

RENDERED_CASK="$WORK_DIR/$CASK_TOKEN.rb"
"$SCRIPT_DIR/render-cask.sh" "${RENDER_ARGS[@]}" > "$RENDERED_CASK" || fail "rendering the cask failed"

if [[ "$DRY_RUN" == "1" ]]; then
    cat "$RENDERED_CASK"
    exit 0
fi

for attempt in $(seq 1 "$PUSH_ATTEMPTS"); do
    if [[ "$attempt" -gt 1 ]]; then
        sleep $((RETRY_DELAY_SECONDS * (attempt - 1)))
    fi
    log "Attempt $attempt of $PUSH_ATTEMPTS"
    TAP_DIR="$WORK_DIR/tap-$attempt"
    if ! tap_git clone --quiet --depth 1 "$TAP_URL" "$TAP_DIR"; then
        log "::warning::cloning $TAP_REPO failed"
        continue
    fi
    git -C "$TAP_DIR" config user.name "$COMMIT_USER_NAME"
    git -C "$TAP_DIR" config user.email "$COMMIT_USER_EMAIL"

    if [[ -f "$TAP_DIR/$CASK_FILE" ]]; then
        PUBLISHED_VERSION="$(sed -n 's/^ *version "\([^"]*\)"$/\1/p' "$TAP_DIR/$CASK_FILE")"
        [[ -n "$PUBLISHED_VERSION" ]] || fail "no version found in $CASK_FILE of $TAP_REPO"
        if [[ "$ALLOW_DOWNGRADE" != "1" ]] && is_lower_version "$VERSION" "$PUBLISHED_VERSION"; then
            fail "$VERSION is lower than $PUBLISHED_VERSION in $TAP_REPO; set ALLOW_DOWNGRADE=1 to publish it anyway"
        fi
    fi

    mkdir -p "$(dirname "$TAP_DIR/$CASK_FILE")"
    cp "$RENDERED_CASK" "$TAP_DIR/$CASK_FILE"
    git -C "$TAP_DIR" add -- "$CASK_FILE"
    if git -C "$TAP_DIR" diff --cached --quiet; then
        echo "::notice::$CASK_FILE in $TAP_REPO is already up to date for $VERSION"
        exit 0
    fi
    git -C "$TAP_DIR" commit --quiet -m "Brew cask update for $CASK_TOKEN version v$VERSION"

    if tap_git -C "$TAP_DIR" push --quiet origin HEAD; then
        log "Published $CASK_TOKEN $VERSION to $TAP_REPO"
        exit 0
    fi
    log "::warning::push to $TAP_REPO failed"
done
fail "publishing $CASK_FILE to $TAP_REPO failed after $PUSH_ATTEMPTS attempts; check that TAP_GITHUB_TOKEN can write to it"
