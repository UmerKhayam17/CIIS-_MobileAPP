#!/usr/bin/env bash
# One-time setup of the CIIS Mobile deployment on the .138 server. Safe to re-run.
# Needs: this repo at $APP_DIR, /etc/ciis-mobile.env, keys in /root/ciis-keys.
set -euo pipefail
source /etc/ciis-mobile.env

echo "== packages =="
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq openjdk-17-jdk-headless unzip >/dev/null

echo "== Android SDK ($ANDROID_HOME) =="
if [ ! -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]; then
  tmp=$(mktemp -d)
  curl -fsSLo "$tmp/cmdtools.zip" https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip
  unzip -q "$tmp/cmdtools.zip" -d "$tmp"
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  rm -rf "$ANDROID_HOME/cmdline-tools/latest"
  mv "$tmp/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
  rm -rf "$tmp"
fi
SDKM="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$SDKM" --sdk_root="$ANDROID_HOME" --licenses >/dev/null || true
"$SDKM" --sdk_root="$ANDROID_HOME" "platform-tools" >/dev/null

echo "== update server =="
SERVER_ROOT=$(dirname "$UPDATES_SERVER_DIR")
if [ ! -d "$SERVER_ROOT/.git" ]; then
  git clone --depth 1 https://github.com/expo/custom-expo-updates-server.git "$SERVER_ROOT"
fi
cd "$UPDATES_SERVER_DIR"
npm install --no-audit --no-fund --loglevel=error
npm run build >/dev/null
mkdir -p updates
install -m 644 "$APP_DIR/deploy/ciis-updates.service" /etc/systemd/system/ciis-updates.service
systemctl daemon-reload
systemctl enable --now ciis-updates
systemctl restart ciis-updates

echo "== nginx =="
mkdir -p "$DOWNLOADS_DIR"
install -m 644 "$APP_DIR/deploy/nginx-ciis-mobile.conf" /etc/nginx/snippets/ciis-mobile.conf
SITE=/etc/nginx/sites-enabled/mobileApp
if ! grep -q 'snippets/ciis-mobile.conf' "$SITE"; then
  backup="/root/mobileApp.nginx.bak.$(date +%s)"
  cp "$SITE" "$backup"
  # Add the include just before the first HTTPS listen line (inside the 443 server block).
  sed -i '0,/listen \[::\]:443 ssl/{s//include \/etc\/nginx\/snippets\/ciis-mobile.conf;\n    &/}' "$SITE"
  if ! nginx -t 2>/dev/null; then
    cp "$backup" "$SITE"
    echo "nginx config test failed - restored $backup" >&2
    exit 1
  fi
  echo "nginx site updated (backup: $backup)"
fi

# Serve this app's web build at / instead of the old staff PWA (kept in /var/www/mobileApp).
WEB_DIR="${WEB_DIR:-/var/www/ciis-web}"
if grep -q 'root /var/www/mobileApp/dist;' "$SITE"; then
  if [ -f "$WEB_DIR/index.html" ]; then
    backup="/root/mobileApp.nginx.bak.$(date +%s)"
    cp "$SITE" "$backup"
    sed -i "s#root /var/www/mobileApp/dist;#root $WEB_DIR;#" "$SITE"
    if ! nginx -t 2>/dev/null; then
      cp "$backup" "$SITE"
      echo "nginx config test failed - restored $backup" >&2
      exit 1
    fi
    echo "site root switched to $WEB_DIR (backup: $backup)"
  else
    echo "web build not found in $WEB_DIR yet - run deploy.sh first, then re-run this script"
  fi
fi
nginx -t && systemctl reload nginx

echo "== done =="
systemctl is-active ciis-updates
