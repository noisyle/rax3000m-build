#!/bin/sh
# K2P ShellCrash boot-race fix kit v2 (2026-12-04)
#
# Problem: boot with WAN not ready (cable plugged after power-on, or slow PPPoE
#   dial) -> S99shellcrash check_network fails fast (~2 min futile pings) ->
#   exit 1 -> no procd instance -> service never starts; nothing retries when
#   WAN arrives later. PPPoE dialing is slower than dhcp, so this hits
#   reliably on every reboot after switching to PPPoE.
#
# Fix (v2, validated by two real reboot tests):
#   1) /etc/init.d/shellcrash start_service(): wait for WAN (ping 223.5.5.5,
#      up to 180s) + pidof idempotency guard + writes /var/lock/sc.s99stamp
#      on give-up AND on success (two exits).
#   2) /etc/hotplug.d/iface/99-shellcrash-wan: on wan ifup, start the service
#      ONLY when the stamp exists (= boot rc finished). No stamp = boot window,
#      S99 handles it -- skip to avoid a double-start race with S99.
#      v1 lesson: hotplug without the stamp check raced S99 (bfstart core
#      download takes 20-50s, pidof guard cannot cover it) -> two procd
#      instances -> mihomo port conflict -> both died. Do not remove the
#      stamp check.
#
# Usage (after ShellCrash install; NOT part of firmware image):
#   scp scripts/k2p-shellcrash-bootfix.sh root@<device>:/tmp/
#   ssh root@<device> sh /tmp/k2p-shellcrash-bootfix.sh
# Idempotent: safe to re-run (rebuilds from .bak-bootrace each time).
# Re-run after every ShellCrash upgrade (upgrade rewrites /etc/init.d/shellcrash).
# Docs: docs/k2p-a2-shellcrash-mihomo.md (branch k2p-a2-minimal) section 10.
set -e

INIT=/etc/init.d/shellcrash
HOT=/etc/hotplug.d/iface/99-shellcrash-wan
BAK="$INIT.bak-bootrace"

[ -f "$INIT" ] || { echo "ERROR: $INIT not found - install ShellCrash first"; exit 1; }

# 0) keep pristine installer copy (first run only)
[ -f "$BAK" ] || cp "$INIT" "$BAK"

# 1) always rebuild patched init.d from the pristine backup (idempotency)
cp "$BAK" "$INIT"

# 2) block A: guard + wait-for-WAN + stamp on give-up, after start_service() {
cat > /tmp/blockA.$$.txt <<'AEOF'
	# BEGIN boot-race fix v2 20261204: wait for WAN + idempotency
	pidof CrashCore >/dev/null 2>&1 && return 0
	mkdir -p /var/lock 2>/dev/null
	_i=0
	while [ $_i -lt 60 ]; do
		ping -c 1 -W 2 223.5.5.5 >/dev/null 2>&1 && break
		_i=$((_i+1))
		sleep 3
	done
	if [ $_i -ge 60 ]; then
		logger -t shellcrash "WAN not ready after 180s, skip autostart; hotplug will retry on wan ifup"
		date +%s > /var/lock/sc.s99stamp 2>/dev/null
		return 1
	fi
	# END boot-race fix v2
AEOF
sed -i "/^start_service() {\$/r /tmp/blockA.$$.txt" "$INIT"

# 3) block B: stamp on success, right after afstart fire-and-forget line
cat > /tmp/blockB.$$.txt <<'BEOF'
			date +%s > /var/lock/sc.s99stamp 2>/dev/null
BEOF
sed -i "/starts\/afstart.sh &\$/r /tmp/blockB.$$.txt" "$INIT"

# 4) hotplug hook (stamp-gated)
cat > "$HOT" <<'HEOF'
#!/bin/sh
# ShellCrash boot-race fix v2 20261204: start on wan ifup only AFTER boot rc done.
# No stamp = boot window, S99 start_service handles it (skip avoids double-start race).
[ "$ACTION" = "ifup" ] || exit 0
[ "$INTERFACE" = "wan" ] || exit 0
sleep 3
pidof CrashCore >/dev/null 2>&1 && exit 0
[ -f /var/lock/sc.s99stamp ] || exit 0
logger -t shellcrash-hotplug "wan ifup after boot, starting shellcrash"
( /etc/init.d/shellcrash start >/dev/null 2>&1 & )
HEOF

# 5) verify + report
sh -n "$INIT"
sh -n "$HOT"
rm -f /tmp/blockA.$$.txt /tmp/blockB.$$.txt
echo "OK: patch applied (init.d + hotplug), syntax check passed."
echo "Verify after reboot: pidof CrashCore; logread | grep shellcrash"
echo "Rollback: cp $BAK $INIT && rm -f $HOT"
