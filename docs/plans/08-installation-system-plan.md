# Barf Installation System Implementation Plan

**Date:** 2026-02-04
**Author:** Claude (via brainstorming)
**Status:** Design Approved

## Executive Summary

Design and implement a global installation system for barf that follows XDG Base Directory specification. Barf installs once to `~/.local/share/barf/` with a symlink at `~/.local/bin/barf`, while each project maintains its own `.barfrc`, issues, and logs.

## Goals

1. Single global installation (`~/.local/share/barf/`)
2. XDG-compliant directory structure
3. Per-project configuration via `.barfrc`
4. `barf init` command for project setup
5. Fail-fast validation (require `.barfrc` in project)
6. Cross-shell support (bash, zsh, fish)

## Architecture

### Installation Model

```
Global Installation:
~/.local/share/barf/          # XDG data directory
├── src/
│   ├── barf                  # Main CLI
│   └── lib/                  # Libraries (errors, log, config, etc.)
├── prompts/                  # PROMPT_*.md templates
└── .barfrc.example           # Config template

~/.local/bin/barf             # Symlink -> ~/.local/share/barf/src/barf

Per-Project Structure:
my-project/
├── .barfrc                   # Required config (fail if missing)
├── issues/                   # Issue tracking
│   └── TEMPLATE.md
├── .logs/                    # Execution logs
├── AGENTS.md                 # Auto-generated operational guide
└── PROGRESS.md               # Auto-generated progress
```

### Installation Flow

```mermaid
graph TD
    A[Run install.sh] --> B{Check prerequisites}
    B -->|Missing| C[Error: Install bash 4+, jq]
    B -->|OK| D[Create ~/.local/share/barf/]
    D --> E[Copy src/, prompts/, .barfrc.example]
    E --> F[Create ~/.local/bin/ if missing]
    F --> G[Symlink ~/.local/bin/barf]
    G --> H{~/.local/bin in PATH?}
    H -->|No| I[Update shell RC files]
    H -->|Yes| J[Done]
    I --> J
    J --> K[Test: barf --version]
```

### Project Initialization Flow

```mermaid
graph TD
    A[User: barf init] --> B{.barfrc exists?}
    B -->|Yes| C[Error: Already initialized]
    B -->|No| D[Copy .barfrc.example to .barfrc]
    D --> E[Create issues/ directory]
    E --> F[Copy TEMPLATE.md to issues/]
    F --> G[Create .logs/ directory]
    G --> H[Bootstrap AGENTS.md]
    H --> I[Success message with next steps]
```

### Runtime Configuration Loading

```mermaid
graph TD
    A[barf command] --> B{.barfrc exists?}
    B -->|No| C[Error: Not initialized<br/>Run 'barf init']
    B -->|Yes| D[Load .barfrc]
    D --> E[Validate required vars]
    E --> F{Valid?}
    F -->|No| G[Die with validation error]
    F -->|Yes| H[Continue execution]
```

## Implementation Details

### 1. install.sh Script

**Location:** Root of barf repo
**Purpose:** Install barf globally

