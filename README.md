# OpenWrt Builder for GL.iNet Beryl AX / GL-MT3000

This repository builds a reproducible vanilla OpenWrt image for the
GL.iNet Beryl AX / GL-MT3000 travel router.

The Beryl AX is a fantastic little machine: compact, powerful, USB-C
powered, Wi-Fi 6 capable, and equipped with useful travel-router hardware
such as dual Ethernet ports and USB 3.0. It is exactly the kind of device
that deserves a long, useful life beyond the default vendor firmware.

## Why this project exists

GL.iNet’s firmware is convenient and beginner-friendly, but it is also a
vendor-custom OpenWrt distribution. For my own travel-router setup, I want
something closer to upstream OpenWrt:

- reproducible firmware builds;
- fewer vendor-specific components;
- a clean LuCI/OpenWrt experience;
- packages selected for my own use case;
- easier auditing and long-term maintenance;
- built-in support for my travel setup, including an external USB Wi-Fi
  adapter for better upstream reception.

This project is not meant to criticize the Beryl AX hardware. Quite the
opposite: the GL-MT3000 is a great small router, and this repository exists
because I want to keep using it with a clean, maintainable OpenWrt image.

## Target use case

My main use case is travel networking:

- use the Beryl AX as a secure personal router;
- connect the router to hotel, Airbnb, café, or hotspot Wi-Fi;
- use an external USB Wi-Fi adapter, such as the Alfa AWUS036ACM, as the
  upstream/client radio;
- keep the internal Wi-Fi radios for my own trusted devices;
- manage roaming and captive-portal-style uplinks with OpenWrt packages
  such as Travelmate;
- optionally run WireGuard or another VPN client on the router.

## What this repository builds

The GitHub Actions workflow downloads the official OpenWrt ImageBuilder
for the GL-MT3000 target and produces a custom sysupgrade image with my
preferred packages preinstalled.

The image is intended to include:

- LuCI;
- Travelmate;
- WireGuard support;
- USB utilities;
- USB Wi-Fi drivers for the Alfa AWUS036ACM (MT7612U) and Panda Wireless
  adapters (Ralink rt2800usb, e.g. the PAU09);
- hot-swapping between those adapters: when one is plugged in, a hotplug
  script moves Travelmate's saved uplinks to it (`/usr/sbin/usb-wifi-uplink`,
  also runnable by hand);
