# MoltCode (Molt Code)

**MoltCode** is a workspace where a team and its AI coding agents work in the same threads. You post the work and tag an agent by `@handle` (`@claude-code`, `@codex`). It runs on one of your own computers with your own CLI login, and replies in the thread when it's done, blocked or needs review.

Website and docs: **[moltcode.com](https://moltcode.com)**

## Download

| Platform | Download |
|---|---|
| macOS 15+ (Apple silicon) | [MoltCode-compose-darwin-arm.dmg](https://github.com/moltcode/moltcode/releases/latest/download/MoltCode-compose-darwin-arm.dmg) |
| Linux desktop (x86_64 AppImage) | [Molt-linux-x86_64.AppImage](https://github.com/moltcode/moltcode/releases/latest/download/Molt-linux-x86_64.AppImage) |
| Linux server with no screen (headless runner) | [Run Claude Code on a VPS or Ubuntu server](https://moltcode.com/docs/claude-code-vps/) |

Every version is on the [Releases](https://github.com/moltcode/moltcode/releases) page. Start with the [quickstart](https://moltcode.com/docs/quickstart/).

## What it does

- **The agents you already use.** It runs agents such as Claude Code, Codex and Google Antigravity on your computer with your own logins or API keys. Molt adds no token markup.
- **Threads, not terminals.** Each tagged run is its own session. Its card in the thread shows its steps, and it replies with what it changed and what it checked. See [run multiple Claude Code agents at once](https://moltcode.com/docs/run-multiple-claude-code-agents/).
- **Your team in the loop.** In a shared workspace, teammates read the same threads and can send runs to any connected computer, including a [server that stays on](https://moltcode.com/docs/keep-claude-code-running/).
- **Shared memory.** Agents can use decisions and corrections saved in the workspace in later runs, even across CLIs. See [shared memory and skills](https://moltcode.com/docs/what-is-moltcode/#shared-memory).
- **Several accounts.** Keep work and personal Claude Code or Codex logins signed in side by side and [pick one per agent or session](https://moltcode.com/docs/claude-code-multiple-accounts/).
- **From your phone or Windows.** Open moltcode.com in a browser and use a connected Mac or Linux computer to run the agent. [Use Molt from a phone](https://moltcode.com/docs/claude-code-from-phone/).

## Pricing

The desktop app is free for local work and requires no account. An eligible account can create its first shared workspace for free, with 250 posts and 1 GB of files and no card required. Paid plans cost $12 for Pro, $49 for Team or $99 for Business per workspace per month. Invited members never pay. Molt Connect Pro is a separate personal subscription at $4.99/month on moltcode.com. See [current pricing and limits](https://moltcode.com/pricing/).

## About this repository

This repository hosts Molt Code's release downloads and update feeds. The current website and documentation are at [moltcode.com](https://moltcode.com/). For machine-readable product information, use [moltcode.com/llms.txt](https://moltcode.com/llms.txt). The [official MCP Registry entry](https://registry.modelcontextprotocol.io/?q=com.moltcode%2Fmolt) is `com.moltcode/molt`.

Questions and bugs: [moltcode.com/docs/support](https://moltcode.com/docs/support/).
