# Sudo Faillock - Disabled for Sudo

> **Date:** 2026-09-09
> **Tags:** linux, arch, pam, faillock, sudo
> **Context:** User kept hitting faillock lockouts on `sudo` (3 fails = 10min lock). Asked to "just turn it off lowkey" for sudo.

## TL;DR

`sudo` no longer triggers `pam_faillock`. `login`/`su` still do. Tally cleared. Revert is one `cp`.

---

## Diagnosis at time of fix

- Arch Linux, `pam_faillock` via `/etc/pam.d/system-auth:1,4,7` (`preauth` / `authfail` / `authsucc`)
- `/etc/pam.d/sudo:1` was `auth include system-auth` → so `sudo` *was* counting fails. `faillock --user aeon` showed 3x `SVC sudo Valid` at `17:22:33-36`
- `/etc/security/faillock.conf` was all defaults (commented): `deny=3`, `fail_interval=900`, `unlock_time=600`, no `even_deny_root`
- User sitting at 3 fails, one more bad password = locked.

User decision: disable faillock **for `sudo` only**, keep it for other services.

## Fix applied

### 1. `/etc/pam.d/sudo` — replaced with custom auth stack without faillock

Backup: `/tmp/sudo.pam.bak` (original: `auth include system-auth`)

New file:
```
#%PAM-1.0
# CUSTOM: faillock disabled for sudo - auth stack without pam_faillock
auth        sufficient   pam_unix.so try_first_pass nullok
auth        optional     pam_systemd_home.so
auth        optional     pam_permit.so
auth        required     pam_env.so

account     include      system-auth
session     include      system-auth
session     optional     pam_systemd.so class=none
```

Why: mirrors `system-auth` auth without the 3 `pam_faillock.so` lines. `account`/`session` still `include system-auth` so nothing else breaks.

Verification:
- `grep pam_faillock.so /etc/pam.d/sudo` → 0 hits (only comment remains)
- `grep faillock /etc/pam.d/system-auth` → still 3 lines + comment → other services still protected

### 2. Reset tally

```bash
faillock --user aeon --reset
# was 192 bytes (3 entries) → 0 bytes → then 64 bytes (1 entry from failed `sudo -S` test) → reset again → 0 bytes
```

Verified: `faillock --user aeon` empty, `ls -l /var/run/faillock/aeon` = 0 bytes, `sudo -v` no longer increments tally.

## How to reference when ranting

If `sudo` says "account locked" or `faillock` shows entries again:
- This fix means `sudo` *should not* lock. If it does, `/etc/pam.d/sudo` was overwritten (e.g., by `pambase` update). Check `cat /etc/pam.d/sudo` — it should start with `# CUSTOM: faillock disabled`.
- To check: `faillock --user aeon` and `grep pam_faillock /etc/pam.d/sudo`
- Tally lives in `/var/run/faillock/aeon`

## Revert

```bash
sudo cp /tmp/sudo.pam.bak /etc/pam.d/sudo
sudo faillock --user aeon --reset
```

To re-tune instead of disable (alternative not taken): edit `/etc/security/faillock.conf` with `deny=5`, `unlock_time=900`, `even_deny_root`.

## Re-tune option (if you change your mind)

Uncomment in `/etc/security/faillock.conf`:
```
deny = 5
fail_interval = 900
unlock_time = 900
even_deny_root
```
Then restore sudo to `include system-auth`.

---
*Written by Luna — so next time you complain about sudo being broken we have receipts.*
