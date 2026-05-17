---
name: production-change-guardrails
description: Use for any Hermes server deploy or hotfix that touches Dockerfiles, docker-compose, entrypoints, startup hooks, volume scripts, or gateway runtime behavior. Enforces hard deployment gates. Done means gateway is running and Telegram ping is confirmed.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [deployment, devops, docker, compose, gateway, telegram, rollback]
    related_skills: [systematic-debugging, writing-plans, code-review]
---

# Production Change Guardrails

## Purpose

Use this skill for risky infra/runtime changes where a weak agent can misread partial success.

This skill enforces evidence-first rollout with hard stop gates.

## Definition Of Done

A task is only done when all are true:

1. `docker compose ps` shows `gateway` up and healthy.
2. Gateway process exists in the container (`hermes gateway run`).
3. `hermes status` reports `Gateway Service: running`.
4. Telegram ping verification is complete:
   - automated check succeeded, OR
   - user confirms they pinged on Telegram and received a response.

If any gate fails, status is `NOT DONE`.

## Hard Stop Rules

1. Never claim success from build logs alone.
2. Never treat container `running` as app `running`.
3. Never leave startup scripts with fatal optional installs.
4. Never overwrite remote files with unquoted heredocs.
5. Never skip rollback prep.

## Required Workflow

### 1) Preflight Snapshot

Run and capture:

- `hostname`, date/time, `df -h`
- `git status --short` for each repo touched
- `docker compose config -q`
- `docker compose ps`
- `docker inspect <gateway-container>` state + health + restart count

### 2) Change Isolation

- Make one concern per commit:
  - image/runtime changes in Hermes repo
  - persistent scripts in data repo
- Avoid mixed commits with unrelated files.

### 3) Safe Edit Patterns

- Use `cat <<'EOF'` for remote file writes.
- For startup hooks, optional tools must be non-fatal.
- If lock files/wrappers are introduced, verify they cannot block sibling services.

### 4) Deploy Sequence

1. `docker compose config -q`
2. `docker compose up -d` (or `down && up -d` if needed)
3. Wait for health checks to settle.
4. Run verification script (below).

### 5) Mandatory Verification

Run:

```bash
skills/software-development/production-change-guardrails/scripts/verify-hermes-deploy.sh .
```

For manual Telegram gate:

```bash
REQUIRE_TELEGRAM_ACK=1 TELEGRAM_PING_OK=1 \
skills/software-development/production-change-guardrails/scripts/verify-hermes-deploy.sh .
```

For automated outbound Telegram check:

```bash
TELEGRAM_BOT_TOKEN=... TELEGRAM_TEST_CHAT_ID=... \
skills/software-development/production-change-guardrails/scripts/verify-hermes-deploy.sh .
```

If verification fails, stop and fix before reporting completion.

### 6) Rollback Readiness

Before declaring done, record:

- last known good commit for each repo
- exact rollback commands
- service restart commands

See `references/rollback-template.md`.

### 7) Final Report Contract

Report these explicitly:

1. host checked
2. commit IDs created
3. container health result
4. gateway process result
5. `hermes status` gateway result
6. Telegram gate result (auto or user-confirmed)
7. rollback command set

## Notes

- `docker exec` PATH may differ from runtime PATH; use absolute binary paths for checks.
- A healthcheck can be wrong; always verify real process + app-native status.
