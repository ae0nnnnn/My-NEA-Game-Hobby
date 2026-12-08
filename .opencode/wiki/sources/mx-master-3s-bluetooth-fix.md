# MX Master 3S Bluetooth Fix - Arch + Intel AX201

Date: 2026-09-15
Device: Logitech MX Master 3S `D2:5D:39:58:A5:8A` (slot 1, random BLE MAC)
Host: Arch, BlueZ 5.87-2, Intel AX201 Bluetooth `8087:0026`, no TLP/powertop, power-profiles-daemon running
Connection: Bluetooth only (Bolt receiver lost). No dual-boot.

## Problem
Mouse sleeps by design (firmware, cannot be disabled). On wake, BlueZ failed to auto-reconnect, forcing manual re-pair every time.

Sleep cannot be disabled on MX Master 3S - not in Options+, not in Solaar. Fix is to make wake/reconnect reliable.

## Root causes found
1. `Trusted: no` in BlueZ - blocked auto-reconnect after idle
2. USB autosuspend: `/sys/bus/usb/devices/3-14/power/control = auto` - kernel suspends AX201 adapter itself
3. Driver autosuspend: `/sys/module/btusb/parameters/enable_autosuspend = Y`
4. `FastConnectable` commented out (default false) in `/etc/bluetooth/main.conf` - slow BLE reconnect scans
5. Low battery at time of fix: 20% - makes BLE wake flaky

## Fixes applied
### 1. Trust device
```
bluetoothctl trust D2:5D:39:58:A5:8A
bluetoothctl info D2:5D:39:58:A5:8A | grep Trusted
# expect Trusted: yes
```

### 2. Disable USB autosuspend for AX201
File: `/etc/udev/rules.d/52-btusb-ax201.rules`
```
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="8087", ATTR{idProduct}=="0026", ATTR{power/control}="on"
```
Apply:
```
sudo udevadm control --reload-rules
sudo udevadm trigger --action=add -s usb -a idVendor=8087 -a idProduct=0026
# verify: cat /sys/bus/usb/devices/3-14/power/control -> on (after reboot, bus ID may change)
```
Note: trigger must use `--action=add` because rule matches `ACTION=="add"`. Default trigger is `change` and will not fire.

### 3. Disable btusb driver autosuspend
File: `/etc/modprobe.d/btusb.conf`
```
options btusb enable_autosuspend=0
```
Takes effect after reboot. Verify: `cat /sys/module/btusb/parameters/enable_autosuspend -> N`

### 4. BlueZ fast reconnect
File: `/etc/bluetooth/main.conf` under `[General]`
```
ControllerMode = dual
FastConnectable = true
AutoEnable=true
```
Restart/reboot to apply: `sudo systemctl restart bluetooth` or reboot.

## Reboot + test procedure
1. Reboot
2. Verify:
```
cat /sys/bus/usb/devices/3-14/power/control # on
cat /sys/module/btusb/parameters/enable_autosuspend # N
bluetoothctl info D2:5D:39:58:A5:8A | grep -e Trusted -e Connected
```
3. Let mouse sleep 10-15 min, single click, wait 1-2 sec. Should reconnect with no re-pair.
4. Do NOT long-press Easy-Switch button - that enters pairing mode with new random MAC and invalidates bonding. Stay on slot 1.

## Gotchas
- Each Easy-Switch slot 1/2/3 is a different BLE MAC/pairing. Pick one and stay on it.
- Charge mouse - was 20% during fix.
- `ControllerMode` must stay `dual` for BLE. Do not set to `bredr`.
- If bus ID changes after reboot, re-find AX201 with `lsusb | grep 8087:0026` and check new `/sys/bus/usb/devices/*/power/control`.

## Fallback
Buy replacement Logi Bolt receiver (~$15). MX Master 3S is Bolt-compatible. Pair via Solaar, ditch Bluetooth entirely. Use Bolt for one machine + Bluetooth for another if needed.
