# AppArmor and permission hardening plan

Status: **proposal only — nothing is enforced by this document.** It records
what this machine supports today, which apps should be confined, and the order
to roll confinement out without silently breaking the desktop.

Audited 2026-12-04 on Arch Linux / Hyprland (Wayland) / systemd-boot.

## 1. Current state

| Item | Finding |
| --- | --- |
| Kernel | 7.3.4-arch1-1, `CONFIG_SECURITY_APPARMOR=y` (built in) |
| Active LSMs | `capability,landlock,lockdown,yama,bpf` — AppArmor is **not active** |
| AppArmor userspace | not installed, no profile directory in use |
| Boot | systemd-boot + UKI built by mkinitcpio from `/etc/kernel/cmdline` |
| Secure Boot | enabled (`bootctl` reports "enabled (user)") |
| Landlock | active in the LSM list |
| Bubblewrap | `/usr/bin/bwrap` 0.13.1 available |
| Flatpak | not installed |
| Notable apps | chromium, librewolf, obsidian, discord, libreoffice, audacity, easyeffects, steam, prismlauncher, dolphin, nvim, kitty, gparted |
| Shell | Quickshell (`/usr/bin/quickshell`, reached through `/usr/bin/qs`) |

Consequences:

- AppArmor cannot be turned on at runtime. It needs a kernel command line
  change and a reboot.
- Until that reboot, use `bubblewrap` wrappers and the existing browser
  sandboxes for immediate containment.
- Landlock is already active at the kernel level, but no user-facing wrapper
  (`landlock-restrict`, `landrun`, …) is installed, so it is not applied to
  desktop apps yet.

## 2. Goals and non-goals

Goals:

- Prevent a compromised user app from reading `~/.ssh`, `~/.gnupg`, browser
  cookie databases, password-store, other apps' config, or the whole home
  directory.
- Let each app write only its own state/cache plus the user-selected document
  folder (normally `~/Downloads` or a project directory).
- Deny unexpected capabilities (raw sockets, mounts, ptrace, kernel modules)
  and network families an app does not need.
- Make every denial legible: a broken app must say which path/operation it
  wanted and which rule would grant it.

Non-goals:

- Confining Hyprland, Xwayland, the portals, the keyring or PipeWire. These are
  trusted plumbing with broad legitimate access; confine their *clients*, not
  the services.
- Protecting against root, kernel bugs, or physical access.
- Replacing Chromium's own sandbox or the browser's site isolation.
- Network egress filtering by IP or domain. AppArmor only understands address
  families/socket types, not destinations.

## 3. Why AppArmor is only one layer

| Layer | What it gives | Limits |
| --- | --- | --- |
| AppArmor | Path-based mandatory access control, capability and network-family rules, D-Bus mediation, per-profile modes | Path aliases/hardlinks, no destination filtering, profiles attach to executables |
| Landlock | Unprivileged filesystem/network scoping applied by the process itself | Needs a launcher/wrapper; rules are inherited and cannot be widened |
| Bubblewrap | Namespaces, private `/tmp`, bind-mounted home, network namespace | Needs per-app wrappers; portals/X11 gaps |
| systemd sandboxing | `ProtectHome`, `ProtectSystem`, `PrivateTmp`, syscall filters for services | Only covers systemd units, not apps started by Hyprland |
| Flatpak + portals | Strongest practical desktop sandbox, user-facing permissions | Migration cost; Flatpak not installed here |
| Browser sandbox | seccomp + user namespaces inside Chromium/LibreWolf | Renderer escapes are still possible |

The plan uses AppArmor as the baseline for native apps, bwrap for high-risk
apps that need a private home *now*, and systemd hardening for services we own.

## 4. Enabling AppArmor

Do this in a maintenance window with a known-good fallback boot entry.

1. Install the userspace tools:

   ```sh
   sudo pacman -S apparmor
   ```

