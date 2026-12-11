<div align="center">

# 🔄 ClaudeSyncer

**Multiple Claude accounts in Claude Desktop — one click to switch, with your Claude Code history following you everywhere.**

![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?logo=windows&logoColor=white)
![Language](https://img.shields.io/badge/script-Batch%20%2B%20PowerShell-5391FE?logo=powershell&logoColor=white)
![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)
![Admin](https://img.shields.io/badge/admin-not%20required-brightgreen)
![License](https://img.shields.io/badge/license-MIT-blue)

[Quick start](#-quick-start) · [How it works](#-how-it-works) · [Commands](#-commands) · [FAQ](#-faq--troubleshooting)

</div>

---

## ✨ What it does

Claude Desktop only keeps one account signed in at a time, and each account gets its own separate list of **Code** tab sessions. Switching means signing out, signing back in with Google, and losing sight of your sessions.

**ClaudeSyncer fixes both problems with a single `.bat` file:**

| | |
|---|---|
| 👥 **Multi-account manager** | Sign in to each account once (with **Continue with Google** or email, just like normal). After that, switching is one click. |
| 🔁 **Auto-sync on every switch** | Every switch saves the current sign-in, swaps in the other account, merges your sessions and reopens Claude. |
| 🔗 **One shared session history** | Every account and organization points at the same session folder, so new, renamed or deleted sessions show up everywhere instantly. |
| 🖱️ **Desktop shortcuts** | Get a `Claude - Work` / `Claude - Personal` shortcut that switches and launches in a double-click. |
| 🛡️ **Safe by default** | Backups before merging, deleted sessions stay deleted, and a standalone Claude Code CLI is never touched. |
| 📦 **Zero setup** | No installs, no admin rights, no background process. Works with Microsoft Store and standard installs. |

---

## 🚀 Quick start

1. **Download** [`ClaudeSyncer.bat`](ClaudeSyncer.bat) and put it somewhere permanent (e.g. `Documents\ClaudeSyncer`).
2. **Double-click it.** You'll see:

   ```
   ClaudeSyncer - Claude Desktop accounts

   Signed in now: (not saved yet)  account f4307132
     No saved accounts yet.

     [number] Switch to that account (sessions sync automatically)
     A  Add an account (sign in with Google or email)
     S  Save the account signed in now
     R  Rename an account      D  Delete a saved account
     Y  Sync sessions now      C  Create desktop shortcuts
     Q  Quit
   ```

3. Press **S** to save the account you're signed in to right now (e.g. name it `Work`).
4. Press **A** to add another account:
   - Claude reopens **signed out**.
   - Click **Continue with Google** and pick the account in your browser.
   - Let the browser open Claude again. ClaudeSyncer notices you're signed in, asks for a name, and finishes on its own.
5. From now on, **type an account's number** to switch. Press **C** if you'd like desktop shortcuts.

> 💡 **Tip:** If your browser jumps straight into the wrong Google account, use the account picker on Google's page (or sign out of Google in the browser first).

---

## 🧠 How it works

```mermaid
flowchart LR
    A[Switch to 'Personal'] --> B[Close Claude Desktop]
    B --> C[Save 'Work' sign-in<br/>incl. refreshed tokens]
    C --> D[Restore 'Personal' sign-in]
    D --> E[Merge & link<br/>session folders]
    E --> F[Reopen Claude]
```

**Sign-ins.** A Claude Desktop sign-in lives in two places inside Claude's data folder: a few `oauth:*` / account entries in `config.json`, and Chromium storage (`Network` cookies, `Local Storage`, `Session Storage`, `IndexedDB`, `WebStorage`). ClaudeSyncer snapshots exactly those per account and swaps them while Claude is closed. All your other settings stay as they are.

**Sessions.** The Code tab keeps one pointer file (`local_<id>.json`) per session in `claude-code-sessions\<account>\<org>\`. ClaudeSyncer picks one *master* folder, merges every other folder into it (the newer copy wins, and sessions deleted anywhere are not brought back), and replaces the others with **directory junctions** to the master. Folders for newly added accounts are linked *before* Claude creates them, so the full history is there the first time you open the Code tab.

The full transcripts (`%USERPROFILE%\.claude\projects\*.jsonl`) were already shared, so only the pointers need linking.

---

## ⌨️ Commands

Everything in the menu also works from the command line (handy for shortcuts and scripts):

| Command | What it does |
|---|---|
| `ClaudeSyncer.bat` | Open the interactive menu |
| `ClaudeSyncer.bat list` | Show saved accounts and who's signed in |
| `ClaudeSyncer.bat add [name]` | Sign in to and save another account |
| `ClaudeSyncer.bat switch "<name>"` | Switch accounts (syncs automatically) |
| `ClaudeSyncer.bat save [name]` | Save or refresh the account signed in now |
| `ClaudeSyncer.bat rename "<name>"` | Rename a saved account (asks for the new name) |
| `ClaudeSyncer.bat remove "<name>"` | Forget a saved account |
| `ClaudeSyncer.bat sync` | Only merge and link session folders |
| `ClaudeSyncer.bat shortcuts` | Create a desktop shortcut per account |

---

## 📁 Where things are stored

| Path | Contents |
|---|---|
| `%LOCALAPPDATA%\ClaudeSyncer\profiles\<name>\` | Saved sign-in for each account |
| `%LOCALAPPDATA%\ClaudeSyncer\backups\` | Session-folder backups taken before merging (last 10 kept) |
| `%LOCALAPPDATA%\ClaudeSyncer\state.json` | Active account, master folder, Claude's location |
| `<Claude data folder>\config.json.cs-bak` | Copy of Claude's `config.json` from just before the last swap |

> 🔐 **Saved sign-ins contain login tokens.** They're encrypted for your Windows user, but treat the `profiles` folder like a password and never share it.

---

## ❓ FAQ & troubleshooting

<details>
<summary><b>A switch opened Claude on the login screen</b></summary>

The saved sign-in expired or was revoked (for example, you signed out of that account on the web). Sign in again in Claude, then run ClaudeSyncer and press **S** to re-save it under the same name.
</details>

<details>
<summary><b>"Claude can't use thinking from another organization"</b></summary>

This is harmless. Extended-thinking blocks are tied to the organization that produced them. When you resume a session from another account, Claude skips those blocks, rereads the visible transcript and thinks afresh. The originals are still there if you switch back.
</details>

<details>
<summary><b>"Couldn't save this session. If you quit now, it may not be in your session list…"</b></summary>

This is also harmless. Claude tries to sync session metadata to the cloud under your current account, and that fails for a session created by another account. The transcript and the local pointer are still saved on disk. If a session ever goes missing, use **Help → Troubleshooting → Import Claude Code CLI Sessions**, or restore it from `%LOCALAPPDATA%\ClaudeSyncer\backups`.
</details>

<details>
<summary><b>A Claude update broke the sharing</b></summary>

If an update replaces a link with a normal folder, the next switch (or **Y** / `sync`) merges it back in and re-links it.
</details>

<details>
<summary><b>I moved ClaudeSyncer.bat and my shortcuts stopped working</b></summary>

The shortcuts point to the script's location. Run it from the new place and press **C** to recreate them.
</details>

<details>
<summary><b>Will it close my Claude Code CLI too?</b></summary>

No. It only closes Claude Desktop and the processes Desktop runs from its own data folder.
</details>

---

## ⚠️ Limitations

- **Code tab only.** Chat tab conversations live on Anthropic's servers per account and aren't affected.
- **One PC.** Saved sign-ins and shared history stay on this Windows machine.
- **Switching restarts Claude**, which interrupts any running Code task.
- **Built on Claude Desktop internals.** If a future version changes how it stores sign-ins, a switch may show the login screen. Sign in and press **S** to re-save.

---

## 📄 License

[MIT](LICENSE). Fork it, tweak it, share it.

<div align="center"><sub>Not affiliated with or endorsed by Anthropic.</sub></div>
