#!/bin/bash
# Entrypoint of the Lambda MicroVM test image. The agent answers the hooks at once; the simulator is set up and booted
# beside it, so the memory snapshot AWS takes when /ready answers 200 holds the running device.
#   WARM_APPS     apps to open once before the snapshot (names openapp.sh knows)
#   TEST_APP_URL  a zip with an arm64 simulator .app to install before the snapshot
#   LOCK_MB       most file pages to lock into memory; LEAVE_MB of available memory is always left
export HOME=/root USER=root PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
(
  trap '[ -e /booted ] || touch /failed' EXIT
  set -e
  curl -fsSL https://stupidsim-store.stupidtech.net/cloud-setup.sh | bash
  if [ -n "${TEST_APP_URL:-}" ]; then
    mkdir -p /apps; curl -fsSL --retry 3 -o /apps/app.zip "$TEST_APP_URL"
    python3 -m zipfile -e /apps/app.zip /apps; chmod -R a+rX /apps; chmod a+x /apps/*.app/*
  fi
  # Forget what setup wrote, so that what is resident later is what the device really read
  sync; echo 3 > /proc/sys/vm/drop_caches
  stupidsim-linux boot
  for i in $(seq 60); do stupidsim ui-tree 2>/dev/null | grep -q Settings && break; sleep 1; done
  stupidsim ui-tree | grep -q Settings
  if [ -n "${TEST_APP_URL:-}" ]; then
    X86SIM_DEVICE=$(ls -d /root/.local/share/x86sim/var/device-a64-agent) /root/.local/share/stupidsim/x86sim/AppRun x86sim install /apps/*.app
    # x86Sim now translates the app in the background, in up to 4 GB of memory, and writes a new image of all its
    # code. A snapshot taken meanwhile resumes that in every copy. Let it end, then reboot onto the new image.
    draining(){ for q in $(pgrep -f 'x86sim aot .*app drain'); do grep -q '^State:.Z' /proc/$q/status 2>/dev/null || return 0; done; return 1; }
    sleep 5; n=0; while draining; do n=$((n + 1)); [ $n -gt 200 ] && { echo "translation did not end"; exit 1; }; sleep 3; done
    echo "translation ended after $((n * 3 + 5)) s"; tail -1 /root/.cache/x86sim/jc-*/aot/queue.log
    stupidsim-linux shutdown; sync; echo 3 > /proc/sys/vm/drop_caches; stupidsim-linux boot
    for i in $(seq 60); do stupidsim ui-tree 2>/dev/null | grep -q Settings && break; sleep 1; done
  fi
  OPEN_LIMIT=240 bash /openapp.sh ${WARM_APPS:-settings} | tee /warm.log
  if grep -q failed /warm.log; then cat /tmp/tree; exit 1; fi
  sleep 3; stupidsim screenshot /tmp/ready.png; test -s /tmp/ready.png
  free -m
  cap=$(( $(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo) - ${LEAVE_MB:-1200} ))
  [ "$cap" -gt "${LOCK_MB:-3600}" ] && cap=${LOCK_MB:-3600}
  setsid python3 /lockcache.py "$cap" /locked /opt/x86sim /root/.local/share/stupidsim /root/.local/share/x86sim \
    /root/.cache /usr/local /usr/bin /usr/lib /tmp > /lock.log 2>&1 < /dev/null &
  for i in $(seq 180); do [ -e /locked ] && break; sleep 1; done; cat /lock.log; [ -e /locked ]
  if [ -n "${TEST_APP_URL:-}" ] && draining; then echo 'translating again'; exit 1; fi
  sync; free -m
  touch /booted
) > /boot.log 2>&1 < /dev/null &
( for i in $(seq 900); do [ -e /booted ] || [ -e /failed ] && break; sleep 2; done; cat /boot.log ) &
exec python3 /agent.py