2. Append AppArmor to the kernel LSM order in `/etc/kernel/cmdline`:

   ```text
   root=PARTUUID=de470b21-… zswap.enabled=0 rw rootfstype=btrfs lsm=landlock,lockdown,yama,apparmor,bpf
   ```

   - `lsm=` overrides the kernel's built-in `CONFIG_LSM` list. Keep every LSM
     currently active (`landlock`, `lockdown`, `yama`, `bpf`); add `apparmor`
     before `bpf`.
   - If IMA/integrity is wanted later, add `integrity` explicitly; it is not in
     the active list today.
   - `capability` is always first and does not need to be listed.

3. **Secure Boot/UKI caution.** `/etc/kernel/cmdline` is embedded into the UKI
   that mkinitcpio writes. Back up the current UKI, confirm how it is signed,
   then rebuild:

   ```sh
   sudo cp /boot/EFI/Linux/arch-linux.efi /boot/EFI/Linux/arch-linux.efi.bak
   sudo mkinitcpio -P
   ```

   If Secure Boot is not in setup mode, re-sign the new image with the same
   tooling that signed the old one before rebooting. Do not reboot with an
   unsigned replacement while the firmware only trusts the old key.

4. Reboot, then verify:

   ```sh
   cat /sys/kernel/security/lsm        # must contain apparmor
   sudo systemctl enable --now apparmor
   sudo aa-status
   ```

5. Optional, after browsers have been tested: restrict unprivileged user
   namespaces, which closes a common sandbox-escape path:

   ```sh
   sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=1
   ```

   Chromium and Electron apps may need a `userns,` rule or a working profile
   transition; test before making it permanent.

Rollback: remove `apparmor` from `/etc/kernel/cmdline`, rebuild the UKI
(`mkinitcpio -P`), re-sign, reboot. Profiles can also be disabled immediately
with `sudo aa-complain /etc/apparmor.d/<profile>` or by moving the file out of
`/etc/apparmor.d/` and running `sudo apparmor_parser -R`.

## 5. Profile management

- Keep profile sources in this repository under `apparmor/profiles/` and
  install them with `sudo install -m 0644`.
- Name each profile after its executable path (`/usr/bin/chromium`,
  `/usr/bin/librewolf`, …) so it attaches automatically.
- Reuse distro abstractions (`abstractions/base`, `abstractions/audio`,
  `abstractions/fonts`, `abstractions/nameservice`, `abstractions/wayland`,
  `abstractions/dbus-session-strict`) instead of copying path lists.
- Use `#include <local/usr.bin.<name>>` for machine-specific exceptions; never
  edit generated profiles in place.
- Start every new profile in complain mode, run the app's normal workflows,
  then enforce. A profile that has not survived a real workflow is not done.

Example skeleton (not yet tested, so deliberately not installed):

```apparmor
#include <tunables/global>

profile quickshell /usr/bin/quickshell flags=(attach_disconnected,mediate_deleted) {
  #include <abstractions/base>
  #include <abstractions/audio>
  #include <abstractions/fonts>
  #include <abstractions/nameservice>
  #include <abstractions/wayland>

  owner @{HOME}/.config/quickshell/** rwk,
  owner @{HOME}/.cache/quickshell/** rwk,
  owner @{HOME}/.local/bin/qsh rix,
  /usr/bin/{nmcli,bluetoothctl,brightnessctl,pactl,wpctl,hyprctl,hyprsunset,paplay} rix,
  /proc/{stat,meminfo} r,
  /sys/class/backlight/** r,
  /usr/share/sounds/freedesktop/** r,
  /run/user/*/bus rw,
  /run/user/*/pipewire-* rw,
  /run/user/*/wayland-* rw,
  /tmp/qs-finder.sock rw,
  network inet stream,
}
```

## 6. Per-app confinement plan

Order is by risk reduction per unit of breakage. “Mode” is the target after a
complain-mode trial.

