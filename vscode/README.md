# VS Code → UNO Q file sync over adb (no Wi-Fi, no SSHFS)

## Files
- `uno-sync.ps1`: copies a file (or the whole app) to the board, using the same adb commands App Lab uses.
- `tasks.json`: VS Code tasks (sync file, sync all, sync + restart, restart, status, logs, port-forward).
- `keybindings-snippet.json`: optional shortcuts.

## Install (Windows dev PC)
1. Copy `uno-sync.ps1` and `tasks.json` into `<project>\.vscode\`. Merge with any existing `tasks.json`.
2. `adb` must be on PATH. Test with `adb devices`; the board must show as `device`.
3. Optional: add the shortcuts from `keybindings-snippet.json` (Ctrl+Shift+P → "Preferences: Open Keyboard Shortcuts (JSON)").
4. Optional "sync on every save": install the RunOnSave extension (`emeraldwalk.RunOnSave`, offline `.vsix`) and add to `.vscode/settings.json`:
   ```json
   "emeraldwalk.runonsave": {
     "commands": [{
       "match": "\\.(py|cpp|h|ino|yaml|yml|html|css|js|json|txt)$",
       "cmd": "powershell -NoProfile -ExecutionPolicy Bypass -File \"${workspaceFolder}\\.vscode\\uno-sync.ps1\" -Root \"${workspaceFolder}\" -Path \"${file}\""
     }]
   }
   ```

## Behaviour
- Copies only `app.yaml`, `python/`, `sketch/` and `libraries/`. It skips `tests`, `__pycache__`, `.git`, `.venv` and `build` anywhere. Edit `$Include` / `$ExcludeDirNames` in the script to change that.
- Target: `/home/arduino/ArduinoApps/servo_mvp` (`-RemoteRoot` to change it).
- **Never deletes on the board.** A file deleted or renamed on the PC must also be removed on the board: `adb shell rm '<path>'`.
- Every write is checked by comparing file sizes. A mismatch stops the script with an error.
- Several adb devices: pass `-Serial <id>` (see `adb devices`).

## Not tested yet
The script was written without a Windows machine or a board available. Test it once on the bench:
1. Sync one small file, then `adb shell ls -l` it: owner `arduino`, mode `-rw-r--r--`.
2. Sync a binary file (e.g. an image under `python/static`) and compare checksums: `certutil -hashfile <file> SHA256` on the PC, `adb shell sha256sum '<path>'` on the board.
3. `-All -Restart`, then check the UI.

If step 1 fails with "Operation not permitted" on `install -o arduino`, the adb shell is not root on this image. Remove `-o arduino -g arduino` from the two `install` lines; files will then be owned by whatever user adb runs as.

## adb version (read before first use)

App Lab ships its own old adb (r32.0.0). Two different adb versions on one PC kill each other's server and drop connections. Either run the script with `-Adb <App Lab's adb.exe path>` (find it with `Get-Process adb | Select-Object Path` while App Lab is connected), or use the newest platform-tools and close App Lab while syncing. The script warns when another adb.exe is running. Details: `D51_HANDOFF_COMPLETE.md` §11.1.
