#!/usr/bin/env bash
# =============================================================================
# SSH Setup Script for GitHub / Bitbucket (or both)
# Idempotent — safe to run multiple times.
#
# Flow:
#   Run 1 (no key exists)  → generate key → print pubkey → EXIT and ask user
#                             to add the key to their platform(s), then re-run
#   Run 2+ (key exists)    → skip generation → configure everything → verify
# =============================================================================

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

ok()   { echo -e "${GREEN}  ✔  $*${RESET}"; }
info() { echo -e "${CYAN}  ℹ  $*${RESET}"; }
warn() { echo -e "${YELLOW}  ⚠  $*${RESET}"; }
step() { echo -e "\n${BOLD}──── $* ────${RESET}"; }

# =============================================================================
# 0. Collect user input
# =============================================================================
step "SSH Setup"

if [[ -z "${GIT_EMAIL:-}" ]]; then
  read -rp "  Enter your Git email address: " GIT_EMAIL
fi

if [[ -z "${GIT_NAME:-}" ]]; then
  read -rp "  Enter your full name (for git config): " GIT_NAME
fi

# Platform selection
echo ""
echo -e "  ${BOLD}Which platform(s) are you using?${RESET}"
echo "    1) Bitbucket only"
echo "    2) GitHub only"
echo "    3) Both"
read -rp "  Enter choice [1/2/3]: " PLATFORM_CHOICE

USE_BITBUCKET=false
USE_GITHUB=false

case "$PLATFORM_CHOICE" in
  1) USE_BITBUCKET=true ;;
  2) USE_GITHUB=true ;;
  3) USE_BITBUCKET=true; USE_GITHUB=true ;;
  *) echo "  Invalid choice. Defaulting to Both."; USE_BITBUCKET=true; USE_GITHUB=true ;;
esac

KEY_TYPE="${SSH_KEY_TYPE:-ed25519}"
KEY_PATH="$HOME/.ssh/id_${KEY_TYPE}"

# =============================================================================
# 1. Ensure ~/.ssh exists
# =============================================================================
step "1. SSH directory"

if [[ ! -d "$HOME/.ssh" ]]; then
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  ok "Created ~/.ssh with permissions 700"
else
  chmod 700 "$HOME/.ssh"
  ok "~/.ssh already exists"
fi

# =============================================================================
# 2. SSH key — generate if missing, then STOP
# =============================================================================
step "2. SSH key"

KEY_WAS_JUST_GENERATED=false

if [[ -f "$KEY_PATH" ]]; then
  ok "SSH key already exists at $KEY_PATH — skipping generation"
else
  ssh-keygen -t "$KEY_TYPE" -C "$GIT_EMAIL" -f "$KEY_PATH" -N ""
  ok "Generated new $KEY_TYPE key at $KEY_PATH"
  KEY_WAS_JUST_GENERATED=true
fi

if $KEY_WAS_JUST_GENERATED; then
  PUB_KEY=$(cat "${KEY_PATH}.pub")

  echo ""
  echo -e "${YELLOW}${BOLD}  ════════════════════════════════════════════════════════${RESET}"
  echo -e "${YELLOW}${BOLD}  ACTION REQUIRED — Add this key, then run the script again${RESET}"
  echo -e "${YELLOW}${BOLD}  ════════════════════════════════════════════════════════${RESET}"
  echo ""
  echo -e "${BOLD}  Your public key:${RESET}"
  echo ""
  echo -e "${CYAN}${PUB_KEY}${RESET}"
  echo ""

  if $USE_GITHUB; then
    echo -e "${BOLD}  GitHub    →${RESET}  https://github.com/settings/keys"
    echo -e "     Click ${BOLD}\"New SSH key\"${RESET}, paste the key above, save."
    echo ""
  fi
  if $USE_BITBUCKET; then
    echo -e "${BOLD}  Bitbucket →${RESET}  https://bitbucket.org/account/settings/ssh-keys/"
    echo -e "     Click ${BOLD}\"Add key\"${RESET}, paste the key above, save."
    echo ""
  fi

  if command -v pbcopy &>/dev/null; then
    echo "$PUB_KEY" | pbcopy
    info "Public key copied to clipboard — just paste!"
  elif command -v xclip &>/dev/null; then
    echo "$PUB_KEY" | xclip -selection clipboard
    info "Public key copied to clipboard — just paste!"
  elif command -v xsel &>/dev/null; then
    echo "$PUB_KEY" | xsel --clipboard --input
    info "Public key copied to clipboard — just paste!"
  fi

  echo ""
  echo -e "${YELLOW}${BOLD}  Once done, run this script again to complete setup.${RESET}"
  echo ""
  exit 0
