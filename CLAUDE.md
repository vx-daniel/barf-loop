# Project


## Folder Structure
- `interview/in/` - Input materials. Place files here for AI Agents to read as source context. Keep your contributions and source materials in this folder.
- `interview/out/` - Agent Output. AI-generated content goes here, keep separate from input to prevent self-biasing on previous outputs. Agents should write their work here.
- `src/` - Script source directory, this is the default path for all scripts and source code
- `.logs/` - Logs from running the script


## Planning Requirements

**All implementation plans must be saved to `interview/out/`** with the following naming convention:

- **Pattern:** `NN-descriptive-name.md` where `NN` is a sequential number (zero-padded to 2 digits)
- **Example:** `11-realtime-context-overflow-interruption.md`

**Process:**

1. When creating a plan, determine the next sequential number by checking existing files in `interview/out/`
2. Use a descriptive, hyphenated name that clearly indicates the plan's purpose
3. Save the final plan to `interview/out/NN-descriptive-name.md`
4. This keeps all AI-generated plans organized and separate from source materials

**Rationale:** Maintaining plans in a numbered sequence creates a clear audit trail of project evolution and prevents plans from mixing with source code or input materials.


## Skills

| Skill | Description |
|-------|-------------|
| `bash-defensive-patterns` | Master defensive Bash programming techniques for production-grade scripts. Use when writing robust shell scripts, CI/CD pipelines, or system utilities requiring fault tolerance and safety. |
| `bash-linux` | Bash/Linux terminal patterns. Critical commands, piping, error handling, scripting. Use when working on macOS or Linux systems. |
| `bats-testing-patterns` | Master Bash Automated Testing System (Bats) for comprehensive shell script testing. Use when writing tests for shell scripts, CI/CD pipelines, or requiring test-driven development of shell utilities. |


## Subagents

| Agent | Description |
|-------|-------------|
| `cli-developer` | Expert CLI developer specializing in command-line interface design, developer tools, and terminal applications. Masters user experience, cross-platform compatibility, and building efficient CLI tools. |
| `code-reviewer` | Expert code reviewer specializing in code quality, security vulnerabilities, and best practices across multiple languages. Masters static analysis, design patterns, and performance optimization. |
| `compliance-auditor` | Expert compliance auditor specializing in regulatory frameworks, data privacy laws, and security standards. Masters GDPR, HIPAA, PCI DSS, SOC 2, and ISO certifications. |
| `context-manager` | Expert context manager specializing in information storage, retrieval, and synchronization across multi-agent systems. Masters state management, version control, and data lifecycle. |
| `documentation-engineer` | Expert documentation engineer specializing in technical documentation systems, API documentation, and developer-friendly content. Masters documentation-as-code and automated generation. |
| `error-coordinator` | Expert error coordinator specializing in distributed error handling, failure recovery, and system resilience. Masters error correlation, cascade prevention, and automated recovery strategies. |
| `error-detective` | Expert error detective specializing in complex error pattern analysis, correlation, and root cause discovery. Masters distributed system debugging and error tracking. |
| `git-workflow-manager` | Expert Git workflow manager specializing in branching strategies, automation, and team collaboration. Masters Git workflows, merge conflict resolution, and repository management. |
| `performance-monitor` | Expert performance monitor specializing in system-wide metrics collection, analysis, and optimization. Masters real-time monitoring, anomaly detection, and performance insights. |
| `prompt-engineer` | Expert prompt engineer specializing in designing, optimizing, and managing prompts for large language models. Masters prompt architecture and evaluation frameworks. |
| `react-specialist` | Expert React specialist mastering React 18+ with modern patterns and ecosystem. Specializes in performance optimization, advanced hooks, and server components. |
| `task-distributor` | Expert task distributor specializing in intelligent work allocation, load balancing, and queue management. Masters priority scheduling and capacity tracking. |
| `tooling-engineer` | Expert tooling engineer specializing in developer tool creation, CLI development, and productivity enhancement. Masters tool architecture and plugin systems. |
| `typescript-pro` | Expert TypeScript developer specializing in advanced type system usage, full-stack development, and build optimization. Masters type-safe patterns for frontend and backend. |


## Core Methodology

### AGENTS.md - Your Operational Guide

Barf maintains `AGENTS.md` as a persistent operational guide (under 60 lines):

```bash
# Automatically created on first plan/build
cat AGENTS.md
```

**What goes in AGENTS.md:**
- Build and test commands
- Validation commands (tests, typecheck, lint)
- Operational learnings (discovered patterns, key utilities)
- Important file locations

Claude references this file during planning and building, providing consistent operational context without cluttering conversation history.