```bash
#!/bin/bash
# install.sh - Install barf to ~/.local/share/barf

set -Eeuo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

error() { echo -e "${RED}✗${NC} $*" >&2; }
info() { echo -e "${GREEN}✓${NC} $*"; }
warn() { echo -e "${YELLOW}!${NC} $*"; }

# Install location
INSTALL_DIR="${HOME}/.local/share/barf"
BIN_DIR="${HOME}/.local/bin"
BIN_LINK="${BIN_DIR}/barf"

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
        exit 1
    fi

    info "Prerequisites OK"
}

# Install barf files
install_files() {
    info "Installing to ${INSTALL_DIR}"

    # Create install directory
    mkdir -p "$INSTALL_DIR"

    # Copy files
    cp -r src "$INSTALL_DIR/"
    cp -r prompts "$INSTALL_DIR/"
    cp .barfrc.example "$INSTALL_DIR/"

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
    local export_line="export PATH=\"\$HOME/.local/bin:\$PATH\""

    # Check if already present
    if grep -qF "$export_line" "$rc_file" 2>/dev/null; then
        info "PATH already configured in $rc_file"
        return 0
    fi

    # Add to rc file
    cat >> "$rc_file" << EOF

# Added by barf installer
$export_line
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
    shell_name=$(basename "$SHELL")

    case "$shell_name" in
        bash)
            if [[ -f "${HOME}/.bashrc" ]]; then
                update_shell_rc "${HOME}/.bashrc"
            else
                update_shell_rc "${HOME}/.bash_profile"
            fi
            ;;
        zsh)
            update_shell_rc "${HOME}/.zshrc"
            ;;
        fish)
            local fish_config="${HOME}/.config/fish/config.fish"
            mkdir -p "$(dirname "$fish_config")"
            echo "set -gx PATH \$HOME/.local/bin \$PATH" >> "$fish_config"
            info "Updated $fish_config"
            ;;
        *)
            warn "Unknown shell: $shell_name"
            warn "Manually add to your shell RC:"
            echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
            ;;
    esac
}

# Verify installation
verify_install() {
    if [[ -x "$BIN_LINK" ]]; then
        info "Installation successful"
        echo ""
        echo "Run 'barf --version' to verify (restart shell first if PATH was updated)"
        echo "Run 'barf init' in a project directory to set up barf"
    else
        error "Installation failed: $BIN_LINK not executable"
        exit 1
    fi
}

# Main installation
main() {
    echo "Installing barf..."
    echo ""

    check_prereqs
    install_files
    install_symlink
    configure_path
    verify_install
}

main "$@"
```

**Key Features:**
- Checks bash 4+ and jq prerequisites
- Creates `~/.local/share/barf/` and copies files
- Symlinks to `~/.local/bin/barf`
- Auto-detects shell (bash/zsh/fish) and updates PATH
- Verifies installation

### 2. barf init Command

**Modify:** `src/barf`
**Add:** `init` mode to `VALID_MODES`

**Changes to src/barf:**

```bash
# Near line 57 - Add init to valid modes
VALID_MODES="plan build split status init"

# After main() but before run_loop() - Add init_project function
init_project() {
    info "Initializing barf in current directory: $(pwd)"

    # Check if already initialized
    if [[ -f ".barfrc" ]]; then
        die "$EXIT_INVALID_USAGE" "Already initialized: .barfrc exists

To reinitialize, remove .barfrc first"
    fi

    # Find .barfrc.example from installation
    local example_file="${SCRIPT_DIR}/../.barfrc.example"
    if [[ ! -f "$example_file" ]]; then
        die "$EXIT_GENERAL_ERROR" "Installation error: .barfrc.example not found at $example_file"
    fi

    # Copy config template
    cp "$example_file" .barfrc
    info "Created .barfrc"

    # Create directories
    mkdir -p issues
    info "Created issues/ directory"

    # Copy issue template if available
    local template_src="${SCRIPT_DIR}/../templates/TEMPLATE.md"
    if [[ -f "$template_src" ]]; then
        cp "$template_src" issues/TEMPLATE.md
        info "Created issues/TEMPLATE.md"
    fi

    mkdir -p .logs
    info "Created .logs/ directory"

    # Bootstrap AGENTS.md
    agents_ensure_exists
    info "Created AGENTS.md"

    # Success message
    echo ""
    echo "✓ Barf initialized successfully"
    echo ""
    echo "Next steps:"
    echo "  1. Edit .barfrc to customize configuration"
    echo "  2. Create issue files in issues/ (see issues/TEMPLATE.md)"
    echo "  3. Run 'barf status' to see current state"
    echo "  4. Run 'barf plan --issue=001' to start planning"
}

# In main() function, after parse_args and before load_config
main() {
    parse_args "$@"

    # Handle init mode (no config required yet)
    if [[ "$MODE" == "init" ]]; then
        init_project
        exit "$EXIT_SUCCESS"
    fi

    # Load and validate config (fail fast)
    load_config

    # ... rest of main()
}
```

### 3. Configuration Validation

**Modify:** `src/lib/config.sh`
**Add:** Fail-fast check for `.barfrc`

```bash
# At start of load_config() function
load_config() {
    local config_file=".barfrc"

    # FAIL FAST: .barfrc must exist
    if [[ ! -f "$config_file" ]]; then
        die "$EXIT_INVALID_USAGE" "Configuration not found: .barfrc

Barf requires a .barfrc file in the current directory.

Initialize a new project:
  barf init

Or copy from installation:
  cp ~/.local/share/barf/.barfrc.example .barfrc"
    fi

    # Load configuration
    log_info "Loading config from $config_file"
    # shellcheck disable=SC1090
    source "$config_file"

    # Validate required variables
    validate_config
}
```

