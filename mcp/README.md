# Cleaning Tracker AI connector

A small MCP server that runs in your own Cloudflare account. It lets Claude or
another AI app read your chores, their due days and when they were done.

**It can see** each chore's name, room, interval, due day, snooze day and
completion days.
**It cannot see** chore notes, and it cannot change anything in Cleaning
Tracker.

```
Cleaning Tracker ── publishes a snapshot ──▶ Worker ◀── reads ── AI app
```

## Set it up

You need Node 22.19 or newer and a Cloudflare account. The free plan is enough.

1. Deploy, then set two secrets. Make both up with a password manager and keep
   them there.

   ```sh
   cd mcp
   npm ci
   npx wrangler deploy
   npx wrangler secret put MCP_ACCESS_PASSWORD    # 12+ characters
   npx wrangler secret put CLEANING_SYNC_TOKEN    # 32+ characters
   ```

   The first deploy creates the storage it needs, may add its ID to
   `wrangler.toml` (you don't have to commit that), and prints the address.
2. In Cleaning Tracker, open **Settings → AI connector**, enter the address and
   the sync token, and tap **Turn on and publish**.
3. In the AI app, add a custom connector with the address plus `/mcp`, and enter
   the access password when it asks.

## Tools

| Tool | What it does |
| --- | --- |
| `list_chores` | Each chore's room, current interval, last day done, due day, and whether it is overdue or snoozed today; optionally filtered by room or overdue only. Also when the app last published. |
| `chore_history` | Each completion between two days (both included, at most 400 days), with `days_since_previous` and `every_days`. |

`every_days` is the chore's interval as it is now. Older completions are not
judged as late; `days_since_previous` sits beside it instead.

## Security

- The snapshot is encrypted with a key derived from `CLEANING_SYNC_TOKEN`.
  Anyone who controls your Cloudflare account can still read it, because the
  Worker needs that token to answer.
- Changing `CLEANING_SYNC_TOKEN` makes what is stored unreadable. Turn the
  connector off and on again in Cleaning Tracker with the new token.
- Changing `MCP_ACCESS_PASSWORD` stops new connections, not existing ones.
  **Turn off and erase** in Cleaning Tracker erases the published snapshot and
  disconnects every AI app.
- Password attempts are limited to about 10 a minute per address. Request logs
  are off.

## Develop

`npm test` runs the real Worker locally, including sign-in and storage. For
`npx wrangler dev`, put both secrets in `mcp/.dev.vars`, which Git ignores.
