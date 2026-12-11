# Operations

## Install, set up, start/stop

```bash
sudo lsb install   # code + dependencies only (no config, nothing running)
sudo lsb init       # generate structure.json/bot.allow/service.env/.env stubs from the samples
# ... fill in the stubs it created ...
sudo lsb start      # installs the systemd service if needed, then starts it
sudo lsb stop        # stops it
sudo lsb update      # edited config afterwards (structure.json/service.env/.env)? run init + restart in one step
```

Every one of these is safe to run again any number of times (upsert): code is always overwritten with the latest version, but config and secrets you've already filled in (`ops/structure.json`, `bot/.env`, `common.env`, `.secrets`, `service.env`) are never touched. See [../README.md](../README.md) for the full first-run flow. `lsb` isn't on PATH yet before the first `install`; use `sudo bash ops/install.sh <install|init|start|stop>` from a local checkout, or the one-liners in the README.

## Restarting itself after a crash or reboot

See [../ops/README.md](../ops/README.md): the systemd service (plain Linux or WSL2), and the conditions outside the bot's control that still matter (VPN, power, OS updates).

## Tools required on LS

```bash
apt install -y git skopeo jq python3-pip
apt install -y openjdk-21-jdk     # only needed if a service builds with jib (Quarkus/Gradle)
apt install -y docker.io          # only needed if a service builds with docker (Dockerfile), needs systemd
pip install python-telegram-bot --break-system-packages
```

(`ops/install.sh` installs `git`, `skopeo`, `jq`, `python3` automatically; the two `apt install` lines above are only needed when a service actually uses that build type.)

## Adding a new service

1. Add a block to `ops/structure.json` (see [../ops/structure.json.example](../ops/structure.json.example)).
2. Run `sudo lsb init`: it creates the folder, generates `bot.allow`, and the `service.env` stub for it.
3. Fill in that `service.env` stub (see the warning `init` prints, or [examples/](../examples)).
4. `sudo lsb update` (init again + restart in one step, if the bot's already running — `sudo lsb start` the first time) to pick up the new job, then try `/doctor_<env>` in Telegram or `deploy-bot "deploy uat <project> dry"` in a terminal.

## Letting a coworker issue commands

Have them type `/id` in the group to get their `user_id`. Add it to `ALLOWED_USER_IDS` in the bot's env, then `systemctl restart deploy-bot`. You can see who ran what from the `RECV`/`DENY` lines in `bot.log`.

## Switching a service between the two flows

- To flow local: add `BUILD_MODE=local`, `BUILD_BRANCH`, `BUILD_TYPE` (+ `BUILD_DIR` if the repo is a monorepo) to `service.env`; make sure `GH_COMPOSE_TOKEN` is set in `.secrets`.
- Back to flow GHCR: remove the `BUILD_MODE` line.
- Local image on LS: with `BUILD_TYPE=docker`, `build-local` deletes the image it just built from LS's docker daemon right after pushing it to CS (CS is the only copy). Set `LOCAL_KEEP=1` in `service.env` to keep that one build on LS as a backup instead — it deletes any older `local-build/<APP>` image first, so only the latest stays. Doesn't apply to `BUILD_TYPE=jib` (never touches LS's docker daemon) or to flow GHCR (LS never pulls or builds an image at all, only mirrors registry-to-registry).

## Troubleshooting

| Symptom | Check |
|---|---|
| Bot is silent | `systemctl status deploy-bot`; `tail -f /devops/bot/bot.log`; is LS asleep or offline |
| `NET` in bot logs | The watchdog logs Telegram connectivity failures and recoveries. If the outage exceeds 15 minutes by default, the watchdog exits so systemd restarts the bot. |
| Command sits there, never runs | Queued behind another deploy (`flock`); look for the "waiting for a turn" line |
| Build failed (code 20) | The `!!` and `|` lines in Telegram; `/devops/uat/.../build.log` |
| Jib `RegistryCredentialsNotSentException` | The `sendCredentialsOverHttp` flag must be present in `build-local` (both the `-D` and `JAVA_TOOL_OPTIONS` forms) |
| Code 22 | This commit just failed to build; fix the code and push, or force a retry with `/redeploy_<x>_uat` |
| Code 21 | A required tool is missing (git, skopeo, JDK 21, docker) |
| Stack stuck `created`, no container | A required stack variable is missing in Dockhand, or the compose file has `pull_policy: never` |
| "OK" but nothing's running | `HEALTH_URL` is empty; check directly in Dockhand |
| Old containers remain after a deploy | A successful deploy removes stopped (`exited`/`dead`) containers labelled for that stack; check `deploy.log` for a Dockhand cleanup warning |
| Restoring a previous build | `/auto_off`, `deploy uat <x> sha-xxxxxxx` (the tag must be one of the 2 builds still on CS), then `/auto_on` |
| CS registry disk full | Enable `REGISTRY_STORAGE_DELETE_ENABLED=true`, run `registry garbage-collect` |

Container cleanup runs only after the new stack passes its health/running check. It uses the Compose project label to scope removal to that stack, and leaves running containers and other stacks untouched. This is separate from `HOST_PRUNE`, which is an optional prune of unused images on the host.

## When LS is off

Containers on CS keep running. Manual restore: open Dockhand (`DOCKHAND_URL` in `common.env`), set the stack's image tag back to the previous build (still on CS), and redeploy. New builds can't be deployed until LS is back up.

## After LS reboots

The bot sends "Bot online" to the group within about a minute. If it doesn't show up, check `systemctl status deploy-bot`. If LS is WSL2, also check the Scheduled Task that starts WSL (see [../ops/README.md](../ops/README.md)).
