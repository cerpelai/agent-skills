---
name: gotify
description: >-
  Send push notifications to Gotify apps on user confirmation requests, long-running
  task completion, alerts, or workflow updates. Reads app tokens from `~/.config/gotify/tokens/<appname>`
  and server URL from `~/.config/gotify/config.yaml`.
compatibility: Requires curl and jq (or python3) in PATH. Configure ~/.config/gotify/config.yaml and tokens in ~/.config/gotify/tokens/<appname>.
metadata:
  {
    "author": "akhy",
    "version": "1.0.0",
    "openclaw":
      {
        "emoji": "🔔",
        "homepage": "https://gotify.net",
        "keywords": ["gotify", "notification", "push", "alert", "notify", "ping"],
        "requires": { "bins": ["curl"] },
        "install": [],
      },
  }
---

# Gotify Notification Skill

Send push notifications to Gotify applications.

## Use Cases

Trigger this skill when:
- Asking the user for confirmation, input, or choice after a step
- Long-running jobs, builds, test suites, or background tasks complete
- Critical errors or warnings need immediate user attention
- Reporting milestone progress in autonomous workflows

## Configuration

### 1. Server Configuration

Config is stored in `~/.config/gotify/config.yaml`:

```yaml
server: https://gotify.mdgrd.net
```

Alternatively set `GOTIFY_URL` in the environment or pass `--url <url>`.

### 2. Application Tokens

Store plain text app tokens by app name in `~/.config/gotify/tokens/<appname>`:

```bash
mkdir -p ~/.config/gotify/tokens
echo "A1b2C3d4E5f6G7" > ~/.config/gotify/tokens/antigravity
chmod 600 ~/.config/gotify/tokens/*
```

Default app name is `default` unless specified with `-a <appname>` or `GOTIFY_APP`.

## Helper Script

All notifications are dispatched via `scripts/gotify.sh`:

```bash
bash gotify/scripts/gotify.sh [options] "<message>"
```

### Options

| Flag | Description | Default |
|------|-------------|---------|
| `-a, --app <name>` | App token name in `~/.config/gotify/tokens/<name>` | `default` |
| `-t, --title <title>` | Notification title | None |
| `-m, --message <text>` | Notification message body | Required |
| `-p, --priority <0-10>` | Priority: `0-3` (quiet/low), `4-7` (normal), `8-10` (urgent/high) | `5` |
| `--markdown` | Enable markdown rendering in client | disabled |
| `--click-url <url>` | Action URL when notification is tapped/clicked | None |
| `-u, --url <url>` | Override Gotify server URL | config file / env |
| `--token <token>` | Override app token explicitly | token file / env |

## Examples

### 1. Task Completed (Normal Priority)

```bash
bash gotify/scripts/gotify.sh -a antigravity \
  -t "Build Finished" \
  -m "Test suite passed and artifacts deployed successfully."
```

### 2. Waiting for User Confirmation / Choice (High Priority)

```bash
bash gotify/scripts/gotify.sh -a antigravity \
  -p 8 \
  --markdown \
  -t "Action Required: Confirmation" \
  -m "Migration script is ready to run on staging. Please confirm to proceed."
```

### 3. Notification with Click URL

```bash
bash gotify/scripts/gotify.sh -a antigravity \
  -t "MR Created" \
  --click-url "https://gitlab.example.com/project/-/merge_requests/12" \
  -m "Merge request #12 created for gotify notification skill."
```

### 4. Piped Message from Stdin

```bash
echo "Process finished with exit code $?" | bash gotify/scripts/gotify.sh -a antigravity -t "Job Status"
```