- a small first-boot configuration for travel-router defaults;
- UPnP/NAT-PMP (`miniupnpd-nftables`, `luci-app-upnp`) so LAN clients can ask
  for a port mapping instead of configuring one by hand, for P2P apps such as
  RustDesk. Ships **disabled**, same as stock OpenWrt: a LAN device can only
  be reached from the untrusted uplink network after someone turns this on
  (LuCI -> Services -> UPnP, or `uci set upnpd.config.enabled=1`). When on,
  the package's own defaults already apply `secure_mode` (a client can only
  map its own address) and restrict mapped ports to 1024-65535.
  STUN is preconfigured (`stun.l.google.com:19302`): behind a hotel or home
  NAT the uplink address is private, and miniupnpd would otherwise refuse
  every mapping. With STUN it learns the public address and enables
  forwarding only when the outer NAT lets inbound connections through, which
  makes a mapped port reachable from the internet, not just the uplink
  network. It re-checks on every start and uplink address change.
  True full-cone NAT (`kmod-nft-fullcone` / firewall4's `fullcone` option) is
  an ImmortalWrt-only patch set, not available on the stock OpenWrt feed this
  image builds from, so P2P apps fall back to a relay more often than they
  would with it;
- higher UDP conntrack timeouts (`/etc/sysctl.d/90-p2p-conntrack.conf`:
  120s unreplied / 300s established, above stock OpenWrt's own 60s/180s) so
  the first packets of a P2P hole-punch, and long-idle tunnel keepalives,
  don't get dropped from connection tracking before a reply or the next
  keepalive arrives.

## What this project is not

This project does not try to recreate the GL.iNet web interface.

The GL.iNet UI and utilities are tightly coupled to GL.iNet’s own firmware
stack. If you want the GL.iNet web UI, the better option is to use official
GL.iNet firmware. If you want a clean upstream OpenWrt system, this project
takes the vanilla OpenWrt route instead.

## Private site overlay

Deployment-specific config — internal DNS overrides, VPN endpoints, network
secrets — does not belong in this public image, and the **private image is never
built here**. The device build is a single reusable script,
[`scripts/build-image.sh`](scripts/build-image.sh), run by both this repo's CI
and a separate private repo. The private build happens entirely in that private
repo, which consumes this one read-only as a pinned git submodule.

When the `SITE_DIR` environment variable points at a private checkout,
`build-image.sh` merges that overlay on top of the public config before
building. The overlay mirrors this repo's layout:

```
$SITE_DIR/
├── files/                          # same tree shape as ./files, merged on top
│   └── etc/uci-defaults/99-site-*  # first-boot UCI patches (site wins on conflict)
└── packages.site.txt               # optional extra packages, appended to packages.txt
```

With `SITE_DIR` unset — how this repo's CI builds the public release — the merge
is a transparent pass-through and the image is byte-for-byte identical. The merge
logic lives in [`scripts/site-overlay.sh`](scripts/site-overlay.sh) and is shared
by the device build, the QEMU build, and the static validator, so site files and
packages are built and validated exactly like the public ones.

### The private repo

The private repo pins this one as an `upstream/` submodule and carries only the
overlay plus its own build workflow:

```
openwrt-beryl-ax-site/             # private
├── upstream/                      # git submodule -> this repo (pinned SHA)
├── files/...                      # the overlay
├── packages.site.txt              # optional
└── .github/workflows/build.yml    # builds + releases the private image
```

Set it up with:

```sh
git submodule add https://github.com/<you>/openwrt-beryl-ax upstream
```

Its workflow checks out with `submodules: true`, then runs the upstream build
script with `SITE_DIR` pointed at itself — so the private image is built and
released only there:

```sh
SITE_DIR="$GITHUB_WORKSPACE" \
  upstream/scripts/build-image.sh 25.12.4 mediatek/filogic glinet_gl-mt3000 artifacts
```

Bump to a newer public build by updating the submodule pointer
(`cd upstream && git pull`, then commit).

## Wi-Fi defaults

On first boot the internal Wi-Fi is enabled automatically and **reuses your
device's factory credentials**, so the network name and password printed on
the bottom label keep working:

- the SSID is rebuilt as `GL-MT3000-XXX` (the suffix is derived from the
  device MAC, matching the label);
- the Wi-Fi key is read at boot from the read-only `Factory` flash partition,
  which survives flashing — the key is never stored in this repository.

Security is hardened compared to the vendor defaults: WPA3/WPA2 mixed
(SAE) encryption and WPS disabled. No regulatory country is set, so set
your Wi-Fi country in LuCI per location. You can of course change the SSID
and password afterwards in LuCI.

## Fan control

The Beryl AX ships with a small vendor daemon (`gl_fan`) that drives the
fan with a PID loop. Vanilla OpenWrt does not include it, so this image
provides a clean-room reimplementation in the `gl-fan` package.

It started as a **reverse-engineering of the stock `gl_fan` binary** to
recover the control logic, then the loop was reworked into a standard
positional PID (proportional + anti-windup integral + first-difference
derivative), with the temperature divisor fixed to 1000 for millidegree
thermal sysfs and the output bounded by the cooling device's `max_state`. The
source is compiled from scratch by the OpenWrt SDK during the image build —
no vendor binary is shipped.

**The service is disabled by default.** On stock OpenWrt the kernel thermal
governor (`step_wise`) already drives this fan via the device-tree thermal
zone, so nothing extra is needed. `gl_fan` is provided for anyone who wants
userspace control instead:

- set `option enabled '1'` in `/etc/config/glfan`; the daemon then switches
  `thermal_zone0` to the `user_space` governor on start and restores
  `step_wise` when it exits — including on a crash signal — so the kernel
  always regains control;
- the fan has only 4 speeds (`cooling_device0`, states 0–3), so the defaults
  are a simple proportional curve that ramps above `temperature` — off below
  70 °C, then state 1 @70, 2 @80, 3 @90 °C. Lower `temperature` to spin up
  sooner, raise `proportion` for a steeper ramp (`integration`/`differential`
  default off — the fan is too coarse to benefit).

The `-s` fan-speed readout uses the standard hwmon interface
(`/sys/class/hwmon/hwmon*/fan1_input`). The PWM ceiling prefers the cooling
device's `max_state` and falls back to GL.iNet's `gl_fan_driver` node (absent
upstream), then a constant.

## Flashing note

When migrating from GL.iNet firmware to vanilla OpenWrt, use the OpenWrt
sysupgrade image for the GL-MT3000 and do not keep the old vendor settings.

Always connect by Ethernet while flashing, keep a known-good recovery path,
and make sure you understand the OpenWrt device instructions before writing
firmware to the router.

## Status

Personal project. Use at your own risk.
