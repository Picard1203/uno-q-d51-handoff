# uno-q-d51-handoff

Research pack for D51 (Ethernet dies without USB-C on Arduino UNO Q + Ethernet Shield 2), made to carry into an offline network.

**Start here:** `D51_HANDOFF_COMPLETE.md` (full findings, fixes, tests, migration facts, open questions).

## Rebuild (once, after download)

```bash
bash tools/rebuild.sh            # Linux / macOS / Git Bash  -> ./D51_bundle
```
```powershell
powershell -ExecutionPolicy Bypass -File tools\rebuild.ps1   # Windows -> .\D51_bundle
```

It joins split files, checks `SHA256SUMS`, clones every bundle into `D51_bundle/repos/`, and unpacks the big repos into `D51_bundle/big/`. Needs git and tar. About 2 GB download, about 3 GB more after rebuild.

Manual, one repo: `cat bundles/NAME.bundle.part-* > NAME.bundle && git clone NAME.bundle NAME` (no `part-` files → just `git clone bundles/NAME.bundle NAME`).

## Layout

| Path | Content |
|---|---|
| `D51_HANDOFF_COMPLETE.md` | The handoff document |
| `bundles/` | Git bundles = full repos with all branches, tags, history. Files > 95 MB split into `.part-aa`, `.part-ab`… |
| `bundles/servo_mvp_github_full-history.bundle` | servo_mvp as on GitHub (139 commits, main, dev, docs, 13 feature branches) |
| `big/` | Tars (split) of shallow bare repos: Arduino `linux-qcom` branch `qcom-v7.0.0-unoq` since 2026-01-01; Arduino `zephyr` branches `zephyr-arduino-v4.2.0` and `v4.4.2` since 2025-06-01 |
| `docs/` | Official docs text, all UNO Q schematic + CAD versions (old rev C, new rev D), Ethernet Shield 2 schematic, parsed netlist |
| `extracts/` | Relevant kernel/Zephyr files (quick reading) |
| `changelogs/` | Commit lists between versions |
| `vscode/` | VS Code → board adb sync scripts |
| `tools/` | `rebuild.sh`, `rebuild.ps1` |
| `SHA256SUMS` | Hashes of the whole (joined) bundle and tar files |

## Bundled repos

arduino-app-cli, arduino-router, Arduino_RouterBridge, arduino-router-bridge-py, app-bricks-py (full, incl. AI containers), app-bricks-examples, ArduinoCore-zephyr, ArduinoCore-API, Ethernet, arduino-flasher-cli, arduino-uno-q-usb-fix, vscode-arduino-app-cli, servo_mvp (GitHub history), arduino-deb-images (official UNO Q image recipes) + lucarin91 fork, qcom-deb-images, Arduino_RPClite, remoteocd, arduino-cli, arduino-app-lab, qdl (linux-msm), qdl-packing, adbd (old). Plus `extracts/armbian_uno-q` (Armbian UNO Q board files and kernel patches). All fetched 29 Nov 2026.
