# barf - Bash AI-driven Recursive Feedback loop

[![Tests](https://github.com/danielmosss/barf-loop/workflows/Tests/badge.svg)](https://github.com/danielmosss/barf-loop/actions)
[![Coverage](https://github.com/danielmosss/barf-loop/workflows/Coverage/badge.svg)](https://github.com/danielmosss/barf-loop/actions)

A bash-based AI workflow orchestration tool extending Ralph's core loop architecture with operational visibility, context management, and structured recovery paths.

## Status

**Version:** 0.2.0 (Phase 1.5 Complete)

### Implemented Features

| Phase | Feature | Status |
|-------|---------|--------|
| **Phase 0** | CLI Foundation | ✅ Complete |
| | GNU-style argument parsing (`--issue=`, `--max=`, `--model=`) | ✅ |
| | Help system (`--help`, `-h`, per-command help) | ✅ |
| | Version display (`--version`, `-v`) | ✅ |
| | Strict mode validation (die on invalid mode) | ✅ |
| | Exit codes (0-6 defined) | ✅ |
| | Dependency checks (bash 4+, jq) | ✅ |
| | Configuration loading with fail-fast validation | ✅ |
| | Logging framework (DEBUG/INFO/WARN/ERROR) | ✅ |
| | Model context limits lookup table | ✅ |
| **Phase 1.1** | Core Infrastructure | ✅ Complete |
| | Issue parsing (KEY=VALUE frontmatter) | ✅ |
| | State machine validation (die on invalid transition) | ✅ |
| | File locking (.working suffix) | ✅ |
| | Auto-selection (IN_PROGRESS → PLANNED → NEW) | ✅ |
| | Crash recovery (resume or reset) | ✅ |
| | AGENTS.md bootstrap | ✅ |
| | Prompt templates (plan, build, split) | ✅ |
| | Main loop structure | ✅ |
| | Prompt variable substitution (sed-based) | ✅ |
| | Claude CLI integration | ✅ |
| | Dry-run mode (when Claude CLI not available) | ✅ |
| **Phase 1.2** | Progress Dashboard | ✅ Complete |
| | Progress bar rendering | ✅ |
| | Issue counting by state | ✅ |
| | PROGRESS.md generation | ✅ |
| | Multiple output formats (markdown, text, json) | ✅ |
| **Phase 1.3** | Context Management | ✅ Complete |
| | Stream-json token parsing | ✅ |
| | Real-time context monitoring | ✅ |
| | Context threshold detection | ✅ |
| | Split count tracking | ✅ |
| | Overflow handling (split/escalate) | ✅ |
| | Context status display | ✅ |
| | Automatic state transitions | ✅ |
| | Per-issue plan files | ✅ |
| **Phase 1.4** | Integration Testing | ✅ Complete |
| | Workflow integration tests (21) | ✅ |
| | Installation integration tests (9) | ✅ |
| **Phase 1.5** | Installation System | ✅ Complete |
| | install.sh global installer | ✅ |
| | `barf init` command | ✅ |
| | XDG-compliant directories | ✅ |
| | Fail-fast .barfrc validation | ✅ |
| | Cross-shell PATH setup (bash/zsh/fish) | ✅ |
| | Symlink follows for script location | ✅ |

## Installation

### Prerequisites

```bash
# Required
bash >= 4.0
jq

# For testing
bats-core
```

### Install Dependencies

**macOS:**
```bash
brew install bash jq bats-core
```

**Ubuntu/Debian:**
```bash
sudo apt-get install -y bash jq bats
```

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

```bash
cd my-project
barf init
```

This creates:
- `.barfrc` - Configuration file
- `issues/` - Issue tracking directory
- `issues/TEMPLATE.md` - Issue template
- `plans/` - Implementation plans (created on first run)
- `.logs/` - Execution logs
- `AGENTS.md` - Operational guide

### Verify Installation

```bash
barf --version
```

### Uninstall

```bash
./install.sh --uninstall
```

## Usage

```bash
# Initialize in a new project
barf init

# Show help
barf --help

# Show command-specific help
barf build --help

# Show status dashboard
barf status
barf status --format=json
barf status --format=text

# Plan an issue
barf plan --issue=001

# Build an issue
barf build --issue=001 --max=10

# Auto-select next issue
barf build
```

### Exit Codes

| Code | Meaning |
|------|---------|
| 0 | Success |
| 1 | General error |
| 2 | Invalid usage |
| 3 | Issue not found |
| 4 | Tests failed |
| 5 | Context overflow |
| 6 | Missing dependency |

## Testing

All tests use [BATS](https://github.com/bats-core/bats-core) (Bash Automated Testing System).

### Run All Tests

```bash
# Unit tests only
bats tests/unit/*.bats

# Integration tests only
bats tests/integration/*.bats

# All tests
bats tests/unit/*.bats tests/integration/*.bats
```

### Run Specific Test Suite

```bash
# Errors and exit codes
bats tests/unit/errors.bats

# Logging framework
bats tests/unit/log.bats

# Configuration
bats tests/unit/config.bats

# Core utilities
bats tests/unit/core.bats

# Issue management
bats tests/unit/issue.bats

# Progress dashboard
bats tests/unit/dashboard.bats

# CLI argument parsing
bats tests/unit/cli.bats
```

### Test Output

```
1..256
ok 1 barf --help shows usage
ok 2 barf -h shows usage
...
ok 256 custom ISSUES_DIR works
```

### Current Test Coverage

| Module | Tests | Status |
|--------|-------|--------|
| `lib/errors.sh` | 14 | ✅ Pass |
| `lib/log.sh` | 17 | ✅ Pass |
| `lib/config.sh` | 18 | ✅ Pass |
| `lib/core.sh` | 21 | ✅ Pass |
| `lib/issue.sh` | 41 | ✅ Pass |
| `lib/agents.sh` | 5 | ✅ Pass |
| `lib/dashboard.sh` | 26 | ✅ Pass |
| `lib/context.sh` | 26 | ✅ Pass |
| `barf` (CLI) | 19 | ✅ Pass |
| `barf init` | 15 | ✅ Pass |
| `install.sh` | 16 | ✅ Pass |
| **Unit Total** | **219** | **✅ All Pass** |
| **Integration Tests** | | |
| `workflow.bats` | 28 | ✅ Pass |
| `install.bats` | 9 | ✅ Pass |
| **Integration Total** | **37** | **✅ All Pass** |
| **Grand Total** | **256** | **✅ All Pass** |

## Project Structure

```
barf-loop/
├── README.md                 # This file
├── CLAUDE.md                 # Project instructions for Claude
├── install.sh                # Global installer script
├── .barfrc.example           # Example configuration
├── templates/
│   └── TEMPLATE.md           # Issue template for barf init
├── issues/                   # Issue files
│   └── TEMPLATE.md           # Issue template
├── plans/                    # Implementation plans (per-issue)
├── .logs/                    # Execution logs
├── interview/
│   ├── in/                   # Input materials
│   └── out/                  # Agent output (implementation plan, reviews)
├── tests/
│   ├── unit/                 # Unit tests
│   │   ├── errors.bats
│   │   ├── log.bats
│   │   ├── config.bats
│   │   ├── core.bats
│   │   ├── issue.bats
│   │   ├── agents.bats
│   │   ├── dashboard.bats
│   │   ├── context.bats
│   │   ├── init.bats
│   │   ├── install.bats
│   │   └── cli.bats
│   ├── integration/          # Integration tests (Phase 1.4)
│   ├── e2e/                  # End-to-end tests (Phase 1.4)
│   ├── fixtures/
│   │   └── .barfrc.test      # Test configuration fixture
│   └── helpers/
│       └── test_helper.bash
└── src/
    ├── barf                  # Main CLI script
    ├── lib/
    │   ├── errors.sh         # Exit codes, die()
    │   ├── log.sh            # Logging framework
    │   ├── config.sh         # Configuration loading
    │   ├── core.sh           # Dependency checks, utilities
    │   ├── output.sh         # Progress feedback, colors
    │   ├── issue.sh          # Issue parsing, state machine
    │   ├── agents.sh         # AGENTS.md management
    │   ├── dashboard.sh      # Progress dashboard
    │   └── context.sh        # Context management
    ├── prompts/
    │   ├── PROMPT_plan.md    # Planning prompt template
    │   ├── PROMPT_build.md   # Building prompt template
    │   └── PROMPT_split.md   # Issue splitting prompt template
    └── plugins/              # Plugin extensions (future)
```

## Configuration

Copy `.barfrc.example` to `.barfrc` in your project root:

```bash
cp .barfrc.example .barfrc
```

Configuration options:

```bash
# Context management
CONTEXT_USAGE_PERCENT=75      # Trigger split at 75% of model limit
MAX_AUTO_SPLITS=3             # Attempts before extended context

# Paths
ISSUES_DIR="issues"
PLAN_DIR="plans"
PROGRESS_FILE="PROGRESS.md"
AGENTS_FILE="AGENTS.md"

# Execution
CLAUDE_TIMEOUT=3600           # Timeout in seconds (default: 1 hour)
                              # Set to 0 to disable (not recommended)
                              # Common: 1800 (30min), 3600 (1hr), 7200 (2hr)
                              # Requires GNU 'timeout' command

# Models
PLAN_MODEL="opus"
BUILD_MODEL="sonnet"
SPLIT_MODEL="sonnet"
EXTENDED_CONTEXT_MODEL="opus"

# Validation (uncomment and customize)
# TEST_COMMAND="npm test"
# LINT_COMMAND="npm run lint"

# Git
PUSH_STRATEGY="iteration"     # iteration, on_complete, manual

# Logging
LOG_LEVEL="INFO"              # DEBUG, INFO, WARN, ERROR
```

## Architecture

See `interview/out/01-barf-implementation-plan.md` for detailed architecture documentation.

**Key Principles:**
- Bash enforces critical operations (context monitoring, state machine, dashboard)
- Claude handles judgment tasks (planning, implementation, splitting)
- Subagents preserve main context (heavy operations in isolated contexts)
- File-based state (issues/*.md, plans/{issue_id}.md, PROGRESS.md)
- Real-time context monitoring (TTY-aware display during execution)
- Automatic state transitions (plan creation → PLANNED, build start → IN_PROGRESS)

**State Machine:**
```mermaid
stateDiagram-v2
    [*] --> NEW
    NEW --> PLANNED
    PLANNED --> IN_PROGRESS
    IN_PROGRESS --> COMPLETED
    IN_PROGRESS --> STUCK
    PLANNED --> STUCK
    STUCK --> PLANNED
    STUCK --> SPLIT
    IN_PROGRESS --> SPLIT
    SPLIT --> COMPLETED
    COMPLETED --> [*]
```

**Automatic State Transitions:**
- **Plan mode completion**: Detects when `plans/{issue_id}.md` is created → transitions issue to `PLANNED`
- **Build mode start**: When building a `NEW` or `PLANNED` issue → transitions to `IN_PROGRESS` on first iteration
- **Claude completion**: When Claude marks issue as `COMPLETED` → final state reached
- **Dashboard sync**: `PROGRESS.md` updates automatically after each run

**Real-Time Context Monitoring:**
```
INFO: Context: 10230 / 200000 (5%)
INFO: Context: 45890 / 200000 (22%)
INFO: Context: 102390 / 200000 (51%)
INFO: Final Context: 102390 / 200000 (51%)
```
- Live updates during Claude execution (TTY only)
- Non-TTY environments (CI/logs) see no extra output
- Final context summary after completion

## License

MIT