fi

# =============================================================================
# 3. SSH agent
# =============================================================================
step "3. SSH agent"

if ! pgrep -u "$USER" ssh-agent > /dev/null 2>&1; then
  eval "$(ssh-agent -s)" > /dev/null
  ok "ssh-agent started"
else
  ok "ssh-agent already running"
fi

if ! ssh-add -l 2>/dev/null | grep -q "$KEY_PATH"; then
  ssh-add "$KEY_PATH" 2>/dev/null
  ok "Key added to ssh-agent"
else
  ok "Key already loaded in ssh-agent"
fi

# =============================================================================
# 4. SSH config
# =============================================================================
step "4. SSH config (~/.ssh/config)"

SSH_CONFIG="$HOME/.ssh/config"

write_host_entry() {
  local host="$1"
  local hostname="$2"

  if [[ -f "$SSH_CONFIG" ]] && grep -q "Host ${host}" "$SSH_CONFIG"; then
    ok "${host} entry already in ~/.ssh/config"
  else
    cat >> "$SSH_CONFIG" <<EOF

Host ${host}
  HostName ${hostname}
  User git
  IdentityFile $KEY_PATH
  AddKeysToAgent yes
  IdentitiesOnly yes
EOF
    chmod 600 "$SSH_CONFIG"
    ok "${host} entry added to ~/.ssh/config"
  fi
}

$USE_GITHUB    && write_host_entry "github.com"    "github.com"
$USE_BITBUCKET && write_host_entry "bitbucket.org" "bitbucket.org"

# =============================================================================
# 5. Git global config
# =============================================================================
step "5. Git global config"

CURRENT_EMAIL=$(git config --global user.email 2>/dev/null || echo "")
CURRENT_NAME=$(git config --global user.name 2>/dev/null || echo "")

if [[ "$CURRENT_EMAIL" != "$GIT_EMAIL" ]]; then
  git config --global user.email "$GIT_EMAIL"
  ok "git config user.email set to $GIT_EMAIL"
else
  ok "git config user.email already set to $GIT_EMAIL"
fi

if [[ "$CURRENT_NAME" != "$GIT_NAME" ]]; then
  git config --global user.name "$GIT_NAME"
  ok "git config user.name set to '$GIT_NAME'"
else
  ok "git config user.name already set to '$GIT_NAME'"
fi

# =============================================================================
# 6. Verify SSH connections
# =============================================================================
step "6. Verifying SSH connections"

ALL_OK=true

verify_github() {
  local output
  output=$(ssh -T -o StrictHostKeyChecking=no -o BatchMode=yes git@github.com 2>&1 || true)
  if echo "$output" | grep -qi "successfully authenticated"; then
    ok "GitHub: authenticated successfully"
    info "  Response: $output"
  else
    ALL_OK=false
    warn "GitHub: authentication failed"
    info "  Response: $output"
    info "  → Add your public key at https://github.com/settings/keys"
    info "    Run: cat ${KEY_PATH}.pub | pbcopy"
  fi
}

verify_bitbucket() {
  local output
  output=$(ssh -T -o StrictHostKeyChecking=no -o BatchMode=yes git@bitbucket.org 2>&1 || true)
  # Bitbucket success: "authenticated via ssh key" OR "logged in as"
  if echo "$output" | grep -qiE "authenticated via ssh key|logged in as"; then
    ok "Bitbucket: authenticated successfully"
    info "  Response: $output"
  else
    ALL_OK=false
    warn "Bitbucket: authentication failed"
    info "  Response: $output"
    info "  → Add your public key at https://bitbucket.org/account/settings/ssh-keys/"
    info "    Run: cat ${KEY_PATH}.pub | pbcopy"
  fi
}

$USE_GITHUB    && verify_github
$USE_BITBUCKET && verify_bitbucket

# =============================================================================
# 7. Summary
# =============================================================================
step "Summary"

echo ""
echo -e "${BOLD}Key location :${RESET}  $KEY_PATH"
echo -e "${BOLD}Key type     :${RESET}  $KEY_TYPE"
echo -e "${BOLD}Email        :${RESET}  $GIT_EMAIL"
echo -e "${BOLD}Name         :${RESET}  $GIT_NAME"
echo ""

if $ALL_OK; then
  echo -e "${GREEN}${BOLD}  ✔ Everything is set up and working. You're good to go!${RESET}"
else
  echo -e "${YELLOW}${BOLD}  ⚠ Setup complete but SSH auth failed for one or more hosts.${RESET}"
  echo -e "${YELLOW}  Add the public key to the platform(s) above, then run this script again.${RESET}"
fi
echo ""
