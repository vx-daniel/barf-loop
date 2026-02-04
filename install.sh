#!/bin/bash
# install.sh - Install barf to ~/.local/share/barf
# Usage: ./install.sh [--source-only]

set -Eeuo pipefail

# Script directory (where install.sh lives)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Install locations (XDG-compliant)
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/share/barf}"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
BIN_LINK="${BIN_DIR}/barf"

# Colors for output
if [[ -t 1 ]]; then
    RED=$'\033[0;31m'
    GREEN=$'\033[0;32m'
    YELLOW=$'\033[1;33m'
    NC=$'\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    NC=''
fi

error() { echo -e "${RED}✗${NC} $*" >&2; }
info() { echo -e "${GREEN}✓${NC} $*"; }
warn() { echo -e "${YELLOW}!${NC} $*"; }

# Check prerequisites
check_prereqs() {
    local missing=()

    # Check bash version
    if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
        missing+=("bash >= 4.0 (current: ${BASH_VERSION})")
    fi

    # Check jq
    if ! command -v jq &>/dev/null; then
        missing+=("jq")
    fi

    if [[ ${#missing[@]} -gt 0 ]]; then
        error "Missing prerequisites:"
        for dep in "${missing[@]}"; do
            echo "  - $dep"
        done
        echo ""
        echo "Install with:"
        echo "  macOS:  brew install bash jq"
        echo "  Ubuntu: sudo apt-get install bash jq"
        return 1
    fi

    info "Prerequisites OK (bash ${BASH_VERSION}, jq $(jq --version 2>/dev/null || echo 'installed'))"
    return 0
}

# Install barf files
install_files() {
    info "Installing to ${INSTALL_DIR}"

    # Create install directory
    mkdir -p "$INSTALL_DIR"

    # Copy files from script directory
    cp -r "$SCRIPT_DIR/src" "$INSTALL_DIR/"

    # Copy prompts if they exist
    if [[ -d "$SCRIPT_DIR/src/prompts" ]]; then
        cp -r "$SCRIPT_DIR/src/prompts" "$INSTALL_DIR/"
    elif [[ -d "$SCRIPT_DIR/prompts" ]]; then
        cp -r "$SCRIPT_DIR/prompts" "$INSTALL_DIR/"
    fi

    # Copy templates
    if [[ -d "$SCRIPT_DIR/templates" ]]; then
        cp -r "$SCRIPT_DIR/templates" "$INSTALL_DIR/"
    fi

    # Copy config example
    if [[ -f "$SCRIPT_DIR/.barfrc.example" ]]; then
        cp "$SCRIPT_DIR/.barfrc.example" "$INSTALL_DIR/"
    fi

    # Make executable
    chmod +x "${INSTALL_DIR}/src/barf"

    info "Files installed"
}

# Create symlink
install_symlink() {
    info "Creating symlink at ${BIN_LINK}"

    # Create bin directory if missing
    mkdir -p "$BIN_DIR"

    # Remove old symlink if exists
    [[ -L "$BIN_LINK" ]] && rm "$BIN_LINK"
    [[ -f "$BIN_LINK" ]] && rm "$BIN_LINK"

    # Create new symlink
    ln -s "${INSTALL_DIR}/src/barf" "$BIN_LINK"

    info "Symlink created"
}

# Check if directory is in PATH
in_path() {
    local dir="$1"
    [[ ":$PATH:" == *":$dir:"* ]]
}

# Update shell RC file
update_shell_rc() {
    local rc_file="$1"
    local export_line='export PATH="$HOME/.local/bin:$PATH"'

    # Check if already present
    if grep -qF '.local/bin' "$rc_file" 2>/dev/null; then
        info "PATH already configured in $rc_file"
        return 0
    fi

    # Add to rc file
    cat >> "$rc_file" << 'EOF'

# Added by barf installer
export PATH="$HOME/.local/bin:$PATH"
EOF

    info "Updated $rc_file"
}

# Configure PATH
configure_path() {
    if in_path "$BIN_DIR"; then
        info "~/.local/bin already in PATH"
        return 0
    fi

    warn "~/.local/bin not in PATH"

    # Detect shell and update appropriate rc file
    local shell_name
    shell_name=$(basename "${SHELL:-bash}")

    case "$shell_name" in
        bash)
            if [[ -f "${HOME}/.bashrc" ]]; then
                update_shell_rc "${HOME}/.bashrc"
            elif [[ -f "${HOME}/.bash_profile" ]]; then
                update_shell_rc "${HOME}/.bash_profile"
            else
                update_shell_rc "${HOME}/.bashrc"
            fi
            ;;
        zsh)
            update_shell_rc "${HOME}/.zshrc"
            ;;
        fish)
            local fish_config="${HOME}/.config/fish/config.fish"
            mkdir -p "$(dirname "$fish_config")"
            if ! grep -qF '.local/bin' "$fish_config" 2>/dev/null; then
                echo 'set -gx PATH $HOME/.local/bin $PATH' >> "$fish_config"
                info "Updated $fish_config"
            fi
            ;;
        *)
            warn "Unknown shell: $shell_name"
            warn "Manually add to your shell RC:"
            echo '  export PATH="$HOME/.local/bin:$PATH"'
            ;;
    esac
}

# Verify installation
verify_install() {
    if [[ -x "$BIN_LINK" ]]; then
        info "Installation successful"
        echo ""
        echo "Next steps:"
        echo "  1. Restart your shell (or run: source ~/.bashrc)"
        echo "  2. Run: barf --version"
        echo "  3. In a project: barf init"
        return 0
    else
        error "Installation failed: $BIN_LINK not executable"
        return 1
    fi
}

# Uninstall
uninstall() {
    echo "Uninstalling barf..."

    if [[ -L "$BIN_LINK" ]]; then
        rm "$BIN_LINK"
        info "Removed symlink"
    fi

    if [[ -d "$INSTALL_DIR" ]]; then
        rm -rf "$INSTALL_DIR"
        info "Removed installation directory"
    fi

    info "Uninstall complete"
    echo ""
    echo "Note: PATH modifications in shell RC files were not removed."
}

# Main installation
main() {
    # Handle --source-only for testing
    if [[ "${1:-}" == "--source-only" ]]; then
        return 0
    fi

    # Handle --uninstall
    if [[ "${1:-}" == "--uninstall" ]]; then
        uninstall
        return 0
    fi

    echo "Installing barf..."
    echo ""

    check_prereqs || exit 1
    install_files
    install_symlink
    configure_path
    verify_install
}

# Only run main if not sourced
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