### 4. Directory Structure Changes

**Add to repo:**

```
barf-loop/
├── install.sh              # NEW: Installation script
├── templates/              # NEW: Template files
│   └── TEMPLATE.md         # Move from issues/TEMPLATE.md
└── ... (existing structure)
```

**Move:** `issues/TEMPLATE.md` → `templates/TEMPLATE.md`
**Reason:** Installation copies templates, not issues

### 5. Update Documentation

**Modify:** `README.md` - Installation section

```markdown
## Installation

### Install Globally

```bash
# Clone the repository
git clone https://github.com/yourusername/barf-loop.git
cd barf-loop

# Run installer
./install.sh
```

The installer will:
- Copy barf to `~/.local/share/barf/`
- Create symlink at `~/.local/bin/barf`
- Add `~/.local/bin` to your PATH (if needed)

### Initialize a Project

In your project directory:

```bash
barf init
```

This creates:
- `.barfrc` - Configuration file
- `issues/` - Issue tracking directory
- `.logs/` - Execution logs
- `AGENTS.md` - Operational guide

### Verify Installation

```bash
barf --version
```

## Usage

```bash
# In your project (after barf init)
barf status              # Show dashboard
barf plan --issue=001    # Plan an issue
barf build --issue=001   # Build an issue
```
```

## Testing Strategy

### Unit Tests

**Add:** `tests/unit/install.bats`

Test cases:
- Init command creates `.barfrc`, `issues/`, `.logs/`
- Init fails if `.barfrc` already exists
- Config loading fails without `.barfrc`
- Config loading succeeds with `.barfrc`

**Add:** `tests/integration/install_test.bats`

Test cases:
- Full installation to temp directory
- Symlink creation
- PATH configuration (mock)
- `barf init` in clean directory
- `barf` commands fail without init

### Manual Testing

1. **Fresh installation:**
   ```bash
   ./install.sh
   barf --version
   ```

2. **Project initialization:**
   ```bash
   mkdir test-project
   cd test-project
   barf init
   ls -la  # Verify .barfrc, issues/, .logs/
   ```

3. **Fail-fast behavior:**
   ```bash
   mkdir test-fail
   cd test-fail
   barf status  # Should error: .barfrc not found
   ```

## Migration Plan

For existing barf-loop development environment:

1. No changes needed during development
2. Run `barf init` to test initialization
3. Installation testing in isolated environment
4. Document installation in README

## Rollout Checklist

- [ ] Create `install.sh` script
- [ ] Add `init` mode to barf
- [ ] Move `issues/TEMPLATE.md` to `templates/TEMPLATE.md`
- [ ] Update `.barfrc` loading to fail-fast
- [ ] Update README installation section
- [ ] Write unit tests for init command
- [ ] Write integration tests for installation
- [ ] Test installation in clean environment
- [ ] Update `.barfrc.example` with comments about installation
- [ ] Add uninstall instructions to README

## Future Enhancements

1. **Package managers:**
   - Homebrew formula (`brew install barf`)
   - apt/deb package
   - AUR package (Arch)

2. **Smart init:**
   - Detect project type (npm, cargo, etc.)
   - Pre-configure TEST_COMMAND, LINT_COMMAND

3. **Multi-project management:**
   - `barf projects list`
   - `barf projects switch <name>`

4. **Updates:**
   - `barf update` - Pull latest version
   - Version compatibility checks

## Risk Assessment

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|------------|
| PATH not updated correctly | Medium | High | Clear manual instructions, detect common shells |
| .barfrc missing breaks workflow | Low | High | Fail-fast with helpful error, init command |
| Symlink breaks on some systems | Low | Medium | Test on Linux/macOS, document fallback |
| User modifies installed files | Low | Low | Document that changes require reinstall |

## Success Criteria

✓ Single command installation (`./install.sh`)
✓ Barf accessible from any directory
✓ Project initialization creates all required files
✓ Missing `.barfrc` fails with helpful message
✓ Existing development workflow unchanged
✓ All tests pass
✓ Documentation updated

---

**Implementation Priority:** High
**Estimated Effort:** 4-6 hours
**Dependencies:** None (extends existing system)
