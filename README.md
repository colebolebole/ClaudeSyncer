# ClaudeSyncer

A lightweight, zero-dependency hybrid Batch/PowerShell script for Windows that automatically merges and shares local **Claude Code** session history across multiple accounts and organizations in the **Claude Desktop** app.

---

## Why ClaudeSyncer Exists

When you switch between multiple Claude accounts (e.g., Personal and Work) or organizations inside the Claude Desktop app on Windows:

* **Full conversation transcripts** (`.jsonl` files in `%USERPROFILE%\.claude\projects\`) are already stored globally on disk.
* **Sidebar session pointers** (`local_*.json` files) are isolated inside account- and organization-specific subdirectories (`<account-uuid>\<org-uuid>\`), hiding your existing sessions whenever you switch accounts.

Instead of relying on background polling tasks, **ClaudeSyncer** auto-detects your Claude Desktop installation, merges all existing `local_*.json` session pointers into a single master folder, and replaces all other account/organization folders with **Windows Directory Junctions**. Once linked, every account and organization reads and writes to the exact same session list in real time.

---

## Features

* **Zero Configuration (Auto-Detection):** Automatically locates your `claude-code-sessions` root (whether installed via Microsoft Store/MSIX or standard installer) and selects the workspace with the most existing sessions as the master folder.
* **Real-Time Native Syncing:** Uses Windows Directory Junctions (`New-Item -ItemType Junction`) so new, renamed, or deleted sessions update instantaneously across all accounts without background processes.
* **Automatic Account & Org Discovery:** Dynamically scans for any current or future accounts and organizations.
* **Non-Destructive Merge & Backup:** Automatically creates a timestamped backup folder on your Desktop (`ClaudeSyncer-Backup-...`) and copies any unique `local_*.json` files into the master directory before linking.
* **Idempotent Execution:** Safely skips folders that are already linked (`ReparsePoint`) and repairs any folders recreated by Claude Desktop app updates.
* **No Admin Required:** Windows directory junctions work under standard user privileges.

---

## Prerequisites

* **Windows 10 or Windows 11**
* **Claude Desktop** installed (must have signed into each account and opened the **Code** tab at least once so Windows generates the local `<account-uuid>\<org-uuid>` directories).

---

## Installation & Usage

1. **Download** `ClaudeSyncer.bat` from this repository.
2. **Double-click `ClaudeSyncer.bat`:**
   * It will automatically close Claude Desktop, create a timestamped backup on your Desktop, detect your accounts/organizations, merge all existing session files, and link every folder.
3. **Reopen Claude Desktop** and click the **Code** tab—all sessions across all accounts and organizations will appear in your sidebar.

### Adding a New Account or Repairing After an Update
* **Adding a new account/org:** Sign into the new account in Claude Desktop, open the **Code** tab once to initialize its folder, and double-click `ClaudeSyncer.bat` again to link it into your shared pool.
* **Post-update repair:** If a Claude Desktop update ever overwrites a junction with a standard folder, re-run `ClaudeSyncer.bat` to re-merge and re-link.

---

## Known UI Notices & Troubleshooting

When resuming a session started under a different account or organization, Claude Desktop may display two informational banners. Both are harmless expected behaviors:

### 1. *"Claude can't use thinking from another organization"*
* **Why it happens:** Anthropic binds extended thinking blocks to the specific organization/account that generated them.
* **What it does:** Claude safely drops the previous account's thinking blocks, rereads the visible chat transcript, and generates fresh thinking for your new turn. Your next response may take a few extra seconds and use slightly more input tokens, and the original thinking blocks remain intact if you switch back to the original account.

### 2. *"Couldn't save this session. If you quit now, it may not be in your session list..."*
* **Why it happens:** Claude Desktop attempts to sync session metadata to Anthropic's cloud under your currently active account and fails when it encounters a session ID created by a different account.
* **What it does:** Your full transcript (`.jsonl`) and local sidebar pointer (`local_*.json`) are still saved locally on your hard drive. If a session ever disappears from the sidebar, you can restore it anytime via **Help > Troubleshooting > Import Claude Code CLI Sessions** or from your Desktop backup folder.

---

## Caveats & Limitations

* **Claude Code tab only:** This syncs sessions in the **Code** tab of Claude Desktop. Standard **Chat** tab conversations are stored on Anthropic's servers per account and are not affected.
* **Local machine only:** History is shared across accounts on the same Windows PC; it does not sync local sidebar metadata across separate computers.
* **Account switching stops active tasks:** Switching accounts inside Claude Desktop will still interrupt any actively running Code task.

---

## License

MIT License — feel free to fork, modify, and distribute.
