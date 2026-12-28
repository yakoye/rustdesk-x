#!/bin/bash
set -euo pipefail
if [ "$(/usr/bin/id -u)" != 0 ]; then
  echo 'Run this uninstall script with sudo.' >&2
  exit 1
fi
uid="$(/usr/bin/stat -f %u /dev/console)"
label="gui/$uid/com.rustdesk.headless-display"
if /bin/launchctl print "$label" >/dev/null 2>&1; then
  /bin/launchctl bootout "$label"
fi
# Only the three files owned by this package are removed. User config is retained.
/bin/rm -f /Library/LaunchAgents/com.rustdesk.headless-display.plist
/bin/rm -f '/Library/Application Support/RustDeskHeadless/rustdesk-headless-display'
/bin/rm -f '/Library/Application Support/RustDeskHeadless/uninstall.sh'
/bin/rmdir '/Library/Application Support/RustDeskHeadless'
/usr/sbin/pkgutil --forget com.rustdesk.headless-display
