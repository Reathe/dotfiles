---
name: windows-vm
description: Test or run any project on Windows 11 in the user's Windows VM (dockur/windows), from NixOS or Omarchy, driving it with PowerShell over SSH and desktop screenshots. Use when asked to test, run, reproduce or debug something on Windows, or to use "the VM". For the dotfiles' own Windows side, use the test-windows skill in that repo instead.
---

# Use the Windows VM

`/home/raf/.local/share/chezmoi/.tests/windows.nu` controls the VM. Below, `$S` is that path:

```bash
nu $S open                    # NixOS only: start it if needed, open an RDP window
echo 'hostname' | nu $S ps    # run PowerShell from stdin in the running VM
nu $S ssh                     # interactive shell, for the user to drive
nu $S screenshot /path/o.png  # capture the desktop (opens Windows Terminal first)
nu $S stop                    # stop the VM
```

`open` only returns when the RDP window closes, so start it in the background. The first boot can
take minutes. On Omarchy, `open` doesn't work (it calls niri): ask the user to start the VM with the
Windows desktop launcher, which stops the VM when its RDP window closes. The user can watch at
<http://127.0.0.1:8006>.

Check GUI results with `screenshot` and read the image with the Read tool; an exit code doesn't show
what's on screen.

After installing a tool, reload PATH in the same script, since a session keeps the PATH it started with:
`$env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')`.

Fix bugs in the project's source on the host, not inside the VM.

## This is the user's everyday Windows

Nothing resets it, so changes persist:

- Before installing or changing anything in the VM, tell the user what and get their OK. Clean up afterwards.
- Stop the VM when done only if you started it; the user may be using it.
- Never run `nu $S run` for another project: it swaps the VM for a clean snapshot and applies the dotfiles.
- Never run `winvm reset` and never touch `~/.windows-last` (Omarchy's home): after a dotfiles test run it can hold the user's VM.
- Never read or print `~/.config/windows/credentials` beyond `USERNAME`.

## When it fails

Paths written `~/` above are in Omarchy's home, which is `/mnt/omarchy/raf/` on NixOS.

- **Omarchy's home isn't mounted (NixOS):** Omarchy may be hibernated, or unlocking its disk failed. Tell the user; don't unlock or mount it yourself.
- **`ps`, `ssh` or `screenshot` can't log in:** this VM may lack the test SSH key, which `nu $S setup` provides for the clean snapshot. Tell the user rather than changing SSH in the VM yourself.
- **Docker permission denied:** sudoless Docker is the user's decision; don't enable it.
