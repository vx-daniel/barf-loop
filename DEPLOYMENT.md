# Deployment Guide

## Production Deployment Checklist

### Pre-Deployment

- [ ] All Phase 1 security issues fixed (#002, #003, #004, #005)
- [ ] All tests passing: `bats tests/unit/*.bats tests/integration/*.bats`
- [ ] Health check passes: `barf doctor`
- [ ] Security scan clean
- [ ] Test coverage ≥70% (run `./scripts/coverage.sh`)

### Environment Setup

1. **Install Dependencies**
   ```bash
   # Bash 4.0+
   bash --version

   # Claude CLI
   claude --version

   # jq for JSON parsing
   jq --version
   ```

2. **Install barf**
   ```bash
   git clone https://github.com/user/barf-loop.git
   cd barf-loop
   sudo ./install.sh
   ```

3. **Verify Installation**
   ```bash
   barf doctor
   # Should show all checks passing
   ```

### Project Setup

1. **Initialize Project**
   ```bash
   cd /path/to/project
   barf init
   ```

2. **Configure `.barfrc`**
   ```bash
   # Edit settings
   vim .barfrc

   # Key settings for production:
   CONTEXT_USAGE_PERCENT=75
   MAX_AUTO_SPLITS=3
   PLAN_MODEL=opus
   BUILD_MODEL=sonnet
   CLAUDE_TIMEOUT=3600
   ```

3. **Create Initial Issues**
   ```bash
   cp issues/TEMPLATE.md issues/001.md
   vim issues/001.md
   ```

### Operational Configuration

1. **Log Rotation**
   ```bash
   # In .barfrc
   MAX_LOG_SIZE=10485760    # 10MB
   MAX_LOG_FILES=10         # Keep 10 files
   ```

2. **Monitoring** (optional)
   - Set up log aggregation (e.g., to ELK stack)
   - Monitor `.logs/barf.log` for errors
   - Alert on ERROR level logs

3. **Backup Strategy**
   - Backup `issues/` directory regularly
   - Backup `plans/` directory
   - Version control recommended

### Running in Production

1. **Plan Mode**
   ```bash
   barf plan --issue=001
   ```

2. **Build Mode**
   ```bash
   barf build --issue=001
   ```

3. **Batch Processing**
   ```bash
   barf plan --batch=10      # Plan 10 NEW issues
   barf build --batch=3      # Build 3 issues sequentially
   ```

4. **Monitor Progress**
   ```bash
   barf status               # Dashboard view
   tail -f .logs/barf.log    # Live logs
   ```

### Troubleshooting

**Issue has .working file but no process running:**
```bash
barf doctor               # Shows incomplete work
# Check for running processes
ps aux | grep barf
# If no process, the .working file will be recovered on next run
```

**Log file too large:**
```bash
# Logs auto-rotate at 10MB
# Check current size
ls -lh .logs/barf.log*

# Adjust rotation settings in .barfrc
MAX_LOG_SIZE=5242880      # 5MB
```

**Health check failures:**
```bash
barf doctor
# Fix reported issues:
# - Missing dependencies: install claude, jq
# - Invalid .barfrc: check syntax
# - Missing directories: barf init will create them
```

**Context overflow issues:**
```bash
# Increase context limit (use 1M context model)
EXTENDED_CONTEXT_MODEL=sonnet-1m

# Or reduce context usage threshold
CONTEXT_USAGE_PERCENT=65
```

**Timeout errors:**
```bash
# Increase timeout in .barfrc
CLAUDE_TIMEOUT=7200       # 2 hours

# Or disable timeout (not recommended)
CLAUDE_TIMEOUT=0
```

### Security Considerations

- [ ] Never commit `.barfrc` with secrets
- [ ] Use environment variables for sensitive config
- [ ] Restrict file permissions: `chmod 600 .barfrc`
- [ ] Review TEST_COMMAND for safety (see security validation in config.sh)
- [ ] Validate ISSUE_ID inputs (protected by issue.sh validation)
- [ ] Audit command injection vectors (protected by security.sh)

### Maintenance

**Daily:**
- Check for incomplete work: `barf doctor`
- Review error logs: `grep ERROR .logs/barf.log`

**Weekly:**
- Check log file sizes: `du -h .logs/barf.log*`
- Verify backups
- Review issue progress: `barf status`

**Monthly:**
- Update dependencies
- Review security advisories
- Update barf: `git pull && sudo ./install.sh`

## Performance Tuning

**For large projects (100+ issues):**
- Use SSD for faster file I/O
- Increase context limits if needed
- Consider splitting into sub-projects
- Use batch mode: `barf build --batch=5`

**For slow Claude responses:**
- Check network latency
- Use faster model (sonnet) for simple tasks
- Increase CLAUDE_TIMEOUT if needed
- Use haiku for very simple tasks

**Optimize context usage:**
```bash
# Reduce context threshold
CONTEXT_USAGE_PERCENT=65

# Use extended context model sooner
MAX_AUTO_SPLITS=1
EXTENDED_CONTEXT_MODEL=sonnet-1m
```

## Monitoring & Alerting

**Key metrics to monitor:**
- Iteration completion time (check `.logs/iteration_*.json`)
- Context usage trends (logged in iteration JSON)
- Error rates in logs
- Disk usage (logs, issues)

**Alert on:**
- ERROR level logs
- Disk usage >80%
- Incomplete work >1 hour old
- Test failures

**Example monitoring setup:**
```bash
# Monitor for errors
tail -f .logs/barf.log | grep ERROR

# Check disk usage
df -h | grep "$(pwd)"

# Monitor incomplete work
watch -n 60 'find issues -name "*.md.working" -mmin +60'
```

## Rollback Procedure

If issues arise:
1. Stop any running barf processes: `pkill -f "barf build"`
2. Check for incomplete work: `barf doctor`
3. Review recent changes: `git log --oneline -10`
4. Restore from backup if needed
5. Verify: `barf doctor && barf status`

## CI/CD Integration

**GitHub Actions example:**
```yaml
name: Barf Build
on: [push]

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v2
      - name: Install barf
        run: sudo ./install.sh
      - name: Run health check
        run: barf doctor
      - name: Build issues
        run: barf build --batch=5 --max=10
      - name: Run tests
        run: bats tests/unit/*.bats tests/integration/*.bats
```

**GitLab CI example:**
```yaml
barf:
  stage: build
  script:
    - sudo ./install.sh
    - barf doctor
    - barf build --batch=5
  artifacts:
    paths:
      - issues/
      - plans/
      - .logs/
```

## Scaling Considerations

**Multiple projects:**
- Use separate directories
- Configure per-project .barfrc
- Isolate logs and state

**Parallel execution:**
- Different issues can run in parallel (separate directories)
- Use file locking via .working files (built-in)
- Monitor resource usage

**Resource limits:**
- CPU: Claude API is the bottleneck, not local CPU
- Memory: Minimal (<100MB per barf process)
- Disk: Monitor log growth, ~10MB per 10 iterations
- Network: Claude API requires stable connection

## Support

- GitHub Issues: https://github.com/user/barf-loop/issues
- Documentation: README.md, AGENTS.md
- Health Check: `barf doctor`
- Status: `barf status`

## Version History

- v0.2.0: Log rotation, health check, deployment guide
- v0.1.0: Initial release with core functionality