| Priority | App | Mode | Must allow (minimum) | Must deny / notes |
| --- | --- | --- | --- | --- |
| 1 | chromium | enforce | `~/.config/chromium/** rwk`, `~/.cache/chromium/** rwk`, `~/Downloads/** rwk`, `~/.pki/** r`, `/usr/lib/chromium/** mr`, `/usr/share/** r`, `/etc/{fonts,ssl}/** r`, Wayland + PipeWire sockets, `/dev/dri/** rw`, `network inet/inet6 stream`, Chromium's `/tmp` dirs | No `~/.ssh`, `~/.gnupg`, other app configs, Documents, removable media. Keep the built-in sandbox; never add `--no-sandbox`. |
| 1 | librewolf | enforce | Same shape as Chromium with `~/.librewolf/**`, `~/.cache/librewolf/**` | Same exclusions. Firefox/LibreWolf cache and profile must stay writable. |
| 2 | obsidian | enforce | Vault directory (replace with the real path) `rwk`, `~/.config/obsidian/** rwk`, `~/.cache/obsidian/** rwk`, `~/.config/obsidian` fonts, Wayland, GPU, `network inet stream` | No home-wide read. Electron needs `/dev/shm` and `/proc` reads; add only what the denial log proves. |
| 2 | discord | enforce | `~/.config/discord/** rwk`, `~/.cache/discord/** rwk`, `~/Downloads/** rwk`, PipeWire (mic), notification D-Bus, `network inet/inet6 stream`, GPU, Wayland | No Documents, no SSH/GPG, no arbitrary home writes. |
| 3 | libreoffice | enforce | `~/Documents/** rwk`, `~/Downloads/** rwk`, `~/Desktop/** rwk`, `~/.config/libreoffice/** rwk`, fonts, `/usr/lib/libreoffice/** mr` | No network by default; disable macros unless explicitly needed. |
| 3 | audacity | enforce | `~/Music/** rwk`, `~/Documents/** rwk`, PipeWire, `/dev/snd/** rw`, FFmpeg libs | No network; no home-wide read. |
| 3 | easyeffects | enforce | `~/.config/easyeffects/** rwk`, `~/.local/share/easyeffects/** rwk`, PipeWire sockets, DSP plugin dirs | No network, no general home reads. |
| 4 | steam | enforce after trial | `~/.steam/**`, `~/.local/share/Steam/**`, game library dirs, `network`, GPU, audio, controller device nodes | Broad by nature. Keep game libraries on dedicated paths; prefer a bwrap/Flatpak boundary over trying to lock down the whole home. |
| 4 | prismlauncher | enforce after trial | `~/.local/share/PrismLauncher/** rwk`, `~/.config/PrismLauncher/** rwk`, Java runtimes, `network`, GPU, audio | Same reasoning as Steam; allow only the chosen instance directory. |
| 5 | nvim | complain, then optional enforce | Project roots `rwk`, `~/.config/nvim/** r`, `~/.local/share/nvim/** rwk`, `~/.cache/nvim/** rwk`, language-server executables | Neovim spawns arbitrary LSP/formatters. Use `px` transitions or leave it unconfined; a half-profile breaks plugins silently. |
| 5 | dolphin | unconfined (portal policy) | Read access to mounts, portal-mediated writes | A file manager exists to browse files; an AppArmor profile either mirrors the home or breaks the tool. Rely on portals and explicit mount prompts. |
| 5 | gparted | no profile | Must run through `pkexec`; polkit controls elevation | Do not grant broad block-device access to a user-session profile. |
| — | kitty / terminals | unconfined parent | Full home read, network, exec | Children inherit the profile. Confine launched apps with `px` wrappers, not the terminal. |
| — | Hyprland, Xwayland, portals, keyring, PipeWire/WirePlumber | unconfined | — | Harden the D-Bus policy and portal configuration instead. |

Apps not listed should stay unconfined until someone writes a profile and runs
the complain-mode workflow. Do not mass-load untested profiles.

