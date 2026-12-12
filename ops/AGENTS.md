# AGENTS.md (ops/)

The root `AGENTS.md` is upstream Supabase's and is about the monorepo. This file covers what is ours: `ops/`, `docker/`, `docs/DESIGN.md` and `docs/OPERATIONS.md`, i.e. the `oute-supabase-db` LXC on `oute-server`, one Postgres schema per app.

## Before you change anything

- Read `docs/DESIGN.md` (why) and `docs/OPERATIONS.md` (runbooks).
- `ops/*` runs on the owner's Mac and sends the **committed** `docker/` of HEAD (`git archive`): commit first. Check shell with `bash -n`.

## Production rules

The rules for every repo of the estate are in `oute-infra-ops/docs/agents/operations.md`. The ones that matter most here:

- **One numbered action at a time.** The owner runs commands; the agent cannot reach the host. Say what output to expect and what means "stop".
- **Secrets** (`.env` in the LXC, role passwords) are generated in the LXC and shown once in the owner's terminal, who stores them in Vaultwarden. Never in chat, on a command line or in a file. A leaked secret is rotated: plaintext passwords pasted in chat were rotated before.
- **Re-running `ops/provision_lxc.sh` is a production change:** say so first. It reapplies the firewall and brings compose up.
- **A hand edit in the LXC goes to this repo the same day.** On 2026-12-11 the live firewall had to be fixed by hand (Kuma was dropped) and the fix then went into the script (#13). Change the script, not `/etc/nftables.conf`.

## In-LXC firewall (`inet oute_pgdb`)

| Port | Who may reach it | Why |
|---|---|---|
| 5432, 5433, 6543 (Postgres, pooler) | The client LXCs (`PG_CLIENT_IPS`) | The apps. Closed to the host |
| 8000 (API gateway, Studio) | The clients, the host (`HOST_GW_IP`) and Uptime Kuma (`MONITOR_IP`) | The host's nginx proxies the DB console vhost; Kuma's per-LXC port monitor, generated from the catalog, goes red without its accept |

- Host Docker containers also arrive as the host's bridge address; the host's `inet oute_isolation` table drops them first. The isolation check at the end of the script proves it on every run: if it fails, stop.
- The `forward` hook sees the port **after** Docker's DNAT. A rule for a container names the container port.
- `lxc exec` eats stdin: `</dev/null` on every call that needs no input (also in `docs/OPERATIONS.md`).

## A new client app

Add its LXC address to `PG_CLIENT_IPS`, re-run the script (a production change: say so), and create its schema and role (`docs/OPERATIONS.md` §6). The app's other pieces (vhost, DNS, backup, monitors, deploy) are applied from `oute-infra-ops`; a catalog merge alone provisions nothing.
