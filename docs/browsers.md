# Browser picker (V1.1)

The welcome app's **Basics** page offers extra browsers, grouped
**Mainstream** and **Privacy-focused**. Everything is opt-in: nothing is
ticked, and nothing is added unless you tick it. Firefox stays on the ISO
because it works in the live session; after another browser installs, you can
tick **Remove Firefox afterwards** (your `~/.mozilla` profile is kept). If the
other browser fails to install, Firefox is kept. With exactly one browser
picked, **Make it my default browser** runs `xdg-settings set
default-web-browser` as you (no root).

Sources checked 15 Nov 2026 (America/Chicago). Only official sources are used:
the browser maker's own RPM repository, Fedora's repos, or Flathub where
Flathub shows the publisher as **verified**.

## Mainstream

| Browser | Helper ID | Package / app ID | Source | Signing key (fingerprint, shipped in `browser-keys/`) |
|---|---|---|---|---|
| Firefox | `browser-firefox` | `firefox` | Fedora repos (on the ISO) | Fedora |
| Google Chrome | `browser-chrome` | `google-chrome-stable` | Google: `https://dl.google.com/linux/chrome/rpm/stable/x86_64` ([Google's Linux repo page](https://www.google.com/linuxrepositories/)) | `EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796` (`linux_signing_key.pub`) |
| Microsoft Edge | `browser-edge` | `microsoft-edge-stable` | Microsoft: `https://packages.microsoft.com/yumrepos/edge` | `BC528686B50D79E339D3721CEB3E94ADBE1229CF` (`microsoft.asc`) |
| Vivaldi | `browser-vivaldi` | `vivaldi-stable` | Vivaldi: `https://repo.vivaldi.com/archive/rpm/$basearch` (same as Vivaldi's `vivaldi-fedora.repo`) | `8D1FA52AEF58A09D889DD4221256C34716BD9233` |
| Opera | `browser-opera` | `opera-stable` | Opera: `https://rpm.opera.com/rpm` | `6C86BE214648376680CA957B11EE8C00B693A745` (2025 archive key) |
| Chromium | `browser-chromium` | `chromium` | Fedora repos (156.0.8078.79 in F45 updates) | Fedora |
| Falkon | `browser-falkon` | `falkon` | Fedora repos (KDE project, 26.08.3) | Fedora |

## Privacy-focused

| Browser | Helper ID | Package / app ID | Source | Notes |
|---|---|---|---|---|
| Brave | `browser-brave` | `brave-browser` | Brave: `https://brave-browser-rpm-release.s3.brave.com/$basearch` | key `DBF1A116C220B8C7164F98230686B78420038257` (`brave-core.asc`) |
| LibreWolf | `browser-librewolf` | `io.gitlab.librewolf-community` | Flathub, verified (LibreWolf Community, GitLab org) | 160.0-1 |
| Mullvad Browser | `browser-mullvad` | `mullvad-browser` | Mullvad: `https://repository.mullvad.net/rpm/stable/$basearch` | key `A1198702FC3E0A09A9AE5B75D5A1D4F266DE8DDF`. Mullvad's Flathub build is **not verified**, so we use Mullvad's own repo. The same repo also carries the Mullvad VPN app; only `mullvad-browser` is installed. |
| Tor Browser | `browser-tor` | `torbrowser-launcher` | Fedora repos (0.3.9) | The launcher downloads Tor Browser from torproject.org and verifies the Tor Project's signature. Not offered as "default browser". |
| Waterfox | `browser-waterfox` | `net.waterfox.waterfox` | Flathub, verified (BrowserWorks, waterfox.net) | 6.7.8 |
| Zen Browser | `browser-zen` | `app.zen_browser.zen` | Flathub, verified (Zen Team, zen-browser.app) | 1.24.2b |
| Floorp | `browser-floorp` | `one.ablaze.floorp` | Flathub, verified (Ablaze, ablaze.one) | 12.21.1 |
| ungoogled-chromium | `browser-ungoogled` | `io.github.ungoogled_software.ungoogled_chromium` | Flathub, verified (ungoogled-software GitHub org) | 157.0.8103.78-1 |

## Not offered, and why

- Chrome, Edge, Vivaldi, Opera, Chromium **on Flathub**: those Flathub builds
  are community wrappers and not verified; the vendor RPM repo (or Fedora) is
  the official source.
- GNOME Web (Epiphany): verified on Flathub but a GNOME app; Falkon is the
  KDE-native lightweight choice. Easy to add later if wanted.
- Opera GX: in Opera's repo (`opera-gx-stable`), left out to keep the list short.

## How the helper installs them

`liberalis-welcome-helper install browser-<name> [...] [remove-firefox]`

- **Vendor repo:** import the shipped key only if its fingerprint matches the
  one hardcoded in the helper, write the vendor's own `.repo` file (same file
  name and repo id the vendor uses, so the browser's own post-install script
  sees it and does not add a duplicate), `gpgcheck=1`, then `dnf install`.
  If the key does not match, nothing is installed.
- **Flathub:** make sure the system Flathub remote exists (Liberalis adds it
  at first boot from the official `flathub.flatpakrepo`), then
  `flatpak install --system flathub <app id>`. Updates come through Discover.
- **Fedora:** plain `dnf install`.
- Each browser is a separate step; one failing does not stop the others.

To stop updates from a vendor repo later: delete its file in
`/etc/yum.repos.d/` (e.g. `google-chrome.repo`), or remove the browser.
