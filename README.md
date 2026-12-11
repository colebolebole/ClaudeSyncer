# Claude Desktop Session Sync (Windows)

A lightweight, zero-dependency hybrid Batch/PowerShell script for Windows that merges and shares local Claude Code session history across multiple accounts and organizations in the Claude Desktop app.

---

## Why This Exists

When you switch between multiple Claude accounts (e.g., Personal and Work) or organizations inside the Claude Desktop app on Windows:

* **Full conversation transcripts** (`.jsonl` files in `%USERPROFILE%\.claude\projects\`) are already stored globally on disk.
* **Sidebar session pointers** (`local_*.json` files) are isolated inside account- and organization-specific subdirectories (`<account-uuid>\<org-uuid>\`), hiding your existing sessions whenever you switch accounts.

Instead of relying on background polling tasks, this tool merges all existing `local_*.json` session pointers into a single master folder and replaces all other account/organization folders with **Windows Directory Junctions**. Once linked, every account and organization reads and writes to the exact same session list in real time.

---

## Features

* **Real-Time Native Syncing:** Uses Windows Directory Junctions (`New-Item -ItemType Junction`) so new, renamed, or deleted sessions update instantaneously across all accounts without background processes.
* **Automatic Account & Org Discovery:** Dynamically scans your `claude-code-sessions` directory for any current or future accounts and organizations.
* **Non-Destructive Merge & Backup:** Automatically creates a timestamped backup folder on your Desktop and copies any unique `local_*.json` files into the master directory before linking.
* **Idempotent Execution:** Safely skips folders that are already linked (`ReparsePoint`) and repairs any folders recreated by Claude Desktop app updates.
* **No Admin Required:** Windows directory junctions work under standard user privileges.

---

## Prerequisites

* **Windows 10 or Windows 11**
* Claude Desktop installed (must have signed into each account and opened the **Code** tab at least once so Windows generates the local `<account-uuid>\<org-uuid>` directories).

---

## Installation & Setup

1. **Clone or download** `Sync-Claude-Sessions.bat` from this repository.
2. **Configure your paths:** Open `Sync-Claude-Sessions.bat` in any text editor and update the `$base` and `$master` variables to match your local machine's paths:

```powershell
$base = "$env:LOCALAPPDATA\Claude-Data\<your-package-folder>\claude-code-sessions"
$master = "$base\<primary-account-uuid>\<primary-org-uuid>"
```

*(Tip: Check `%LOCALAPPDATA%\Claude-Data\` or `%APPDATA%\Claude\claude-code-sessions` to find your exact folder names.)*

3. **Run the script:** Double-click `Sync-Claude-Sessions.bat`.

---

## Usage

* **Initial Setup:** Double-click `Sync-Claude-Sessions.bat`. It will close Claude Desktop, create a timestamped backup on your Desktop, merge all existing session files, and link your folders.
* **Adding a New Account/Org:** Sign into the new account in Claude Desktop, open the **Code** tab once to initialize its folder, and double-click `Sync-Claude-Sessions.bat` again to link it into your shared pool.
* **Post-Update Repair:** If a Claude Desktop update ever overwrites a junction with a standard folder, re-run the `.bat` file to re-merge and re-link.

---

## Caveats & Limitations

* **Claude Code tab only:** This syncs sessions in the **Code** tab of Claude Desktop. Standard **Chat** tab conversations are stored on Anthropic's servers per account and are not affected.
* **Local machine only:** History is shared across accounts on the same Windows PC; it does not sync local sidebar metadata across separate computers.
* **Account switching stops active tasks:** Switching accounts inside Claude Desktop will still interrupt any actively running Code task.

---

## License

MIT License — feel free to fork, modify, and distribute.