## 7. Diagnosing denials (the “broken app says why” rule)

Every denial must produce a concrete instruction, not a shrug. Use:

```sh
just aa-denials 30          # or: ./bin/aa-denials 30
```

The helper reads `journalctl -k` (or `AA_DENIALS_LOG=<file>`), prints each
denial with profile/operation/path/mask, and emits the smallest candidate rule,
for example:

```text
profile=chromium op=open comm=chromium path=/home/ashe/.ssh/id_rsa mask=r
  "/home/ashe/.ssh/id_rsa" r,
profile=discord op=connect comm=discord mask=connect
  network inet stream,
```

Workflow for a broken app:

1. `sudo aa-complain /etc/apparmor.d/usr.bin.<app>`.
2. Reproduce the failure.
3. Run `just aa-denials 10`; read the profile/operation.
4. Add only the rules the log proves, with a reason comment.
5. Reload: `sudo apparmor_parser -r /etc/apparmor.d/usr.bin.<app>`.
6. Retest, then `sudo aa-enforce …`.
7. Record any permanent exception in `apparmor/EXCEPTIONS.md` with the why.

Never resolve a denial with a blanket `/** rw` or `network,` rule. If a rule
would expose `~/.ssh`, `~/.gnupg`, the keyring, or another app's profile, stop
and re-evaluate the app's design (portal, Flatpak, bwrap) instead.

## 8. Immediate, no-reboot option: bwrap wrappers

AppArmor needs a reboot, but bwrap is already installed. For the highest-risk
apps, a wrapper can bind only the needed directories and a private `/tmp`:

```sh
bwrap \
  --unshare-all --share-net \
  --ro-bind /usr /usr --ro-bind /etc /etc \
  --bind "$HOME/.config/chromium" "$HOME/.config/chromium" \
  --bind "$HOME/.cache/chromium" "$HOME/.cache/chromium" \
  --bind "$HOME/Downloads" "$HOME/Downloads" \
  --ro-bind "$HOME/.pki" "$HOME/.pki" \
  --dev /dev --proc /proc --tmpfs /tmp \
  --bind /run/user/1000 /run/user/1000 \
  chromium
```

Caveats: Xwayland, the portal document store, notifications, GPU drivers and
PipeWire need explicit binds or portals; test each workflow. A broken bwrap
wrapper fails at launch with the missing mount, which is the same
“say why” property we want from AppArmor.

## 9. Rollout checklist

1. [ ] Confirm Secure Boot signing path and create a fallback UKI copy.
2. [ ] Install `apparmor`, add `apparmor` to the LSM order, rebuild/sign, reboot.
3. [ ] Verify `aa-status` and that the desktop still boots normally.
4. [ ] Write Chromium and LibreWolf profiles; run in complain mode for one day.
5. [ ] Triage denials with `just aa-denials`; enforce.
6. [ ] Repeat for Obsidian and Discord.
7. [ ] Decide whether LibreOffice/Audacity/EasyEffects are worth profiling;
       they are lower risk and heavily document-driven.
8. [ ] Write the nvim/terminal policy (likely “unconfined, use px wrappers”).
9. [ ] Add a boot-time smoke test: `aa-status --enforced` plus one browser
       launch per session.
10. [ ] Document every exception; review after package upgrades that move
        binaries or helper paths.

## 10. Open questions

- Where are the real Obsidian vaults and game libraries? Profiles must name
  exact paths, not guesses.
- Is Flatpak acceptable for Discord/Steam later? It would replace several
  fragile AppArmor rules with portal permissions.
- Does Secure Boot signing use `sbctl`, `sbsign`, or firmware setup mode? This
  determines whether `mkinitcpio -P` is enough or needs a signing step.
- Should `kernel.apparmor_restrict_unprivileged_userns=1` be enabled? It
  strengthens the browser sandbox boundary but may break Electron apps.
