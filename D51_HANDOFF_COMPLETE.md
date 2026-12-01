# D51 — Ethernet dead without USB-C on UNO Q + W5500: complete handoff

**For:** the inner Claude Code, which has the newer servo_mvp copy, no internet, and has **not** seen any earlier research pack.
**Written:** 29 Nov 2026, outside the network, from Arduino's GitHub repos (source code, git history, design files, official docs), Arduino forum threads, and bench results reported by Eyal.
**Companion bundle:** the GitHub repo `Picard1203/uno-q-d51-handoff`, carried in. Run `tools/rebuild.sh` (or `tools\rebuild.ps1`) once to unpack it into `D51_bundle/`. It holds complete git clones with full history of every Arduino component involved, the servo_mvp GitHub history, the kernel and Zephyr repos (history since 2026/2025), official docs, every published schematic/CAD version, changelogs and VS Code sync scripts. §0 explains how to use it and §13 lists what is where. Use it instead of decompiling the OS.

**Rules for using this file**
- Every claim is marked **[verified]** (read in a primary source or measured on the bench), **[inferred]** (follows from verified facts, not directly checked) or **[open]** (not known yet; a test is given).
- The GitHub servo_mvp reference is the `dev` branch at 8 Sep 2026. The inner copy is newer (SQLModel persistence and more). Apply every code change to the **inner** code, after reading it.
- One change per purpose. Do not bundle fixes.
- **You can ask Eyal to fetch more from GitHub (or other public sources) at any time:** another repo, another tag/version, a specific file, an issue thread or a git log. Write the request as exact repo + tag/commit + path, and say what question it answers, so it can be fetched outside and carried in. Prefer that over decompiling binaries on the board.

---

## STATUS AT HANDOFF — read first (29 Nov 2026, evening)

**What changed after most of this file was written:**
- **Eyal has already flashed the new OS on the board** (29 Nov 2026), from an image downloaded outside. The "Our board before 29 Nov 2026" columns in §0 and §9.1 now describe the **old** state. Confirm what the board runs now before anything else (step 1 below).
- Not yet known: exact image build (expected 20261109-806), whether "preserve user partition" was used, whether the app's container images survived, whether App Lab desktop on the PC was updated to 0.11/0.12, and whether all boards or one were flashed.
- Not yet done: the 5V pin measurement on VIN only (Q1), the U1 device-mode test (Q2), the relay fix (§9.3).

**First steps on the new OS, in this order:**
1. **Record versions (Q4):** `cat /etc/os-release`, `dpkg -l | grep -E "arduino|zephyr|android"`, `arduino-app-cli version`, `arduino-cli core list`. Compare with §9.1. Then `git checkout` the matching tags in `repos/`.
2. **Containers (Q3/Q10) — the biggest migration risk.** `docker images`; `arduino-app-cli app list`. On the new OS, container images and models are downloaded at install or first start, which needs internet (§9.5). If the app's images are missing, the app cannot install or start inside. Then ask Eyal to bring them in: on a machine with Docker and internet outside, `docker pull` the exact image names/tags the app needs (read them from the app's brick config and `repos/app-bricks-py` at the matching `bricks/<version>` tag), `docker save -o images.tar …`, carry in, `docker load -i images.tar`, then `arduino-app-cli app install … --no-prepare` / `app start … --no-prepare`. Also check `Docker Root Dir` (`docker info`).
3. **Relay fix before running the app (§9.3, Q7):** on the new Python Bridge, `call()` inside a `provide` handler raises `RuntimeError`. servo_mvp's relay calls `net_shutdown` from `_on_open`/`_on_rx` → `_drop(tell_mcu=True)`. Move that call to a worker thread. Check the inner code for any other nested call.
4. **Sketch compile on core 1.1.0 (Q5, Q6):** Ethernet 2.0.2 `IPAddress` patch still needed? SpiRemap still applied after every `SPI.begin()` (§9.4)? Serial buffers are now 1024 (§9.2).
5. **App Lab ↔ board:** App Lab 0.11+ needs app-cli 0.14 on the board (§9.5 item 4). If the PC still has App Lab 0.10, ask Eyal to carry in the 0.12 Windows installer. adb on the PC: §11.1 (App Lab ships adb r32.0.0; do not run two adb versions at once).
6. **Then the D51 work:** Q1 measurement (§3.1), U1 test (§4, now including `systemctl restart adbd` after switching to device), fix C (§5), unattended recovery (§8), acceptance test (§10).

**Things deliberately not in the bundle (ask Eyal if needed):** Google platform-tools (license; link in §11.1), the OS image and flasher-cli binary (already used outside), App Lab installer, container images (step 2), the full `docs-content` repo (multi-GB, mostly images; the text is in `docs/`), kernel history before 2026-01-01 and Zephyr history before 2025-06-01.

**A step-by-step migration plan was not written.** The facts for it are §9 (what helps, what breaks, flashing facts, nine failure points). Since the OS is already flashed, use §9.5's failure points as a checklist against the board's current state instead.

## 0. How to use the bundle offline

**Unpack first (once).** The carried-in repo stores each git repo as a git bundle (`bundles/*.bundle`, one file = whole repo with all branches, tags and history). Files over 95 MB are split into `*.part-aa`, `*.part-ab`… because GitHub refuses files over 100 MB. From the repo root:
- Linux/macOS/Git Bash: `bash tools/rebuild.sh` (optional arg: target dir, default `./D51_bundle`).
- Windows PowerShell: `powershell -ExecutionPolicy Bypass -File tools\rebuild.ps1`.
- The script joins the parts, checks every file against `SHA256SUMS`, runs `git clone <bundle> D51_bundle/repos/<name>` for each bundle, unpacks the kernel/Zephyr tars into `D51_bundle/big/`, and copies `docs/ extracts/ changelogs/ vscode/` next to them. Manual equivalent for one repo: `cat bundles/X.bundle.part-* > X.bundle && git clone X.bundle X`.
- After that, every path in this file (`repos/…`, `extracts/…`, `docs/…`) is relative to `D51_bundle/`.

**servo_mvp history (the GitHub copy from before the move inside).** `bundles/servo_mvp_github_full-history.bundle` → `repos/servo_mvp_github`: 139 commits, branches `main`, `dev`, `docs`, 13 `feature/*` branches and `refs/pull/1`. `git clone` only creates local `main`; see the others with `git branch -r`, check one out with `git checkout -b dev origin/dev`. To continue history inside with the newer inner code: clone the bundle, `git checkout -b inner origin/dev`, copy the inner tree over it (keep `.git`), `git add -A && git commit -m "inner state <date>"`. Now `git diff origin/dev inner` shows everything changed inside since 8 Sep 2026.

**Big repos.** `big/linux-qcom_qcom-v7.0.0-unoq_since-2026-01-01.git` (Arduino's kernel, branch `qcom-v7.0.0-unoq`, 12,091 commits since 1 Jan 2026, full tree) and `big/arduino-zephyr_zephyr-arduino-v4.2.0_since-2025-06-01.git` / `…v4.4.2…` (Arduino's Zephyr fork, the two branches the MCU cores use, history since 1 Jun 2025, full tree). These are bare **shallow** repos: `git -C big/<x>.git log`, `git -C big/<x>.git show HEAD:path/file`, `git -C big/<x>.git grep <pattern> HEAD`, or `git clone big/<x>.git work` for a checkout. History before the cut date is absent (full histories are multi-GB). Use these when `extracts/` lacks a file.

- `repos/` holds **complete clones with full git history**. `git tag`, `git log`, `git diff <old>..<new>` and `git checkout <tag>` all work offline. `app-bricks-py` is a full mirror including the AI container and model files.
- **Pick the version that matches the board.** Run on the board: `dpkg -l | grep -E "arduino|zephyr"`, `arduino-app-cli version`, `arduino-cli core list`. Then `git checkout` the matching tag.

