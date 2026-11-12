# WezTerm

Custom Infinito.Nexus role (core 17.0.0 or later): installs [WezTerm](https://github.com/wezterm/wezterm) on Pacman-based workstations through core's package batch and deploys `files/wezterm.lua` to `~/.config/wezterm/wezterm.lua` of the workstation user.

`files/wezterm.lua` and `files/HELP.md` are the source of truth. Every deploy overwrites both in `~/.config/wezterm/`, so change them here.

[`files/HELP.md`](files/HELP.md) lists every key binding and window gesture; `Ctrl+Shift+F1` opens it in a new tab.

WezTerm always starts `/usr/bin/zsh` as a non-login shell, like GNOME Terminal does, whatever login shell `/etc/passwd` holds. WezTerm runs through XWayland, so GNOME draws its normal title bar. GNOME gives Wayland clients no frame, so under Wayland WezTerm paints a second bar of its own above the tabs that also pushes the window below the panel.

## Renderer

At every start WezTerm picks its renderer from the GPUs the host offers, so one config fits every machine and architecture. A hardware Vulkan GPU switches it to WebGpu: the integrated one first, which keeps a hybrid laptop's discrete GPU asleep, else a discrete one. Without hardware Vulkan, such as in a VM or with only a software rasterizer, it keeps its OpenGL default. On a hybrid Intel and NVIDIA laptop the OpenGL window under XWayland froze repeatedly while the background mux server kept answering; WebGpu is the cure under test there.

## Background Tabs and Reboot

Tabs run in WezTerm's own mux server (the `unix` domain), which keeps running in the background. Closing a window detaches its tabs instead of ending them: running programs keep going, and the next WezTerm start, from the launcher or a shell, shows them again. All windows share that one domain, so closing one window detaches every window; the next start brings all of them back. `Ctrl+Shift+W` or `exit` ends a tab for good.

A reboot ends the server and its tabs. Whenever the open tabs change, WezTerm saves each one, its folder and name but not the program running in it, to `~/.config/wezterm/session`. When the server starts fresh, after a reboot, a crash or a kill, it reopens exactly those tabs instead of a single new one. Delete the file while no WezTerm window is open to start with one empty tab next time. The role does not manage that file, so deploys keep it.

## Bookmarks

`Ctrl+Shift+B` appends the folder of the current pane to `~/.config/wezterm/bookmarks` as one line and confirms it for three seconds at the right end of the tab bar; a folder already in the file is not added twice. WezTerm knows that folder only when the shell reports it through OSC 7, which Manjaro's zsh does; without that report the key does nothing.

`Ctrl+Shift+O` lists the file in a fuzzy picker and opens a new tab in the chosen folder.

The file is plain text, one path per line: delete or reorder lines in any editor to remove or sort bookmarks. It stays on the host it was written on. The role neither creates nor manages it, so deploys keep it.

## Activate

Core only discovers roles under its own `roles/` directory. Its `make roles-pull` places only `web-app-cst-*` roles, so link this one into the core checkout you deploy from and keep the link out of that checkout's git:

```bash
ln -s "$(pkgmgr path terminal)/roles/dsk-wezterm" roles/dsk-wezterm
echo roles/dsk-wezterm >> "$(git rev-parse --git-path info/exclude)"
```

Core's lints apply to this role like to an in-tree one: run core's full `make test` with the link in place before the first deploy and after every change to the role.

Add the host to the role's group in the inventory:

```yaml
all:
  children:
    dsk-wezterm:
      hosts:
        <host>:
```

## Deploy

From the core checkout, deploying only this role:

```bash
export PYTHONPATH="$PWD"
INV="$(pkgmgr path computer-inventory)"
HOST=<host>
/opt/venvs/infinito/bin/infinito administration deploy dedicated "${INV}/pcs.yml" -l "${HOST}" -p "${INV}/.pass/${HOST}.txt" --id dsk-wezterm
```

## Author

Kevin Veen-Birkenbach <kevin@veen.world>
