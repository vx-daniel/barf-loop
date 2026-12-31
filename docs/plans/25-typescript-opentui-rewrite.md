# Plan: Rewrite barf-loop in TypeScript + OpenTUI

## Decision

Rewrite barf-loop using:
- **Runtime:** Bun (fast, single-binary compile)
- **TUI:** @opentui/react (React patterns for terminal UI)
- **Language:** TypeScript (type safety, proper error handling)

## Why This Stack

| Bash Problem | TypeScript Solution |
|--------------|-------------------|
| Silent exits with `set -e` | Try/catch, proper error propagation |
| 2 jq forks per JSON line | Native `JSON.parse()` |
| Background IPC via temp files | Async/await, streams |
| State via mutable globals | Typed classes, immutable patterns |
| Hand-rolled spinner (fragile) | OpenTUI components |
| 4.1K LOC, 93 functions | ~1.5-2K LOC, cleaner abstractions |

## Architecture

```
src/
├── index.ts              # CLI entry point
├── cli/
│   ├── args.ts           # Argument parsing
│   └── commands/         # plan, build, status, init, doctor
├── core/
│   ├── issue.ts          # Issue parsing, state machine
│   ├── context.ts        # Context monitoring, overflow detection
│   ├── claude.ts         # Claude CLI wrapper, stream parsing
│   └── config.ts         # .barfrc loading (TOML or keep bash-compat)
├── ui/
│   ├── App.tsx           # Main OpenTUI app
│   ├── Spinner.tsx       # Context-aware spinner
│   ├── ProgressBar.tsx   # Context usage bar
│   └── StatusLine.tsx    # Tool name + progress display
└── types/
    └── index.ts          # Issue, Config, State types
```

## Key Components

### 1. Issue State Machine (type-safe)
```typescript
type IssueState = 'NEW' | 'PLANNED' | 'IN_PROGRESS' | 'STUCK' | 'SPLIT' | 'COMPLETED';

const VALID_TRANSITIONS: Record<IssueState, IssueState[]> = {
  NEW: ['INTERVIEWED', 'PLANNED'],
  PLANNED: ['IN_PROGRESS', 'STUCK', 'SPLIT'],
  // ...
};

function transition(issue: Issue, to: IssueState): Issue {
  if (!VALID_TRANSITIONS[issue.state].includes(to)) {
    throw new InvalidTransitionError(issue.state, to);
  }
  return { ...issue, state: to };
}
```

### 2. Claude Stream Parser (async iterator)
```typescript
async function* parseClaudeStream(process: Subprocess): AsyncGenerator<ClaudeEvent> {
  for await (const line of process.stdout) {
    const event = JSON.parse(line);
    if (event.message?.usage) {
      yield { type: 'usage', tokens: extractTokens(event) };
    }
    if (event.message?.content?.some(c => c.type === 'tool_use')) {
      yield { type: 'tool', name: event.message.content.find(c => c.type === 'tool_use').name };
    }
  }
}
```

### 3. OpenTUI Progress Display
```tsx
function ContextMonitor({ usage, limit, tool }: Props) {
  const percent = Math.min(100, (usage / limit) * 100);

  return (
    <Box flexDirection="row">
      <Spinner type="dots" />
      <Text bold color="blue">{tool}</Text>
      <Text> | </Text>
      <ProgressBar value={percent} width={20} />
      <Text> {usage} / {limit} ({percent.toFixed(0)}%)</Text>
    </Box>
  );
}
```

## Migration Strategy

### Phase 1: Core Foundation (Week 1)
- [ ] Project setup: Bun, TypeScript, OpenTUI
- [ ] CLI argument parsing (commander or native)
- [ ] Issue file parser (frontmatter → typed object)
- [ ] State machine with typed transitions
- [ ] Config loader (.barfrc compatible OR migrate to TOML)

### Phase 2: Claude Integration (Week 1-2)
- [ ] Claude subprocess spawning
- [ ] Stream-json async parser
- [ ] Context monitoring with overflow detection
- [ ] Signal handling (SIGTERM on overflow)

### Phase 3: TUI Layer (Week 2)
- [ ] OpenTUI app shell
- [ ] Spinner component
- [ ] Progress bar component
- [ ] Status line composition
- [ ] Dashboard generation (PROGRESS.md)

### Phase 4: Commands (Week 2-3)
- [ ] `barf init` - project setup
- [ ] `barf plan` - single iteration planning
- [ ] `barf build` - iterative building
- [ ] `barf status` - display issue states
- [ ] `barf doctor` - health check

### Phase 5: Polish (Week 3-4)
- [ ] Tests (Bun test runner or vitest)
- [ ] Error handling and user-friendly messages
- [ ] Single binary build (`bun build --compile`)
- [ ] Installation script updates
- [ ] Documentation

## Files to Create

```
barf-ts/
├── package.json
├── tsconfig.json
├── bunfig.toml
├── src/
│   ├── index.ts
│   ├── cli/...
│   ├── core/...
│   ├── ui/...
│   └── types/...
├── tests/
│   ├── issue.test.ts
│   ├── context.test.ts
│   └── integration/...
└── scripts/
    └── install.sh        # Keep bash for shell integration
```

## Config Decision

**Option A: Keep .barfrc bash-compatible**
- Users don't need to migrate
- Parse with regex (same as current)
- Slightly awkward in TS

**Option B: Migrate to .barfrc.toml**
- Type-safe config loading
- Better IDE support
- Breaking change (provide migration tool)

**Recommendation:** Start with Option A for backwards compatibility, add TOML support later.

## Verification

```bash
# Build
bun build --compile --outfile=barf ./src/index.ts

# Run tests
bun test

# Integration test
cd /path/to/test-project
./barf plan --issue=001
./barf build --issue=001 --max=3
./barf status
```

## Timeline

| Week | Focus | Deliverable |
|------|-------|-------------|
| 1 | Foundation | CLI + issue parsing + state machine |
| 2 | Core | Claude integration + streaming + TUI |
| 3 | Commands | All commands working |
| 4 | Polish | Tests, build, install, docs |

## Risks & Mitigations

| Risk | Mitigation |
|------|-----------|
| OpenTUI is v0.1.x (unstable) | Pin version, fallback to @opentui/core if needed |
| Bun compile issues | Test early, have Node fallback ready |
| .barfrc parsing edge cases | Keep regex-based parser, extensive tests |
| User migration friction | Document clearly, keep bash behavior identical |

## Sources

- [OpenTUI GitHub](https://github.com/anomalyco/opentui)
- [OpenTUI Docs](https://opentui.com/)
- [@opentui/core npm](https://www.npmjs.com/package/@opentui/core)
- [@opentui/react npm](https://www.npmjs.com/package/@opentui/react)