| Repo (`repos/…`) | Our board before 29 Nov 2026 (image 20260528-558), likely | Newest image 20261109-806, likely | Newest overall |
|---|---|---|---|
| `arduino-app-cli` | `v0.11.0` | `v0.14.1` | `v0.15.0-rc.1` (unreleased; main has pre_stop hooks on stop #837, wait-for-stopped #803; **still no default-app retry**) |
| `arduino-router` | `v0.9.0` | `v0.11.0` | `v0.11.0` |
| `ArduinoCore-zephyr` (MCU core) | `0.55.2` | `1.1.0` | `1.1.0` |
| `Arduino_RouterBridge` (MCU lib) | `0.4.2` | `0.4.4` | `0.4.4` |
| `app-bricks-py` (Python Bridge wrapper, container base) | commit before `f4d5495` (8 Sep 2026) | `bricks/0.13.2` | `bricks/0.14.0rc3` |
| `arduino-router-bridge-py` (standalone Python Bridge) | not used | `v0.5.x` | `v0.5.2` |
| `arduino-flasher-cli` | — | — | `v0.5.5-rc.2` (stable `v0.5.4`) |
| `Ethernet` | `2.0.2` (patched by us) | `2.0.2` | `2.0.2` (no release since Mar 2023) |
| `ArduinoCore-API` | — | — | `1.5.2` (IPAddress class; check which version the core extracts) |
| `app-bricks-examples` | — | — | `0.14.0rc3` (example apps, app.yaml patterns) |
| `arduino-uno-q-usb-fix` (Psalmustrack) | — | — | `v1.0.0` (third-party host-mode service) |
| `vscode-arduino-app-cli` (linucs) | — | — | `v0.1.2` (third-party VS Code wrapper for arduino-app-cli) |
| `arduino-deb-images` | image build at its date (match by date) | — | `main` 2 Nov 2026 (debos recipes, overlays, adbd gadget, openocd reset scripts) |
| `arduino-deb-images_lucarin91-fork` | — | — | older fork (to Dec 2025), branch with the adbd-restart patch |
| `qcom-deb-images_qualcomm-linux` | — | — | upstream Qualcomm debos recipes the Arduino ones fork from |
| `Arduino_RPClite` (MCU msgpack-RPC, dependency of RouterBridge) | per RouterBridge `library.properties` | — | newest tag |
| `remoteocd` (MCU flashing wrapper over OpenOCD: local/adb/ssh) | — | — | newest tag |
| `arduino-cli` (sketch compile/upload, used by app-cli; pinned in app-cli `go.mod`) | see app-cli `go.mod` at its tag | — | — |
| `arduino-app-lab` (desktop App Lab source) | `0.10.0` | — | `0.11.0` |
| `qdl_linux-msm`, `qdl-packing` (EDL flashing tool used by flasher-cli) | — | — | — |
| `adbd` (arduino/adbd, 2017, older boards, **not** what UNO Q runs; UNO Q uses Debian `android-platform-tools` adbd, see `arduino-deb-images`) | — | — | — |

The "likely" column is by release date. **Confirm on the board before relying on it.**

- `extracts/armbian_uno-q/`: every UNO Q (qrb2210) file from `armbian/build` (board config, kernel config, 59 kernel patches incl. Qualcomm USB/ANX7625 ones); `SOURCE.txt` has the commit.
- `extracts/` holds the relevant parts of the kernel and Zephyr repos (quick to read; the full trees are in `big/`):
  - Arduino's Zephyr fork at `zephyr-arduino-v4.2.0` (our core) and `v4.4.2` (core 1.1.0): UNO Q board files, STM32U5 dts, UART/SPI/IWDG drivers, W5500 driver;
  - Arduino's kernel `linux-qcom` branch `qcom-v7.0.0-unoq`: UNO Q / QCM2290 device trees, pm4125, DWC3, Type-C core + UCSI + qcom TCPM, USB roles, ANX7625, gadget f_fs/u_serial/acm/ncm/rndis, qcom usb vbus regulator, qcom power supply drivers, plus the git log of those paths.
- `docs/docs-content/` holds the official docs repo sections as text (UNO Q board docs and tutorials, all App Lab docs, Ethernet Shield 2). `docs/uno-q_downloads_history/` holds **every published version** of the UNO Q schematic and CAD set: OLD rev C and NEW rev D.
- `changelogs/`: commit lists between our versions and the newest, per component.
- `vscode/`: sync scripts (§11).
- **Appendix A** (end of this file): verbatim excerpts of the key source lines, generated by script from the bundle.

**Need something that is not here?** Ask Eyal. Give the exact repo, tag or commit, and path, and say what question it answers. He fetches it outside and carries it in. Typical asks: another tag of a repo, a file from the full kernel or Zephyr tree, a GitHub issue or PR thread, a forum thread, a datasheet PDF.

---

## 1. Setup

- **Board:** Arduino UNO Q (ABX00162), PCB marking `48DMVQAD1.SGCJV 2025/08/14`, with `2536` printed next to it **[verified, photo]**. All boards on hand come from the same purchase batch **[stated by Eyal]**.
- **Shield:** Arduino Ethernet Shield 2 (A000024, W5500), stacked on the headers. It takes SPI from the ICSP header (JSPI: PD1 SCK, PC2 MISO, PC3 MOSI) **[verified, schematic + sketch]**.
- **Power:** 12V supply into the Waveshare Bus Servo Adapter (A). The adapter's DC terminal feeds the UNO Q's VIN/GND.
- **OS image on the board:** `arduino-unoq-debian-image-20260528-558` (28 May 2026). App Lab desktop 0.10.
- **App:** `user:servo_mvp`, a Docker container (FastAPI + Python relay), with the sketch uploaded by arduino-app-cli at every app start.
- **Network design (ADR-0001):** operators reach the FastAPI UI only through the W5500 shield. The MCU relay forwards TCP over the Bridge to Linux `127.0.0.1:8000`. Linux itself has no Ethernet. Production boards have their Wi-Fi chip removed.
- **Production intent:** VIN power only, Ethernet as the only network, USB-C only for occasional `adb` debugging. Sites can be hours away, so **recovery after a power cut must need no human** (hard requirement).

---

## 2. Symptoms and bench results

| # | Situation | Result | Source |
|---|---|---|---|
| S1 | VIN + USB-C at boot | Works. Shield LEDs on, UI reachable over Ethernet and over `adb forward` | bench + probe run 29 Nov |
| S2 | Running, VIN in, **pull USB-C** | Ethernet dies within seconds. Ping 0/28 over 180s. Link-level death, not a gradual app freeze | probe run 29 Nov |
| S3 | After S2, plug USB-C back in | Still dead (240s watched) | probe run 29 Nov |
| S4 | Cold boot on VIN only, default app set | No Ethernet. **adb never enumerates, even after USB-C is plugged in** | probe run + bench |
| S5 | USB-C first, then VIN, then **pull USB-C** | Ethernet dies (same as S2) **[verified 29 Nov]** | bench |
| S6 | VIN first, VIN only onwards | adb never appears, even with USB-C later | bench |
| B1 | Pull USB-C while watching the LED matrix | **No boot animation: the board does not reboot.** Only the shield dies **[verified 29 Nov]** | bench |
| B2 | Shield LED with VIN connected throughout | **On with USB-C in, off with USB-C out** **[verified 29 Nov, photos]** | bench |

Other probe observations:
- The board clock read 2026-06-05 (no RTC backup, no NTP), so treat journal timestamps on the board as unreliable.
- NetworkManager logs `radio-control wireless-enabled:on` about every 2s (Wi-Fi chip removed). Unrelated, low priority **[inferred]**.
- `arduino-router-serial` was cycling with `socat … cannot restore terminal settings`. That service follows `/dev/ttyGS0` and is expected to cycle when USB goes away.

---

## 3. Cause 1 — the shield has no 5V without USB-C (hardware; our rev C boards likely have the old design — measurement decides)

### 3.1 Evidence chain
1. **Arduino changed the UNO Q schematic on 4 Nov 2026, exactly at the shield's 5V pins** **[verified]**.
   - Repo `github.com/arduino/docs-content`, file `content/hardware/uno/boards/uno-q/downloads/ABX00162-schematics.pdf`, commit `59d682b7` "Updating Schematics for UNO Q", 4 Nov 2026.
   - **Before** (`59d682b7^`), schematic sheet "IO": **JANALOG pin 5 ("5V") = `5V_USB_VBUS`; JSPI (ICSP) pin 2 = `5V_USB_VBUS`**. That is the same net as the USB-C connector's VBUS pins, on the connector side of Schottky D2801.
   - **After:** both are `5V_SYS` (the diode-OR of USB VBUS and the VIN buck output).
   - Both PDFs are in `docs/uno-q_downloads_history/` (OLD_revC… and NEW_revD…).
2. **Which design is our board? [inferred — NOT proven by documents; re-checked 1 Dec 2026]**
   - Arduino never names board revisions "C" or "D" in any published file. The letters come only from PCB codes: `48DMVQAD1.SG?JV`, third letter = revision (B → C → D). Our boards are printed `SGCJV 2025/08/14` (+ `2536`).
   - **Published files and what they show (all checked again 1 Dec 2026):**
     | File (docs-content) | Published | PCB code inside | Header 5V pin (JANALOG 5, JSPI 2) |
     |---|---|---|---|
     | Schematic PDF, launch version (25 pages, sheets dated 01/10/2025) | 7 Oct 2025 → 4 Nov 2026 | none | `5V_USB_VBUS` |
     | Schematic PDF, Nov 2026 version, **pages 1–24** (title `IMOLA_DVTC_WNC_BB_20250930`, sheets dated 30/09/2025) | 4 Nov 2026 | note on sheet 22 (power): "DVT use 01005 / 48DMVQAD1_SGCJV change to 0402" (resistor R2808) | `5V_SYS` |
     | Same Nov 2026 PDF, **pages 25–49** | 4 Nov 2026 | none | `5V_USB_VBUS` — this is the launch schematic again, token-for-token identical |
     | CAD zip, launch version | 7 Oct 2025 → 4 Nov 2026 | gerbers/drill `48DMVQAD1_SGB-20250729…` (rev **B**); `IMOLA_DVTC_WNC_BB_20250930.DSN` added 9 Apr 2026 (contains the same SGCJV note) | DSN is OrCAD binary, not parsed |
     | CAD zip, Nov 2026 version | 4 Nov 2026 | netlist `48DMVQAD1_SGDJV-20250922_1010.ipc` (rev **D**) | `5V_SYS` (netlist parsed) |
   - So: **rev B files and the launch schematic → `5V_USB_VBUS`; rev D netlist → `5V_SYS`. No file states which one rev C (our boards) has.** The SGCJV note only says the 5V_SYS schematic was edited after SGCJV existed; it does not say rev C already had the 5V change.
   - The file names `OLD_revC-DVTC…` / `NEW_revD-SGDJV…` in `docs/uno-q_downloads_history/` are labels I gave when downloading. "OLD" = launch version, "NEW" = Nov 2026 version. The "revC" in the old name is an assumption.
   - What points to rev C = `5V_USB_VBUS`: our symptom (shield dead without USB-C), the forum reports (item 5) from boards bought Dec 2025, and per1234's "initial batch that had a different hardware design" (item 6). What points the other way: nothing direct. **Only the measurement below decides.**
3. The **Ethernet Shield 2 takes its +5V from header pin 5 and ICSP pin 2** (shield schematic, `docs/Ethernet-Shield-2_A000024_schematic.pdf`) **[verified]**.
4. Datasheet revision log: rev 15 (26 Aug 2026) "Update 5 V power pin (5V_SYS) input option on JANALOG, JMISC, JSPI" **[verified]**.
5. Forum: "No voltage on 5V pin when powered via VIN" (madderhatter, 28 Dec 2025, 12V on VIN, 0V on the 5V pin). Also "Power supply problems" (sir_robert: "The 5V pin on JANALOG and JMISC are 5V_USB_VBUS … the 5V buck is never sent to the 5V USB net") **[verified, forum]**.
6. Arduino forum moderator per1234 on `arduino/linux-qcom` issue #2 (2 Oct 2026): "with the exception of an initial batch that had a different hardware design", and the schematic and board files need updating **[verified]**.
7. Bench results S2, S5, B1 and B2 match exactly: the board keeps running (it has VIN) while the shield loses power the moment USB VBUS goes away **[verified]**.

**[open] Decisive tests (Eyal + hardware engineer):**
- **Unpowered continuity test (safest, no power needed):** board fully unpowered, shield removed. Multimeter beep/ohms between the JANALOG "5V" header pin and a USB-C VBUS pin (connector pins A4/B4/A9/B9, or a VBUS capacitor next to the connector). About 0 Ω → header 5V is `5V_USB_VBUS` (old design). Open → new design (`5V_SYS`); confirm with continuity to the cathode side of D2801/D2803.
**[open] Decisive measurement (Eyal, planned 30 Nov):** VIN 12V only, USB-C unplugged. Multimeter on JANALOG 5V pin → GND and ICSP pin 2 → GND.
- Expected about 0V. With USB-C plugged in: about 5V.
- If it reads about 4.5–5V on VIN only, cause 1 is **wrong**. Stop and re-examine.

### 3.2 Board revision check for any board
- Read the silkscreen next to the Arduino address on the back. `…SGCJV` = old design (this problem). `…SGDJV` = new design (5V pins on `5V_SYS`). Then confirm with the meter.
- Software cannot tell revisions apart **[verified]**: App Lab's backend reads only `/sys/devices/soc0/serial_number` and the device-tree model, which is the same on all boards. Arduino support can identify the batch from that serial number.
- `2536` next to the code is probably a YYWW manufacturing date (2025 week 36). That is a common convention, not documented by Arduino **[inferred]**.

### 3.3 Power fix options (decide after the measurement)

| Option | What | Pros | Risks / notes |
|---|---|---|---|
| P1 | Small 12V→5V buck (≥1A) from the 12V rail, into the **shield's** 5V and GND. The shield's 5V header pin and ICSP pin 2 are isolated from the board (tape, cut pin, or a stacking header with those pins removed) | USB-C untouched, so debugging is unchanged. Board stays on VIN | One extra part. Isolation is required, otherwise the buck back-feeds the board's USB VBUS net and a connected PC |
| P2 | Feed regulated 5V into the board's 5V pin and power everything from 5V | Board and shield on one supply | **On rev C that pin is `5V_USB_VBUS`, the same copper as the USB-C VBUS pins.** A PC on USB-C would be tied straight to the supply. Needs a back-feed-blocking part, chosen and bench-tested. On rev D the pin is `5V_SYS` (diode-OR'd), so it is safe by design. Eyal's last resort |
| P3 | Rev D boards (`SGDJV`) | No modification | Current boards are all rev C (one batch) |

