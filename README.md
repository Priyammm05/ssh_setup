# ssh_setup.sh

One-shot SSH setup for GitHub and/or Bitbucket. Safe to re-run — skips anything already done.

## Usage

```bash
chmod +x ssh_setup.sh
./ssh_setup.sh
```

## How it works

**First run** (no SSH key found)
- Generates an `ed25519` key
- Prints the public key and copies it to clipboard
- Shows the exact URL to add it on GitHub / Bitbucket
- **Exits** — nothing else runs until you've added the key

**Second run** (key exists)
- Starts `ssh-agent` and loads the key
- Writes `~/.ssh/config` entries for your chosen platform(s)
- Sets `git config` global name and email
- Verifies the SSH connection live and tells you if it worked

## What you'll be asked

| Prompt | Example |
|---|---|
| Git email | `you@example.com` |
| Full name | `Jane Doe` |
| Platform | `1` Bitbucket · `2` GitHub · `3` Both |

## Requirements

- `ssh-keygen`, `ssh-agent`, `git` — all pre-installed on macOS and most Linux distros
- Clipboard auto-copy works on macOS (`pbcopy`) and Linux (`xclip` / `xsel`)
