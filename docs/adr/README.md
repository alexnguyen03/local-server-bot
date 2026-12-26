# ADR index

- [ADR-0001](0001.md): LS as the relay between GitHub and CS
- [ADR-0002](0002.md): Telegram bot using long polling and fixed scripts
- [ADR-0003](0003.md): Flow 1: CI builds to GHCR, LS mirrors to CS with skopeo
- [ADR-0004](0004.md): Deploy via the Dockhand API with compose pulled from git
- [ADR-0005](0005.md): A 120-second auto-poll as a safety net
- [ADR-0006](0006.md): Flow 2: build on LS when GitHub Actions quota runs out
- [ADR-0007](0007.md): CS keeps 2 images, LS keeps none
- [ADR-0008](0008.md): Optional health check and rollback
- [ADR-0009](0009.md): Bot runs as a systemd service, starts with the machine (Linux or WSL2)
- [ADR-0010](0010.md): Security items deferred for now
- [ADR-0011](0011.md): Not using Jenkins yet
- [ADR-0012](0012.md): Flow 3: static sites published straight to nginx