Rejected options **[history]**:
- A 3.3V wire mod: it rested on the wrong idea that the shield's 5V was live.
- Software turning on USB VBUS: Arduino staff said Q2801 is "not intended to power the USB 5V rail" in host mode.
- Powering the board through USB-C from a 12V→USB-C converter: it blocks the USB-C debug port.

---

## 4. Cause 2 — after a VIN-only boot, USB-C comes up as host, so adb and App Lab cannot see the board (software)

- **[verified, forum]** On the latest images, the board starts automatically in host mode when powered via VIN with nothing on USB-C. Another user confirmed: device mode if something is connected at startup, host mode if booted with nothing connected (`arduino-uno-q-usb-host-mode-fix-vin-power/1428592`, image 20251229-457).
- **[verified, linux-qcom #2]** `/sys/class/typec/port0/data_role` is read-only. Runtime switching works only through DWC3 debugfs: `/sys/kernel/debug/usb/4e00000.usb/mode` (`host` / `device`).
- **[verified, Arduino kernel source]** `arduino/linux-qcom` branch `qcom-v7.0.0-unoq`, `arch/arm64/boot/dts/qcom/qrb2210-arduino-imola-base.dts`:
  - The Type-C controller is the **ANX7625** (`analogix,anx7625` on I2C1), connector `power-role = "sink"`, `data-role = "dual"`. `pm4125_typec` is disabled.
  - Data role changes only on an ANX7625 DATA_ROLE interrupt (`drivers/gpu/drm/bridge/analogix/anx7625.c`, `anx7625_typec_set_status`).
  - `pm4125_vbus` ("usb_vbus" in dmesg) has no consumer and is disabled at boot.
- **[verified, rev D netlist; inferred for rev C]** The ANX7625 VBUS sense (`VBUS_DIV8`, U3001-E2) is fed from `USB_VBUS_IN`. Q2801 connects that from `5V_SYS` once the 3.8V rail is good (`LDO1_PG` → Q2802 → Q2801 gate). So the Type-C controller sees "VBUS present" whenever the board is on. A Type-C sink detects detach by VBUS loss, so attach/detach tracking on this board is unreliable by design. Consistent with S3/S4/S6.
- **Consequence:** after any VIN-first boot (every power cut on site), the USB-C port is a host. A laptop (also a host) never enumerates. **adb and App Lab over USB do not work** until the board is booted with USB-C attached. App Lab's only other path is Network Mode (mDNS + SSH), which needs a network Linux can reach. None exists here.
- **Forcing host on purpose** is also possible with a JCTL jumper (official guide `host-mode.md`, in `docs/docs-content/content/hardware/uno/boards/uno-q/tutorials/guides/host-mode/`). Not wanted here.

**[open] Fix to test (U1):**
- A boot service that forces device mode: `echo device > /sys/kernel/debug/usb/4e00000.usb/mode`. Either always at boot (production never needs host mode), or when `/sys/class/typec/port0-partner` appears.
- Bench test:
  1. VIN-only boot.
  2. The service sets `device`.
  3. Plug in the PC. Does `adb devices` show the board, and does `adb forward` to 8000 work?
  4. Repeat after unplugging and re-plugging.
- Record `/sys/class/typec/port0/*`, the debugfs `mode` file and `dmesg | grep -iE "dwc3|typec|anx|ucsi"` before and after.
- Since adb is down on a VIN boot, write those to a log file from the service and read it after a USB-first boot.

**[verified, official image recipes `repos/arduino-deb-images`, file `overlay-debs/android-platform-tools/android-platform-tools_34.0.5-12arduino1.debdiff`] Who sets up the USB device side:**
- `adbd.service` (from the Debian `android-platform-tools` package, patched by Arduino) runs `adbd`, then `ExecStartPost=…/adbd-usb-gadget activate` (writes the UDC name to configfs `…/UDC`, which binds the gadget to DWC3), and `ExecStopPost=…/adbd-usb-gadget reset`. Arduino added `Restart=always`, `RestartSec=1`.
- `adbd-usb-gadget` builds one configfs gadget: VID `0x2341`, PID `0x0078` ("UNO Q - <hostname>"), functions `ffs.adb` (adb) **and `acm.GS0`**. So **`/dev/ttyGS0` (the USB serial the router monitor uses, §6) exists only as part of this adb gadget.**
- Arduino patch `adbd-restart-usb.patch`: on any USB transport error adbd calls `exit(1)`, and systemd restarts it (re-creating and re-binding the gadget).
- **Consequence for U1:** switching DWC3 to `device` is not enough by itself if the gadget was bound while DWC3 was host. After `echo device > …/mode`, run `systemctl restart adbd` (re-runs `activate`), then check `cat /sys/kernel/config/usb_gadget/*/UDC` is not empty. **[inferred]** Order in the boot service: set `device` → restart adbd → log `UDC`, `data_role`, `dmesg`.
- The `lucarin91/patch-adbd-usb-restart` branch in `repos/arduino-deb-images_lucarin91-fork` holds the original commit of that patch (Dec 2025).

**[verified, Armbian `extracts/armbian_uno-q/`] Related kernel patch, not in Arduino's kernel:** `0025-DONOTUPSTREAM-anx7625-Support-USB-if-no-display.patch` (Loic Poulain, Qualcomm, Jul 2025) keeps ANX7625 USB-C role handling working when no DP/eDP is used. Arduino's `qcom-v7.0.0-unoq` has its own Type-C commits instead (`275fdddcf` minimal Type-C support, `32e6bf69d` don't crash if Type-C port is not used, `d1218222c` PD disable detection). Read both if U1 fails; they show how the ANX7625 decides the role.

---

## 5. Cause 3 — the W5500 is never re-initialized after it loses power or is reset (our sketch)

- **[verified, GitHub dev]** `App::Begin()` calls `NetworkRelay::Begin()` once. If `Ethernet.hardwareStatus() == EthernetNoHardware`, it logs `mcu.relay.not_ready` and returns false. Nothing ever retries.
- A W5500 that loses power (S2) or is reset comes back **blank**: no MAC, IP or sockets. That explains S3: re-plugging USB-C restores power, but nothing configures the chip again.
- **[verified, shield schematic]** The W5500 reset comes from a CAT811 whose `/MR` is tied to the header RESET pin and ICSP pin 5. On the UNO Q both are `MCU_NRST`, driven by Linux through level shifter U1101 (input `MCU_NRST_1P8V`, SoC pin AH2). **Every MCU reset also resets the W5500.**
- **[verified, arduino-router source]** The router unit `10-imola.conf` (v0.9.0 and v0.11.0) has `ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 38=0` then `38=1`, so **every stop/restart of `arduino-router` pulses the MCU reset**, and with it the W5500. arduino-app-cli uses the same line (`gpiochip1` line 38, `internal/platform/platform.go`) for `Micro.Reset()` on app stop/start.

**Fix C:**
- In `Tick()`, while not ready, retry `NetworkRelay::Begin()` about every 1s.
- Every 1–2s, check `hardwareStatus()` and whether the chip still holds its configuration (for example read back the MAC or IP registers). If the chip vanished or came back blank, close all slots through the existing close path and re-init.
- **Every re-init must re-apply `SpiRemap::ApplyJspiMapping()` after `SPI.begin()` / `Ethernet.init()`.** `SPI.begin()` re-applies the default D11–D13 pins, in both the old and new core (§9.4).
- Keep the RELAY_NOTES rules: `accept()` not `available()`, detect disconnects before accepting, yield every loop.
- Run `tools/verify.py` and add native tests for the retry/backoff logic.
- **Verification:** remove and restore the shield's 5V (or restart `arduino-router`) while running. The link must come back by itself within a few seconds.

---

## 6. Secondary software issues (real, independent of the power problem)

### 6.1 USB monitor proxy can freeze the whole MCU↔Linux link — arduino-router issue #77 [verified]
1. `arduino-router-serial.service` runs `socat file:/dev/ttyGS0,raw,echo=0,b9600,crtscts=0 tcp:127.0.0.1:7500`. That is the **9600 baud you see**; it is the USB-C debug monitor, not the MCU link. socat is a Monitor client of the router.
2. In the sketch, `Serial` **is** `Monitor` (Arduino_RouterBridge `routerbridge_provides_serial.h`). Every `Serial.print` becomes a `mon/write` to the router.
3. Router `internal/monitorapi/monitor-api.go` `write()`: with exactly one monitor client there is **no write deadline** (`SetWriteDeadline(time.Time{})`). It blocks until the client reads. This is unchanged in v0.11.0.
4. Router `msgpackrpc/connection.go` handles MCU requests inline, so a blocked `mon/write` stops all reading from the MCU.
5. With no host reading `/dev/ttyGS0`, socat stops reading TCP. Once the buffers fill (issue #77 measured 113457 B on the socat side, with the router Send-Q growing about 55 KB/min at one line per second), everything freezes.

Fixes:
- **A1:** `sudo systemctl disable --now arduino-router-serial.service` in production. Start it only for a monitor session, and stop it before unplugging.
- **A2:** no `Serial`/`Monitor` output from the production sketch. Route the banner and diagnostics through DiagLog → Bridge, and drop the `while (!Serial …)` wait (each `!Serial` is a `mon/connected` RPC).
- Recheck after OS updates (an update can re-enable the unit).

### 6.2 Default app start at boot is one-shot and can wait on the network [verified]
- `arduino-app-cli.service` (v0.11.0 and v0.14.1): `After=` and `Wants=network-online.target docker.service arduino-router.service`, `Restart=always`.
- `cmd/arduino-app-cli/daemon/daemon.go`: it stops all Arduino containers, then calls `StartDefaultApp` **once**, in a goroutine. On failure it only logs `Failed to start default app`. **Unchanged in v0.14.1.**
- Upstream issue arduino-app-cli **#762**: default app not retried after a failed first start, and the start output is discarded. Related: #673 "Run at startup does not work".
- The default app path is stored in `<DataDir>/default.app` (`/var/lib/arduino-app-cli/default.app`, verified on our board by the probe).

Fixes:
- **B1:** an external retry unit, running as user `arduino` (uid 1000, docker group). It checks `arduino-app-cli app ps` (v0.14) or `app list` (v0.11), and runs `arduino-app-cli app start user:servo_mvp` with backoff (10s → max 2 min), forever. It logs full output to `/home/arduino/autostart.log`. This also covers crashes later on.
- **B2:** a drop-in that removes the `network-online.target` wait, only if the boot log shows that stall. Recheck after OS updates.

### 6.3 MCU startup modes and sketch persistence [verified, ArduinoCore-zephyr]
- `boards.txt` lines 594–598 `wait_linux_boot`:
  - `yes` = Wait for Linux (default);
  - `app` = Wait for App (the MCU waits for arduino-app-cli's signal; **if the app start fails, the sketch never runs**);
  - `no` = Immediate.
- The loader (`loader/main.c` ~246–285) waits on `mpu_booted` (MCU PG13).
- If `FORCED_USB_BOOT status` (MCU PG15, the Qualcomm forced-USB-boot strap, also on JCTL) reads low, the loader plays the USB animation **forever** and never starts the sketch. That pin is unrelated to the USB-C cable, but make sure nothing ties it low.
- arduino-app-cli uploads the sketch at app start. Legacy mode is flash-to-RAM, so the sketch is gone at power-off.
- **App Releases** (§9.2) ship the compiled sketch inside the package.

---

## 7. What earlier research got wrong (so it is not repeated)
- **"Not a power problem, the 5V pin is 5V_SYS."** Wrong for our board. That came from the **new** (rev D) netlist/datasheet. See §3.
- **"Shield LEDs prove nothing about power."** They are W5500 link LEDs, true. But B2 together with S2/S5/B1 now points to power anyway.
- **3.3V wire mod**, **software VBUS enable**, **SSH over the relay** (rejected: about 10 KB/s link, too slow): dropped.
- **Upgrade will not change the USB role or the shield power.** Arduino's kernel branch has no commits touching USB, Type-C, ANX7625, PMIC or the UNO Q device tree since 14 Apr 2026 **[verified from git log]**. Shield power is hardware.

---

## 8. Requirement: unattended recovery after a power cut (design)

| Layer | Recovery mechanism |
|---|---|
| Shield power | P1 (or P2 / rev D) so the shield is powered from 12V |
| W5500 | Fix C (re-init whenever blank or missing, with SpiRemap) |
| MCU sketch | Present at every power-up: App Release, or persistent flash; Wait for Linux, not Wait for App. Hardware watchdog (STM32 IWDG through Zephyr `watchdog` API), fed only from `loop()` after a good relay poll |
| Python app | B1 retry/restart unit; health check on `/api/health` with restart after N failures |
| Router/monitor | A1/A2 |
| Linux | systemd `RuntimeWatchdogSec=` if `/dev/watchdog*` exists |
| Data | SQLite WAL + `synchronous=FULL` for settings/positions, `PRAGMA quick_check` at startup, keep a last-good copy of settings |
| Debug access after a VIN boot | U1 (force device mode) |

**Acceptance test before any site:**
- 30 cold power cuts on VIN only, at random moments (mid-boot, idle, servo moving, during a save). After each one, the UI is reachable within a measured time limit and the data is intact.
- Kill tests: `kill -9` the Python app; `systemctl restart arduino-router` (this resets the MCU and the W5500, so it exercises fix C); a hung sketch (debug build).
- Ethernet cable pull and reinsert.
- USB-C plug and unplug 10× while running: no effect.

---

## 9. OS and App Lab migration — what changes (facts for the plan)

### 9.1 Versions

| Item | Our board before 29 Nov 2026 (image 20260528-558) | Newest (image **20261109-806**, 9 Nov 2026) |
|---|---|---|
| arduino-app-cli | likely v0.11.0 (20 May) | v0.14.1 (5 Nov) |
| arduino-router | likely v0.9.0 (7 May) | v0.11.0 (8 Sep) |
| ArduinoCore-zephyr (MCU core) | likely 0.55.2 (26 May) | 1.1.0 (29 Oct); stable 1.0.0 on 2 Sep. Zephyr base `zephyr-arduino-v4.2.0` → `v4.4.2` |
| Arduino_RouterBridge (MCU lib) | 0.4.2 | 0.4.4 |
| Python Bridge | in-tree `app_utils/bridge.py` | standalone `arduino-router-bridge` (bricks package switched 8 Sep 2026; 0.5.x) |
| App Lab desktop | 0.10 | 0.12.0 (5 Nov); 0.11.0 (22 Oct) in between |
| Kernel USB/Type-C | — | no change since 14 Apr 2026 |

The "likely" mappings are by release date. **Check on the board:**
- `dpkg -l | grep -E "arduino|zephyr"`;
- `arduino-cli core list`;
- inside the app container: `pip show arduino-router-bridge` (or check whether `arduino/app_utils/bridge.py` imports it).

No image-level changelog is published (the Arduino downloads page lists versions and SHA256 only). Everything below comes from each component's own repo.

### 9.2 Changes that help us [verified]
- **App Releases (`.ard`)** (App Lab 0.11, app-cli 0.14):
  - a read-only, per-board package with the **compiled sketch** and a frozen cache;
  - a release app starts **without the prepare/build step** (`orchestrator.go`: `prepare && !IsRelease()`);
  - board CLI: `arduino-app-cli app build <app>` / `app install <release.ard>`; App Lab: App menu → Create release, Apps → Import or install.
- **MCU serial buffers 64 → 1024 bytes** (core Kconfig `ARDUINO_API_SERIAL_BUFFER_SIZE`, commit 40abc1f, first in 0.99.0-beta/1.0.0). Used for **both RX and TX** of every hardware serial port (`cores/arduino/zephyrSerial.h`). That covers:
  - `Serial1` (usart1, D0/D1, servo at 1 Mbps);
  - the Bridge link (`lpuart1`, `arduino,router-serial` in the UNO Q overlay, 115200).

  With 64 bytes, any burst larger than 64 bytes arriving while `loop()` is busy is lost, which shows up as timeouts or corrupt messages. A Bridge message can be up to 256 bytes.
- **Python Bridge library** (`arduino-router-bridge` 0.5.x):
  - handlers run on a **dedicated dispatch thread**, so the read loop keeps reading responses while a handler runs. Before, handlers ran on the read thread, so servo `call()` replies waited behind `net_rx` / `mcu_log` work;
  - sends have a real timeout (`SO_SNDTIMEO`, 15s), where before a stalled peer blocked forever;
  - auto-reconnect, with `provide` handlers re-registered automatically;
  - `RpcError` distinguishes method-not-found;
  - `call()` raises `ConnectionError` when the link drops mid-call;
  - handler queue limit 1024: beyond it the MCU gets "Server busy".
- **MCU core 1.x:**
  - the loader blinks the error LED on a sketch crash or invalid sketch;
  - stack protection and null-pointer detection;
  - MCU halted during reset before flashing (more reliable flashing);
  - updated RouterBridge;
  - OTA library for sketch/loader over Wi-Fi/Ethernet (not evaluated).
- **arduino-app-cli 0.11 → 0.14.1:**
  - SIGTERM handled (clean stop under systemd, #598);
  - failed apps stopped before a new start (#505);
  - settings/property files written atomically and synced (#739; the `default.app` file is written separately and is **not** covered);
  - `app ps` live status (#612);
  - service ports in the exposed-ports endpoint (#608);
  - port-collision error (#591);
  - reworked app logs with the source service (#473);
  - lower memory use (#561);
  - Docker compose plugin dependency dropped (#632);
  - update flow fixes (dpkg lock, non-interactive, restart all services).
  - Full list: `changelogs/`.
- **arduino-router 0.9 → 0.11:**
  - params proxied as-is, not re-encoded (#60);
  - async wait on the serial port symlink (#61);
  - socket permissions and an `arduino-router` group (#65);
  - units moved to `/usr/lib/systemd/system` (#66);
  - `$/unregister` (#69).
- **App Lab 0.11/0.12 desktop (official release notes in `docs/docs-content/content/software/app-lab/9.release-notes/`):**
  - console tab per container;
  - cleared logs stay cleared;
  - "Run at startup" toggle shows the right state (display only);
  - lazy file loading;
  - YAML checking;
  - renaming a running app blocked;
  - faster board update / `system init`.

### 9.3 Changes that break our code — fix before migrating [verified]
- **Nested Bridge call inside a `provide` handler now raises `RuntimeError`.**
  - Source: App Lab 0.11 release notes, and `arduino-router-bridge-py` `connection.py` ("Cannot call … from a provided handler").
  - In servo_mvp (`python/app/relay/bridge_relay.py`, GitHub dev), two paths do it:
    - `_on_open` (FastAPI unreachable) → `_drop(slot, tell_mcu=True)` → `self._bridge.call("net_shutdown", slot)`;
    - `_on_rx` (`sendall` fails) → same.
  - `except Exception: pass` swallows it, so **the MCU is never told to close the slot** and the client hangs silently.
  - The normal `net_tx` path runs from the `_pump_replies` thread and is fine.
- **In the old library the same code was already broken differently.**
  - Old `bridge.py` (bundle: `app-bricks-py_app_utils_before-2026-09-08`) ran handlers on the read thread. A `call()` inside a handler waited for a reply that only that same thread could read, so it blocked for the full **10s timeout**, freezing all Bridge receiving.
  - Late replies then log **"Response for unknown msgid"**.
- **Fix:** queue the `net_shutdown` to a worker thread (or send it as a notification, if the MCU side handles `net_shutdown` as a notification). Check the inner relay and `mcu_log` handlers for any other `call()`/`provide()` made from inside a handler.
- **Bridge connects on first use and raises `AppError` if the router is not reachable within 5s.** At boot the app fails fast instead of running half-connected, so the B1 restart loop must bring it back.
- **The `@call` / `@notify` / `@provide` decorators no longer accept `address`.** Check the inner code.

### 9.4 Unchanged — our workarounds stay [verified]
- **SpiRemap is still needed.**
  - The Zephyr board file `arduino_uno_q-common.dtsi` at `zephyr-arduino-v4.4.2` has only `pinctrl-0 = <&spi2_sck_pb13 &spi2_miso_pb14 &spi2_mosi_pb15 &spi2_nss_pb9>` plus the comment `/* use <&spi2_sck_pd1 &spi2_miso_pc2 &spi2_mosi_pc3> for the ICSP connector */`. The old v4.2.0 had the ICSP pins as `pinctrl-1` ("sleep", TODO).
  - `ZephyrSPI::begin()` re-applies the default pinctrl in both 0.55.2 and 1.1.0.
  - `cores/arduino/zephyrPinctrl.cpp` changed (+79/−32), so **re-test the remap after the upgrade**.
- **Ethernet 2.0.2 IPAddress patch is probably still needed.**
  - arduino-libraries/Ethernet has had no release since 2.0.2 (21 Mar 2023). Master still has `IPAddress(0ul)` / `IPAddress(0xFFFFFFFFul)` in `EthernetClient.cpp`.
  - Compile the unpatched library once on the new image to confirm (the error appears in seconds).
  - The core's own `libraries/Ethernet` (0.1.0, Zephyr networking) exists in both core versions and has no W5500 support for UNO Q. The sketch must keep pinning the vendored Ethernet 2.0.2 (`sketch/sketch.yaml`).
- **Bridge link speed is 115200** in every router release (`--serial-baudrate 115200`, `10-imola.conf`), the Bridge library default (`DEFAULT_SERIAL_BAUD 115200`) and the official Bridge API doc. `Bridge.begin(baud)` exists, but the doc says to leave it, since the router opens `/dev/ttyHS1` at 115200. The UI already goes through this link.
- **Still not fixed in the newest versions:** #762 one-shot default app, network-online wait, #77 monitor freeze, router stop resets the MCU and W5500, USB role behaviour, shield power (hardware).

### 9.5 Flashing facts and migration failure points [verified unless marked]

**How flashing works** (official `docs/.../app-lab/2.configure/4.flash/flash.md`, `repos/arduino-flasher-cli`):
- **EDL mode:** short JCTL `GND` (upper row) and `USB_BOOT` (lower row) **before** connecting USB-C. Otherwise the tool hangs on "Waiting for EDL device". The jumper can be removed once connected; the board stays in EDL until restarted.
- **Two tools:** App Lab's built-in flasher (Settings → Operating system → Flash board) or `arduino-flasher-cli`.
- **Offline:** the CLI checks an **online manifest** for `flash unoq`. Without internet, use a local image: `arduino-flasher-cli flash <path/to/image archive or extracted dir>`. Carry in the image archive (`arduino-flasher-cli download unoq --dest-dir .` outside) and verify its SHA256 against the downloads page: 20261109-806 = `c2e5d7c889582215b329d35545e5b98acdf93491afb722bd38e17c1d87e2c083`; our 20260528-558 = `d692a12fab2b60acab3138db32c270ad29827c394553c97079b0d2a5c00dc0c8`.
- Needs **≥10 GB free** on the PC. Flashing cannot be stopped once started. It "may require a few attempts" (official doc). On Windows the CLI moved to the qcserlib driver (v0.5.5-rc.1).
- **Preserve user partition:** on UNO Q, "Preserve existing data" (App Lab, default on) or the CLI's interactive "Preserve user partition?" keeps the `userdata` partition mounted at **`/home/arduino`**. Everything else is replaced.

**What survives and what does not** (with preserve on):
- **Survives:** `/home/arduino`. That includes `ArduinoApps/servo_mvp`, the wheelhouse if kept there, adb keys if under home, and our logs.
- **Lost (root filesystem):**
  - `/etc` (our systemd units and drop-ins: A1 mask, B1, B2, U1, watchdog config);
  - `/var/lib/arduino-app-cli` (**`default.app`**, **installed releases** under `releases/`);
  - **[open]** `/var/lib/docker`, i.e. the app's container images. Check with `docker info | grep "Docker Root Dir"`. If it is on the root filesystem, save the images before flashing (`docker images`, then `docker save -o images.tar <image:tag> …`) and `docker load -i images.tar` after. Without them the app cannot start offline.
- Without preserve: everything is lost.

**App Releases (`.ard`) offline** (official `manage-apps.md`, `apps-lab-cli.md`):
- Needs arduino-app-cli **0.14+ on the board** (older boards answer `404` / `HTTP 405`).
- A release freezes the Python environment and the Brick container config. **Container images and catalog models are only listed, not included.** They are downloaded at install ("Install app dependencies") or at first run, which needs internet. Offline: install with `arduino-app-cli app install <file>.ard --no-prepare --yes` and make sure the images are already present (`docker load`). `app start --no-prepare` starts only if containers and models are already on the board, and fails otherwise.
- Installed releases live at `/var/lib/arduino-app-cli/releases/<name>` with app id **`release:<name>`**. The B1 retry unit and `properties set default` must use that id, not `user:servo_mvp`.
- Read-only: only secret Brick variables can change. A Custom Brick with `build:` in `brick_compose.yaml` cannot be released. A release targets one board type. An `.ard` can run any command as root (official warning).
- Build: App Lab App menu → Create release, or on the board `arduino-app-cli app build user:servo_mvp --release-label 1.0 -o servo_mvp-1.0.ard` (`--include-data` adds `data/`).

**Failure points to plan for:**
1. Missing container images offline after flashing (above).
2. Lost root filesystem config (A1, B1, B2, U1, watchdog). Keep them as files in the repo, plus an idempotent install script.
3. `default.app` and installed releases lost. Re-install and re-set the default.
4. App Lab 0.11+/0.12 needs app-cli 0.14 on the board. Update App Lab and the image together. App Lab self-updates only online, so carry in the installer.
5. Python environment change: new bricks/Bridge library (§9.3 break) and possibly a different Python version in the base container (`repos/app-bricks-py/containers/base`). Check wheel compatibility of the wheelhouse.
6. MCU core 1.1.0: re-test SpiRemap, the Ethernet patch, timing, and the serial buffer change.
7. adb authorization: if adb keys were on the root filesystem, re-authorize.
8. **Rollback:** keep the 20260528-558 image archive and checksum. Flash it back with preserve on.
9. Board clock wrong after flashing (no RTC). TLS/apt are not used offline, but log timestamps will be wrong until SNTP/NTP.

**Board CLI quick reference (app-cli 0.14, official `commands.md`):**
- `app list [--examples|--releases|--all]` (catalog), `app ps [--all]` (live status);
- `app start|stop|restart <id>`, `app logs <id>`, `app details <id>`, `app ports <id>`;
- `app build <id> [--release-label X] [-o f.ard] [--target unoq] [--include-data]`, `app install <f.ard> [--yes] [--no-prepare]`;
- `app export <id>`, `app import <zip>`;
- `properties get default`, `properties set default <id>`;
- `system update|cleanup|check|init|network-mode <enable|disable|status>`;
- `brick list|details`, `app brick config`, `model list|install|delete`;
- `version`, `config get`. Global `--format json` for scripts.
- App id prefixes: `user:<name>` (`/home/arduino/ArduinoApps/<name>`), `examples:<path>`, `release:<name>` (`/var/lib/arduino-app-cli/releases/<name>`).

---

## 10. Test procedures (in order)

1. **Measurement** (§3.1): decides cause 1.
2. **Bench power fix**: feed the shield's 5V from a bench 5V supply (shield 5V pin and ICSP pin 2 isolated from the board), VIN only. Ping must work and must survive USB-C plug/unplug.
3. **U1**: force device mode after a VIN boot, then try adb (§4).
4. **Fix C**: pull and restore the shield's 5V, and `systemctl restart arduino-router`, while running. The link must self-recover.
5. **A1 check**: VIN + USB-C, app running, `sudo systemctl stop arduino-router-serial`, run the app with Serial output for minutes with USB unplugged. No freeze.
6. **Boot probe for B1/B2**: a oneshot unit that logs `systemctl is-active arduino-app-cli arduino-router docker`, `arduino-app-cli app ps`, `gpioinfo gpiochip1 | grep -w 38` (read-only: never `gpioget`/`gpioset` that line) and `journalctl -b -u arduino-app-cli` every 10s for 10 min to `/home/arduino/vin_probe.log`. Read it after a USB-first boot.
7. **Acceptance soak** (§8).

---

## 11. Development workflow without Wi-Fi: VS Code → board over adb

App Lab's file transfer is plain adb **[verified, arduino-app-cli `pkg/board/remote/adb/adb_windows.go`]**:

| Operation | Command App Lab runs |
|---|---|
| Read | `adb shell base64 <file>` (on Linux/Mac: `cat`) |
| Write | `adb shell test -e <f> \|\| install -o arduino -g arduino -m 0644 /dev/null <f>`, then `adb shell "base64 -d > <f>"` with the data on stdin |
| Make a folder | `adb shell install -o arduino -g arduino -m 755 -d <dir>` |
| Bulk | `adb push` + `chmod -R u+wr` |
| Daemon | `adb forward` to port 8080 |

Creating files with `install -o arduino` is what avoids the SSHFS permission problems.

The bundle's `vscode/` folder has `uno-sync.ps1` (same commands, sync one file or all, verify by size, optional restart), `tasks.json` and keybindings. **Untested**: written without a Windows PC or a board. Test steps are in `vscode/README.md`. App Lab itself edits the files on the board, so git on the PC can drift. The sync script keeps the PC as the source of truth.

### 11.1 adb on the PC: version, updating, and the App Lab clash

- **[verified, `repos/arduino-app-lab` `standalone-apps/app-lab-desktop/internal/board/download_resources.sh`]** App Lab desktop bundles its **own adb, `r32.0.0`** (platform-tools from 2021). It takes the newest `adb` tool from Arduino's package index, which is r32.0.0 for every OS; on Windows the file is `adb_r32.0.0-windows.zip` in the App Lab resources.
- **[verified, `repos/ArduinoCore-zephyr` `platform.txt`]** Sketch upload from Arduino tools also uses an `adb` tool: `remoteocd upload --adb-path "{runtime.tools.adb.path}/adb" …`.
- **The clash [verified adb behaviour; not yet seen on our PC]:** only one adb server runs per PC (TCP port 5037). When an adb client of a different version connects, it prints `adb server version (X) doesn't match this client (Y); killing...`, kills the running server and starts its own. Whatever was connected through the old server (App Lab's board link, an `adb forward`, a running `adb logcat`/`shell`) drops. Symptom: App Lab loses the board every time a VS Code task runs, or the other way round.
- **Pick one of two setups (do not mix):**
  1. **Use App Lab's adb everywhere.** Find it: with App Lab running and connected, run in PowerShell `Get-Process adb | Select-Object Path`. Pass that path to the script: `uno-sync.ps1 -Adb "<that path>"`, and put the same path in the `"command"` of the adb tasks in `tasks.json` (they call plain `adb` from PATH). No clash, but you stay on r32.0.0.
  2. **Use the newest platform-tools, with App Lab closed while syncing.** Unzip it to a fixed folder (example `C:\tools\platform-tools`), put that folder first in PATH, run `adb kill-server` once, then `adb version` to confirm. Opening App Lab later restarts its own server; run `adb kill-server` before going back to the scripts.
- `uno-sync.ps1` prints which adb and version it uses, and **warns if another adb.exe is running** (checks `Get-Process adb` paths). It has an `-Adb <path>` option.
- **Updating adb inside (no internet):**
  - Eyal downloads Google's fixed link outside: `https://dl.google.com/android/repository/platform-tools-latest-windows.zip` (always the newest; newest listed on 29 Nov 2026: 37.0.2, canary, November 2026). It is not in the handoff repo because Google's SDK license does not allow redistributing it.
  - Inside: close App Lab, `adb kill-server`, replace the whole `platform-tools` folder (not only `adb.exe`: it needs `AdbWinApi.dll` and `AdbWinUsbApi.dll` next to it), then `adb version` and `adb devices`.
  - New adb works with old devices (backward compatible). The board side (adbd from Debian `android-platform-tools` 34.0.5, §4) does not need to match the PC version.
- **USB driver:** platform-tools does not include a Windows USB driver. If Device Manager shows the board without a driver, that is separate from the adb version.

---

## 12. Quick facts reference [verified unless marked]

| Item | Value | Source |
|---|---|---|
| Header 5V pin / ICSP pin 2, rev C | `5V_USB_VBUS` | old schematic |
| Header 5V pin / ICSP pin 2, rev D | `5V_SYS` | new schematic + netlist |
| Header RESET / ICSP pin 5 | `MCU_NRST` (Linux-controlled through U1101) | netlist |
| VIN path | DC_IN → D2802 (SX34) → LMR51440 buck (5.0V, FB 100k/19.1k) → D2803 (SX34) → `5V_SYS` | schematic p.22 |
| USB path | JUSB1 VBUS → D2801 (SX34) → `5V_SYS` | schematic p.22 |
| MCU reset GPIO | `gpiochip1` line 38 | app-cli `platform.go`, router `10-imola.conf` |
| Router ready GPIO | `gpiochip1` line 70 (`--after-ready gpioset 70=1`), line 37=0 before start | `10-imola.conf` |
| Bridge link | Linux `/dev/ttyHS1` ↔ MCU `lpuart1`, 115200 | router conf, core overlay |
| Servo UART | `Serial1` = usart1 (D0/D1), 1,000,000 baud | core overlay, `Config.h` |
| USB monitor proxy | socat `/dev/ttyGS0` ↔ 127.0.0.1:7500 at 9600 | `arduino-router-serial.service` |
| App Lab daemon port | 8080 | `daemon.go` |
| USB role debugfs | `/sys/kernel/debug/usb/4e00000.usb/mode` | linux-qcom #2 |
| Default app store | `/var/lib/arduino-app-cli/default.app` | probe + `orchestrator.go` |
| App folder | `/home/arduino/ArduinoApps/servo_mvp` | probe |
| MCU serial buffers | 64 B (core ≤0.56) → 1024 B (core ≥0.99/1.0) | core Kconfig |
| Bridge max message from sketch | 256 bytes per call | Bridge API doc |
| Python Bridge router timeout | 5s at first use; call timeout 10s default; send timeout 15s | app_utils / router-bridge-py |

---

## 13. Bundle contents (`D51_bundle/`, after `tools/rebuild.sh`)

Carried-in repo layout: `README.md`, this file, `bundles/` (git bundles, some split), `big/` (kernel/Zephyr shallow bare repos as split tars), `docs/`, `extracts/`, `changelogs/`, `vscode/`, `tools/rebuild.sh|ps1`, `SHA256SUMS`.


| Path | What | Use it for |
|---|---|---|
| `repos/arduino-app-cli` | App Lab backend daemon/CLI (Go), full history | default-app logic (`cmd/arduino-app-cli/daemon/daemon.go`), MCU reset (`internal/platform`, `internal/micro`), adb/ssh file ops (`pkg/board/remote`), releases (`internal/orchestrator`), systemd unit (`debian/`) |
| `repos/arduino-router` | Router (Go) + units + `10-imola.conf` | monitor freeze (`internal/monitorapi`), request dispatch (`msgpackrpc`), baud, reset GPIO pulses |
| `repos/Arduino_RouterBridge` | MCU Bridge library | `Serial`=`Monitor` alias, Bridge serial, monitor write, update thread |
| `repos/arduino-router-bridge-py` | Standalone Python Bridge + README + CHANGELOG | nested-call rule, dispatcher queue, send timeout, reconnect |
| `repos/app-bricks-py` | Python bricks package (full mirror): `src/arduino/app_utils/bridge.py` (old version before `f4d5495`), `containers/base` (app container base image) | old vs new Bridge, Python version in the container |
| `repos/ArduinoCore-zephyr` | MCU core, full history | serial buffers (`Kconfig`, `cores/arduino/zephyrSerial.h`), SPI (`libraries/SPI`), pinctrl (`cores/arduino/zephyrPinctrl.cpp`), loader/startup modes (`loader/main.c`), UNO Q variant, `boards.txt`, `platform.txt`, `west.yml` |
| `repos/Ethernet` | Arduino Ethernet library | IPAddress patch check, W5500 driver code |
| `repos/ArduinoCore-API` | Arduino API (IPAddress etc.) | why `IPAddress(0ul)` is ambiguous |
| `repos/arduino-flasher-cli` | Image flasher | offline flashing, preserve-user option, cache |
| `repos/app-bricks-examples` | Official example apps | app.yaml and brick patterns |
| `repos/arduino-uno-q-usb-fix` | Third-party host-mode service | reference for a USB role service (U1 does the opposite) |
| `repos/vscode-arduino-app-cli` | Third-party VS Code extension | alternative to `vscode/` scripts |
| `repos/arduino-deb-images` | Official UNO Q Debian image recipes (debos) + overlays | what is in the rootfs: adbd gadget (`overlay-debs/android-platform-tools/*.debdiff`), `/opt/openocd/bin/arduino-reset.sh`, udev rules, docker config, partition sizes |
| `repos/Arduino_RPClite`, `repos/remoteocd`, `repos/arduino-cli`, `repos/arduino-app-lab`, `repos/qdl_linux-msm`, `repos/qdl-packing`, `repos/qcom-deb-images_qualcomm-linux`, `repos/arduino-deb-images_lucarin91-fork`, `repos/adbd` | See §0 table | MCU RPC layer, MCU flashing, sketch build, App Lab desktop internals, EDL flashing, image history |
| `extracts/armbian_uno-q` | Armbian UNO Q board support | alternative kernel patches (USB-C/ANX7625) |
| `repos/servo_mvp_github` | Our app as on GitHub before the move inside: full history, all branches | what changed inside since then; old versions of any file |
| `big/linux-qcom_…_since-2026-01-01.git` | Full kernel tree, branch `qcom-v7.0.0-unoq`, history since 1 Jan 2026 | any kernel file not in `extracts/` |
| `big/arduino-zephyr_…v4.2.0…`, `…v4.4.2…` | Full Zephyr trees, history since 1 Jun 2025 | any Zephyr file not in `extracts/` |
| `extracts/arduino-zephyr_zephyr-arduino-v4.2.0`, `…v4.4.2` | Zephyr: `boards/arduino/uno_q`, `dts/arm/st/u5`, UART/SPI/IWDG/W5500 drivers, `VERSION` | spi2 pins (ICSP), watchdog, base devicetree |
| `extracts/linux-qcom_qcom-v7.0.0-unoq` | Kernel: UNO Q/QCM2290 dts, pm4125, DWC3, Type-C/UCSI/TCPM, roles, ANX7625, gadget functions, vbus regulator, power supply; `GITLOG_…txt` | USB role (§4), `/dev/ttyGS0` behaviour (`u_serial.c`), adb gadget (`f_fs.c`) |
| `docs/docs-content/content/hardware/uno/boards/uno-q/` | Official UNO Q docs: datasheets (6 languages), power spec, user manual, host-mode, adb, ssh, debian guide, remote access, security hardening, routerbridge multilanguage, SBC, downloads | ground truth |
| `docs/docs-content/content/software/app-lab/` | All App Lab docs: setup, configure (incl. **flash**), apps (incl. **releases**), bricks, **bridge API**, **CLI + commands**, integrations, **release notes 0.4–0.12** | features and procedures |
| `docs/docs-content/content/hardware/uno/shields/ethernet-shield-rev2/` | Ethernet Shield 2 docs + datasheet + schematic | shield power/reset wiring |
| `docs/uno-q_downloads_history/` | **OLD** schematic (rev C / DVT-C, our board) + OLD CAD zip (SGBJV board, DVTC .DSN); **NEW** schematic (rev D) + NEW CAD zip (SGDJV netlist .ipc, board file); pinout | the 5V pin question, any net lookup |
| `docs/Ethernet-Shield-2_A000024_schematic.pdf`, `docs/cad_parsed/` | Shield schematic; rev D netlist parsed to `net ref pin` lines | quick net lookups |
| `changelogs/` | Commit lists between our versions and the newest (app-cli incl. unreleased main, router, core, MCU Bridge, Python Bridge, bricks, flasher), docs history, Zephyr base versions | migration review |
| `vscode/` | `uno-sync.ps1`, `tasks.json`, keybindings, README | §11 |

## 14. Open questions (each with how to close it)

| # | Question | How to close |
|---|---|---|
| Q1 | Is the 5V pin really dead on VIN (cause 1)? | Multimeter (§3.1) |
| Q2 | Does forcing `device` in debugfs after a VIN boot bring adb back? | Bench test U1 (§4) |
| Q3 | Where is Docker's data root (does it survive a flash with preserve on)? | `docker info \| grep "Docker Root Dir"`; `findmnt /home/arduino` |
| Q4 | Exact installed component versions on the board | `dpkg -l \| grep -E "arduino\|zephyr"`, `arduino-app-cli version`, `arduino-cli core list`, `pip show` in the container |
| Q5 | Does the unpatched Ethernet 2.0.2 compile against core 1.1.0? | One compile on the new image (or check which `ArduinoCore-API` version the core extracts and its `IPAddress` constructors in `repos/ArduinoCore-API`) |
| Q6 | Does SpiRemap still hold under core 1.1.0's changed `zephyrPinctrl.cpp`? | W5500 `hardwareStatus()` after `Ethernet.begin()` on the new image |
| Q7 | Does the inner relay or `mcu_log` call `Bridge.call()` / `provide()` from inside any handler? | Read the inner `python/app/relay/*.py` (§9.3) |
| Q8 | Does the default app start on a VIN-only boot, and how long does it take? | Boot probe (§10 step 6) |
| Q9 | Is adb running as root on the board? (affects `install -o arduino` in the sync script) | `adb shell id` |
| Q10 | Are the app's container images on the board after the 29 Nov flash? If not, bring them in with `docker save`/`docker load` (see STATUS step 2) | `docker images`; `docker save` / `docker load` round-trip on a bench board |

---

## 15. Digest of external threads and issues (summaries, outside sources)

- **arduino-router #77** (Nov 2026): "A monitor client that stops reading blocks the MCU serial reader, so all RPC to the MCU goes silent". With USB-C connected but nothing reading the CDC ACM port, socat blocks writing `/dev/ttyGS0` and stops reading TCP. Reporter's numbers: socat Recv-Q frozen at 113457 B, router Send-Q growing to about 2.5 MB at about 55 KB/min at one line per second. After that, `monitorapi.write` never returns and the serial reader stops.
- **arduino-app-cli #762** (Oct 2026, v0.13.0, board `arduino,imola`): the default app is started once at boot. If that attempt fails nothing retries, and the start output is discarded. Maintainers were considering it for a future release. Related: **#673** "Run at startup does not work".
- **arduino/linux-qcom #2** (opened Dec 2025 by Psalmustrack, still open): USB host mode does not work when powered via VIN.
  - Reporter's analysis: no CC activity at boot, so device mode is the default (on older images).
  - Workaround: debugfs `mode` = `host`.
  - Comments: parkerlreed (Feb 2026), workaround ineffective on a newer image. davidgsd (May 2026), DC_IN is not routed to the USB jack's VBUS; only a powered USB 3.0 hub with PD input worked. per1234 (Oct 2026), the JCTL host-mode jumper; apart from an initial batch with a different hardware design, UNO Q boards do not supply power via the USB-C socket; the schematic and board files need updating.
- **Forum "UNO Q: USB Power disabled, if using VIN Power pin"** (Nov 2025): `usb_vbus: disabling` in dmesg on VIN. manchuino: not possible to use the USB-C port as a power outlet when powered via VIN, and Q2801 is not intended to power the USB 5V rail in host mode.
- **Forum "Power supply problems"** (Nov 2025): sir_robert says the 5V pins on JANALOG/JMISC are `5V_USB_VBUS`; the 5V buck is never sent to the USB net.
- **Forum "No voltage on 5V pin when powered via VIN"** (Dec 2025): madderhatter measured no voltage on the left-side 5V pin with 12V on VIN.
- **Forum "Uno Q USB port not working if board powered from 5V"** (May 2026, 49 replies): davidgsd notes that the schematic (then) put `5V_USB_VBUS` on JANALOG and JSPI. Applying 5V there powers the board, but USB devices are not recognised. A PD hub works.
- **Forum "Connecting USB Camera to Uno Q"**: on the latest images the board starts automatically in host mode when powered via VIN with nothing on USB-C.
- **Forum "Arduino UNO Q - USB Host Mode Fix (VIN Power)"** (image 20251229-457): device mode if something is connected at startup, host mode if booted with nothing connected.
- **Forum "First experience UNO Q"**: ptillisch quotes arduino-app-cli PR #12. Apps require the micro to be in sync with the orchestration; at boot the micro must wait for arduino-app-cli and run only the default app's sketch.
- **Forum "UNO Q: Is abrupt power removal officially supported?"** (2026): after a full power loss the LED matrix shows the startup animation, then a blue LED, then the heart animation, then the board is operational.

---

## 16. Sources (outside the network)

- Schematic history: github.com/arduino/docs-content, `content/hardware/uno/boards/uno-q/downloads/` (commit `59d682b7`, 4 Nov 2026)
- arduino-router issue #77: https://github.com/arduino/arduino-router/issues/77
- arduino-app-cli issues #762, #673: https://github.com/arduino/arduino-app-cli/issues/762
- linux-qcom issue #2 (host mode on VIN; per1234 on the initial batch and outdated files): https://github.com/arduino/linux-qcom/issues/2
- Forum: No voltage on 5V pin when powered via VIN: https://forum.arduino.cc/t/no-voltage-on-5v-pin-when-powered-via-vin/1422105
- Forum: Power supply problems: https://forum.arduino.cc/t/power-supply-problems/1415447
- Forum: Uno Q USB port not working if powered from 5V: https://forum.arduino.cc/t/uno-q-usb-port-not-working-if-board-powered-from-5v/1442207
- Forum: host mode at boot on new images: https://forum.arduino.cc/t/connecting-usb-camera-to-uno-q/1412062 and https://forum.arduino.cc/t/arduino-uno-q-usb-host-mode-fix-vin-power/1428592
- Forum: flash-to-RAM rationale (arduino-app-cli PR #12): https://forum.arduino.cc/t/first-experience-uno-q/1418380
- Arduino Linux images (versions, no notes): https://www.arduino.cc/en/software/linux-images/
- Component repos: arduino/arduino-app-cli, arduino/arduino-router, arduino-libraries/Arduino_RouterBridge, arduino/arduino-router-bridge-py, arduino/app-bricks-py, arduino/ArduinoCore-zephyr, arduino/zephyr, arduino/linux-qcom, arduino-libraries/Ethernet

---

## Appendix A — Verbatim source excerpts (generated by script, not hand-copied)

### Router systemd unit

`arduino-router` @ `v0.11.0` — `debian/arduino-router/usr/lib/systemd/system/arduino-router.service`

```
[Unit]
Description=Arduino Router Service
After=network.target
Wants=network.target
Requires=

[Service]
ExecStart=/usr/bin/arduino-router --unix-port /var/run/arduino-router.sock
StandardOutput=journal
StandardError=journal
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target

```

### Router UNO Q drop-in (baud, reset GPIO pulses)

`arduino-router` @ `v0.11.0` — `debian/arduino-router/var/lib/arduino-router/config/10-imola.conf`

```
[Service]
# Put the micro in a ready state.
ExecStartPre=-/usr/bin/gpioset -c /dev/gpiochip1 -t0 37=0
ExecStart=
ExecStart=/usr/bin/arduino-router --unix-port /var/run/arduino-router.sock --serial-port /dev/ttyHS1 --serial-baudrate 115200 --after-ready '/usr/bin/gpioset -c /dev/gpiochip1 -t0 70=1'
# Restart the boot aninamtion if the router is stopped.
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 70=0
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 38=0
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 38=1
```

### USB monitor proxy unit (socat, 9600)

`arduino-router` @ `v0.11.0` — `debian/arduino-router/usr/lib/systemd/system/arduino-router-serial.service`

```
[Unit]
Description=Proxy for the Arduino Router Monitor to ttyGS0 serial
After=network.target arduino-router.service
Wants=network.target arduino-router.service
Requires=arduino-router.service
ConditionPathExists=/dev/ttyGS0

[Service]
ExecStart=/usr/bin/socat file:/dev/ttyGS0,raw,echo=0,b9600,crtscts=0 tcp:127.0.0.1:7500
StandardOutput=journal
StandardError=journal
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

### Router UNO Q drop-in, OLD version on our image

`arduino-router` @ `v0.9.0` — `debian/arduino-router/var/lib/arduino-router/config/10-imola.conf`

```
[Service]
# Put the micro in a ready state.
ExecStartPre=-/usr/bin/gpioset -c /dev/gpiochip1 -t0 37=0
ExecStart=
ExecStart=/usr/bin/arduino-router --unix-port /var/run/arduino-router.sock --serial-port /dev/ttyHS1 --serial-baudrate 115200 --after-ready '/usr/bin/gpioset -c /dev/gpiochip1 -t0 70=1'
# Restart the boot aninamtion if the router is stopped.
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 70=0
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 38=0
ExecStopPost=/usr/bin/gpioset -c /dev/gpiochip1 -t0 38=1
```

### Monitor write: no deadline with one client (issue #77 mechanism)

`arduino-router` @ `v0.11.0` — `internal/monitorapi/monitor-api.go` (lines 134,154)

```
	clients := make([]net.Conn, 0, len(sockets))
	for c := range sockets {
		clients = append(clients, c)
	}
	socketsLock.RUnlock()

	for _, conn := range clients {
		if len(clients) > 1 {
			// If there are multiple clients, allow 500 ms for the data to
			// get through each one.
			_ = conn.SetWriteDeadline(time.Now().Add(time.Millisecond * 500))
		} else {
			_ = conn.SetWriteDeadline(time.Time{})
		}
		if _, err := conn.Write(data); err != nil {
			// If we get an error, we assume the connection is lost.
			slog.Error("Monitor connection lost, closing connection", "error", err)
			close(conn)
		}
	}

```

### App Lab backend systemd unit

`arduino-app-cli` @ `v0.14.1` — `debian/arduino-app-cli/etc/systemd/system/arduino-app-cli.service`

```
[Unit]
Description=Arduino App CLI daemon Service
After=network-online.target docker.service arduino-router.service
Wants=network-online.target docker.service arduino-router.service

[Service]
ExecStart=/usr/bin/arduino-app-cli daemon --port 8800 --log-level error
User=1000
Group=arduino
StandardOutput=journal
StandardError=journal
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

### Default app started once, no retry (#762)

`arduino-app-cli` @ `v0.14.1` — `cmd/arduino-app-cli/daemon/daemon.go` (lines 42,76)

```
				slog.Warn("Failed to stop containers", slog.String("error", err.Error()))
			}

			app, err := orchestrator.GetDefaultApp(cfg)
			if err != nil {
				slog.Warn("failed to get default app", slog.String("error", err.Error()))
			}
			if app == nil {
				slog.Debug("app is not set")
				if err := pipewire.StopIfNotNeeded(cmd.Context(), cfg); err != nil {
					slog.Warn("Failed to reconcile leftover audio service linger", slog.String("error", err.Error()))
				}
			}

			// start the default app in the background
			go func() {
				slog.Info("Starting default app")
				err := orchestrator.StartDefaultApp(
					cmd.Context(),
					servicelocator.GetDockerClient(),
					servicelocator.GetProvisioner(),
					servicelocator.GetModelsIndex(),
					servicelocator.GetBricksIndex(),
					servicelocator.GetServicesIndex(),
					servicelocator.GetAppIDProvider(),
					cfg,
					servicelocator.GetPlatform(),
				)
				if err != nil {
					slog.Error("Failed to start default app", slog.String("error", err.Error()))
				} else {
					slog.Info("Default app started")
				}
			}()

```

### UNO Q MCU reset pin (gpiochip1 line 38)

`arduino-app-cli` @ `v0.14.1` — `internal/platform/platform.go` (lines 65,79)

```
	case BoardUnoQ:
		return Platform{
			FQBN:       "arduino:zephyr:unoq",
			PlatformID: "arduino:zephyr",
			BoardName:  BoardUnoQ,
			Linux: struct{ BoardLeds paths.PathList }{
				BoardLeds: GetUnoQBoardLeds(),
			},
			CompileJobs: 2,
			Micro: struct{ ResetPin GpioPin }{
				ResetPin: GpioPin{Chip: "gpiochip1", Number: 38},
			},
		}, true
	case BoardVentunoQ:
		return Platform{
```

### App Lab file transfer over adb (Windows)

`arduino-app-cli` @ `v0.14.1` — `pkg/board/remote/adb/adb_windows.go`

```
// This file is part of arduino-app-cli.
//
// SPDX-FileCopyrightText: Arduino s.r.l. and/or its affiliated companies
// SPDX-License-Identifier: GPL-3.0-or-later

//go:build windows

package adb

import (
	"bytes"
	"context"
	"encoding/base64"
	"fmt"
	"io"
	"sync"

	"github.com/arduino/go-paths-helper"

	"github.com/arduino/arduino-app-cli/pkg/board/remote"
)

func adbReadFile(a *ADBConnection, path string) (io.ReadCloser, error) {
	// LC_ALL=C: the parser reads the failure of the command in English.
	cmd, err := paths.NewProcess(nil, a.adbPath, "-s", a.host, "shell", "LC_ALL=C", "base64", path) // nolint:gosec
	if err != nil {
		return nil, fmt.Errorf("cannot start adb process: %w", err)
	}
	var stderr bytes.Buffer
	cmd.RedirectStderrTo(&stderr)
	output, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	decoded := base64.NewDecoder(base64.StdEncoding, output)

	if err := cmd.Start(); err != nil {
		return nil, err
	}

	// Wait is not idempotent, and both the parser and Close ask for the end.
	exit := sync.OnceValues(func() ([]byte, error) {
		// Wait first: it ends the copy of stderr.
		err := cmd.Wait()
		return stderr.Bytes(), err
	})
	r, err := remote.ParseReadOutput(decoded, exit)
	if err != nil {
		_ = output.Close()
		return nil, err
	}

	return remote.WithCloser{
		Reader: r,
		CloseFun: func() error {
			// The read reports the command failure; this wait only releases
			// the process, which fails when the close breaks its pipe.
			_ = output.Close()
			_, _ = exit()
			return nil
		},
	}, nil
}

func adbWriteFile(a *ADBConnection, r io.Reader, pathStr string) error {
	// Create the file with the correct permissions and ownership, only when it is missing.
	cmd, err := paths.NewProcess(nil, a.adbPath, "-s", a.host, "shell", "test", "-e", pathStr, "||", "install", "-o", username, "-g", username, "-m", "0644", "/dev/null", pathStr) // nolint:gosec
	if err != nil {
		return fmt.Errorf("cannot create process: %w", err)
	}
	stdout, err := cmd.RunAndCaptureCombinedOutput(context.TODO())
	if err != nil {
		return fmt.Errorf("failed to create file to %q: %w: %s", pathStr, err, string(stdout))
	}

	// Write the content to the file.
	cmd, err = paths.NewProcess(nil, a.adbPath, "-s", a.host, "shell", "base64", "-d", ">", pathStr) // nolint:gosec
	if err != nil {
		return fmt.Errorf("cannot create write process: %w", err)
	}
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return fmt.Errorf("cannot create stdin pipe: %w", err)
	}
	defer stdin.Close()

	encoder := base64.NewEncoder(base64.StdEncoding, stdin)
	defer encoder.Close()

	err = cmd.Start()
	if err != nil {
		return fmt.Errorf("failed to start write process %q: %w", pathStr, err)
	}
	// Close cmd regardless of errors happening downstream
	defer func() { _ = cmd.Wait() }()

	if _, err := io.Copy(encoder, r); err != nil {
		return fmt.Errorf("failed to write file %q: %w", pathStr, err)
	}
	_ = encoder.Close()
	_ = stdin.Close() // Close the stdin pipe to signal that we're done writing.

	if err := cmd.Wait(); err != nil {
		return fmt.Errorf("failed to close command for writing file %q: %w", pathStr, err)
	}
	return nil
}
```

### New Python Bridge rejects call() inside a provide handler

`arduino-router-bridge-py` @ `v0.5.2` — `src/arduino/router_bridge/connection.py` (lines 108,130)

```
    def call(self, method_name: str, *params, timeout: float | None = 10):
        """Calls a method and waits for its response (indefinitely if timeout is None).
        Rejected on the dispatcher thread: the peer may be blocked waiting for the handler's
        own response, so nested calls risk deadlocks and request loops.
        """
        if self._dispatcher.on_dispatch_thread():
            raise RuntimeError(
                f"Cannot call '{method_name}' from a provided handler: nested bridge calls are not supported. "
                "Use notify for fire-and-forget messages."
            )

        resp_queue = queue.Queue(maxsize=1)

        def on_result(result):
            resp_queue.put((True, result))

        def on_error(error):
            resp_queue.put((False, error))

        msgid = self._pending.register(on_result, on_error)

        try:
            self._send_bytes(protocol.pack_request(msgid, method_name, params))
```

### MCU Bridge: Serial is aliased to Monitor; Bridge uses Serial1/router serial

`Arduino_RouterBridge` @ `0.4.4` — `src/singletons.cpp`

```
/*
    This file is part of the Arduino_RouterBridge library.

    Copyright (C) Arduino s.r.l. and/or its affiliated companies

    This Source Code Form is subject to the terms of the Mozilla Public
    License, v. 2.0. If a copy of the MPL was not distributed with this
    file, You can obtain one at http://mozilla.org/MPL/2.0/.

*/

#include "Arduino_RouterBridge.h"

#ifndef ARDUINO_ROUTER_SERIAL
#define ARDUINO_ROUTER_SERIAL Serial1
#endif

BridgeClass Bridge(ARDUINO_ROUTER_SERIAL);
BridgeMonitor<> Monitor(Bridge);

#ifdef ARDUINO_ROUTERBRIDGE_PROVIDES_SERIAL
// Alias the 'Serial' object to the above 'Monitor' instance
extern BridgeMonitor<> Serial [[gnu::alias("Monitor")]];
#endif
```

### Serial buffer size (1024 in core 1.x; 64 before)

`ArduinoCore-zephyr` @ `1.1.0` — `Kconfig` (lines 26,29)

```
config ARDUINO_API_SERIAL_BUFFER_SIZE
	int "Buffer size for Arduino Serial API"
	default 1024

```

### Serial buffer size in OUR core

`ArduinoCore-zephyr` @ `0.55.2` — `Kconfig` (lines 25,28)

```
config ARDUINO_API_SERIAL_BUFFER_SIZE
	int "Buffer size for Arduino Serial API"
	default 64

```

### MCU startup modes (boards.txt)

`ArduinoCore-zephyr` @ `1.1.0` — `boards.txt` (lines 590,600)

```
unoq.menu.link_mode.static=Static
unoq.menu.link_mode.static.build.link_mode=static
unoq.menu.link_mode.static.upload.extension=bin-zsk.bin

unoq.menu.wait_linux_boot.yes=Wait for Linux
unoq.menu.wait_linux_boot.no=Immediate
unoq.menu.wait_linux_boot.no.build.boot_mode=immediate
unoq.menu.wait_linux_boot.app=Wait for App
unoq.menu.wait_linux_boot.app.build.boot_mode=app

unoq.build.zephyr_target=arduino_uno_q
```

### Loader: wait for Linux / app, USB-boot strap loop

`ArduinoCore-zephyr` @ `1.1.0` — `loader/main.c` (lines 247,287)

```
	if ((!sketch_valid) || !(sketch_hdr->flags & SKETCH_FLAG_IMMEDIATE)) {
		// Start the bootanimation while waiting for the MPU to boot

		const struct gpio_dt_spec mpu_booted =
			GPIO_DT_SPEC_GET_BY_IDX(DT_PATH(zephyr_user), control_gpios, 0);
		gpio_pin_configure_dt(&mpu_booted, GPIO_INPUT | GPIO_PULL_DOWN);
		const struct gpio_dt_spec usb_mode =
			GPIO_DT_SPEC_GET_BY_IDX(DT_PATH(zephyr_user), control_gpios, 1);
		gpio_pin_configure_dt(&usb_mode, GPIO_INPUT | GPIO_PULL_UP);

		k_sleep(K_MSEC(400));

		if (gpio_pin_get_dt(&usb_mode) == 0) {
			// USB mode, skip the animation
			matrixBegin();
			matrixSetGrayscaleBits(8);
			while (1) {
				matrixPlay(usbanimation_raw, usbanimation_raw_len);
				k_sleep(K_MSEC(10));
			}
		}

		if (gpio_pin_get_dt(&mpu_booted) == 0) {
			matrixBegin();
			matrixSetGrayscaleBits(8);
			while (gpio_pin_get_dt(&mpu_booted) == 0) {
				matrixPlay(_bootanimation, _bootanimation_len);
			}
			matrixPlay(_bootanimation_end, _bootanimation_end_len);
			uint8_t _framebuffer[104] = {0};
			matrixGrayscaleWrite(_framebuffer);
			k_sleep(K_MSEC(10));
			matrixEnd();
		}

		if (sketch_hdr->flags & SKETCH_FLAG_WAIT_FOR_APP) {
			while (backup.wait_for_app_magic == 0) {
				k_sleep(K_MSEC(100));
			}
		}
	}
```

### UNO Q variant: router serial = lpuart1, serials list

`ArduinoCore-zephyr` @ `1.1.0` — `variants/arduino_uno_q_stm32u585xx/arduino_uno_q_stm32u585xx.overlay` (lines 394,400)

```
					<&gpioc 1 0>,
					<&gpioc 0 0>;

		arduino,router-serial = <&lpuart1>; /* 'Serial' is provided by the Monitor */
		serials = <&usart1>, <&lpuart1>, <&usart3>;
		cans = <&fdcan1>;
		i2cs = <&i2c2>, <&i2c4>, <&i2c3>;
```

### SPI.begin() re-applies default pins (so SpiRemap must run after)

`ArduinoCore-zephyr` @ `1.1.0` — `libraries/SPI/SPI.cpp` (lines 116-122; identical in 0.55.2)

```
void arduino::ZephyrSPI::begin() {
	/* Re-apply DEFAULT pinctrl state so shared pins
	 * are remuxed back to SPI after other peripherals have used them.
	 */
	(void)zephyr::arduino::init_dev_apply_pinctrl(spi_dev);
}

```

### Ethernet 2.0.2 lines that need the IPAddress cast patch

`Ethernet` @ `2.0.2` — `src/EthernetClient.cpp` (lines 48-55)

```
		_sockindex = MAX_SOCK_NUM;
	}
#if defined(ESP8266) || defined(ESP32)
	if (ip == IPAddress((uint32_t)0) || ip == IPAddress(0xFFFFFFFFul)) return 0;
#else
	if (ip == IPAddress(0ul) || ip == IPAddress(0xFFFFFFFFul)) return 0;
#endif
	_sockindex = Ethernet.socketBegin(SnMR::TCP, 0);
```

### servo_mvp (GitHub dev, 8 Sep 2026) — relay handlers with the nested Bridge call

`python/app/relay/bridge_relay.py` (inner copy may differ)
```python
    def _on_open(self, slot: int, client_ip: str) -> None:
        """Handles a new network client reported by the sketch.

        Args:
            slot (int): Connection slot assigned by the sketch.
            client_ip (str): Remote IP address seen by shield.
        """
        self._drop(slot, tell_mcu=False)
        try:
            sock = socket.create_connection(
                (self._settings.api_host, self._settings.api_port), timeout=5)
            sock.settimeout(None)
        except OSError as exc:
            logger.error("FastAPI unreachable for client",
                         metadata={"event": "relay.connect.failed",
                                   "client_ip": client_ip,
                                   "error": str(exc)},
                         extra={"slot": slot})
            self._drop(slot, tell_mcu=True)
            return
        with self._map_lock:
            self._sockets[slot] = sock
            self._client_ips[slot] = client_ip
            self.connections_total += 1
        Thread(target=self._pump_replies, args=(slot, sock),
               daemon=True).start()
        logger.debug("client connected",
                     metadata={"event": "relay.conn.open",
                               "client_ip": client_ip},
                     extra={"slot": slot})

    def _on_rx(self, slot: int, data: bytes) -> None:
        """Forwards client bytes to FastAPI.

        Args:
            slot (int): Connection slot identifier.
            data (bytes): Raw payload bytes from network client.
        """
        with self._map_lock:
            sock = self._sockets.get(slot)
        if sock is None:
            return
        try:
            sock.sendall(data)
        except OSError:
            self._drop(slot, tell_mcu=True)

    def _on_close(self, slot: int) -> None:
        """Handles the network client disconnecting.

        Args:
            slot (int): Connection slot identifier.
        """
        with self._map_lock:
            client_ip = self._client_ips.get(slot, "?")
        logger.debug("client disconnected",
                     metadata={"event": "relay.conn.close",
                               "client_ip": client_ip},
                     extra={"slot": slot})
        self._drop(slot, tell_mcu=False)

    def _pump_replies(self, slot: int, sock: socket.socket) -> None:
        """Streams FastAPI reply bytes back down to the sketch.

        Args:
            slot (int): Connection slot identifier.
            sock (socket.socket): Local socket connected to FastAPI.
        """
        try:
            data = sock.recv(self._settings.relay_chunk_bytes)
            while len(data) > 0:
                with self._bridge_lock:
                    self._bridge.call("net_tx", slot, data)
                data = sock.recv(self._settings.relay_chunk_bytes)
        except OSError:
            pass
        finally:
            self._drop(slot, tell_mcu=True)

    def _drop(self, slot: int, tell_mcu: bool) -> None:
        """Closes and forgets one mirrored connection.

        Args:
            slot (int): Connection slot identifier.
            tell_mcu (bool): True to request MCU close remote client.
        """
        with self._map_lock:
            sock = self._sockets.pop(slot, None)
            self._client_ips.pop(slot, None)
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
        if (tell_mcu is True) and (self._bridge is not None):
            try:
                with self._bridge_lock:
                    self._bridge.call("net_shutdown", slot)
            except Exception:
                pass
```

### servo_mvp (GitHub dev) — relay Begin (one-shot) and SpiRemap order
`sketch/src/NetworkRelay.cpp` lines 30-70
```cpp
}

void NetworkRelay::UnlockChip() {
  k_mutex_unlock(&chip_lock_);
}

bool NetworkRelay::Begin(const uint8_t mac[6], const uint8_t ip[4],
                         const uint8_t gateway[4], const uint8_t subnet[4]) {
  SPI.begin();
  board::SpiRemap::ApplyJspiMapping();

  Ethernet.init(cs_pin_);
  board::SpiRemap::ApplyJspiMapping();

  const IPAddress address(ip[0], ip[1], ip[2], ip[3]);
  const IPAddress gate(gateway[0], gateway[1], gateway[2], gateway[3]);
  const IPAddress mask(subnet[0], subnet[1], subnet[2], subnet[3]);
  Ethernet.begin(const_cast<uint8_t*>(mac), address, gate, gate, mask);
  delay(600);

  if (Ethernet.hardwareStatus() == EthernetNoHardware) {
    ready_ = false;
    diag::DiagLog::Push(diag::log_level::kError,
                        "Ethernet shield not detected",
                        "mcu.relay.not_ready");
    return false;
  }

  static EthernetServer server(api_port_);
  g_server = &server;
  g_server->begin();
  ready_ = true;
  diag::DiagLog::Push(diag::log_level::kInfo, "Ethernet relay ready",
                      "mcu.relay.ready", static_cast<int32_t>(api_port_));
  return true;
}

void NetworkRelay::SetSinks(OpenSink on_open, ByteSink on_bytes,
                            CloseSink on_close) {
  on_open_ = on_open;
  on_bytes_ = on_bytes;
```
