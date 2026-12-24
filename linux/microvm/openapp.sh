#!/bin/bash
# openapp.sh APP...: opens each app from the home screen and waits until its own content is in the accessibility tree.
# Prints "APP tap TIME" and "APP open TIME TAPS" (or "APP failed"), then goes home.
export HOME=/root; cd /tmp
# an install leaves the home screen on the new app's page, so go back to the first one
page1(){ for i in 1 2 3; do stupidsim ui-tree 2>/dev/null | grep -q 'id=Settings ' && return; stupidsim home-swipe >/dev/null 2>&1; sleep 1; done; }
page2(){ stupidsim swipe --from 0.85,0.5 --to 0.1,0.5 >/dev/null 2>&1; sleep 1; }
for app in "$@"; do
  page1
  case $app in
    settings) icon=Settings; want='id=com.apple.settings.general';;
    safari) icon=Safari; want='id=TabBarItemTitle';;
    catalog) icon=UIKitCatalog; want='ButtonViewController'; page2;;
  esac
  taps=0; echo "$app tap $(date +%s.%N)"; limit=$(( $(date +%s) + ${OPEN_LIMIT:-150} )); ok=
  while [ -z "$ok" ] && [ "$(date +%s)" -lt $limit ]; do
    # a tap the device did not take is sent again, and counted
    if stupidsim tap --label $icon >/dev/null 2>&1; then sent=1; else sent=; fi; taps=$((taps+1))
    again=$(( $(date +%s) + 25 ))
    while [ "$(date +%s)" -lt $again ]; do
      stupidsim ui-tree > /tmp/tree 2>&1; grep -q -- "$want" /tmp/tree && { ok=1; break; }
      [ -z "$sent" ] && { if [ $app = catalog ]; then grep -q UIKitCatalog /tmp/tree || page2; else page1; fi; break; }; sleep .1
    done
  done
  [ -n "$ok" ] && echo "$app open $(date +%s.%N) $taps" || echo "$app failed $(date +%s.%N) $taps"
  [ -n "${SHOTS:-}" ] && { sleep 1; stupidsim screenshot /tmp/$app.png >/dev/null; cp /tmp/tree /tmp/$app.tree; }
  stupidsim home-swipe >/dev/null 2>&1; sleep 2
done
echo finished
