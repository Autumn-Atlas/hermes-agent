# Rollback Template

Fill this before declaring done.

## Last Known Good

- Hermes repo commit: `<sha>`
- Hermes-data repo commit: `<sha>`

## Rollback Commands

```bash
# Hermes repo
cd /path/to/hermes

git checkout <good-hermes-sha>
docker compose build
docker compose up -d

# Hermes-data repo
cd /path/to/hermes-data
git checkout <good-data-sha>
```

## Verification After Rollback

```bash
cd /path/to/hermes
skills/software-development/production-change-guardrails/scripts/verify-hermes-deploy.sh .
```
