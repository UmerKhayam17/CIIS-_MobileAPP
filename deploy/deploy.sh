#!/usr/bin/env bash
# Pull the latest app code and publish it.
#   deploy.sh         publish an auto-update (JS/screens/text changes)
#   deploy.sh --apk   also build, sign and publish a new APK (native changes)
set -euo pipefail
source /etc/ciis-mobile.env
export ANDROID_HOME ANDROID_SDK_ROOT="$ANDROID_HOME" EXPO_PUBLIC_API_BASE_URL NODE_ENV=production

BUILD_APK=0
[ "${1:-}" = "--apk" ] && BUILD_APK=1

cd "$APP_DIR"
echo "== git pull ($BRANCH) =="
git checkout -q "$BRANCH"
git pull --ff-only origin "$BRANCH"
git log -1 --format='%h %s'
# The pull may have changed this script; bash would keep running the old copy. Restart once.
if [ -z "${CIIS_DEPLOY_REEXEC:-}" ]; then
  CIIS_DEPLOY_REEXEC=1 exec bash "$APP_DIR/deploy/deploy.sh" "$@"
fi

echo "== install =="
npm ci --no-audit --no-fund --loglevel=error

# runtimeVersion uses the "appVersion" policy, so it equals expo.version.
RUNTIME=$(node -p "const e=require('./app.json').expo; typeof e.runtimeVersion==='string' ? e.runtimeVersion : e.version")
echo "runtime version: $RUNTIME"

if [ "$BUILD_APK" = 1 ]; then
  echo "== build APK =="
  npx expo prebuild -p android --clean --no-install
  (cd android && ./gradlew assembleRelease --no-daemon -q)
  BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
  # Keystore and key share one password (env source can be read twice, a file can't).
  CIIS_KS_PASS=$(cat "$KEYSTORE_PASSWORD_FILE") "$BT/apksigner" sign \
    --ks "$KEYSTORE" --ks-key-alias "$KEYSTORE_ALIAS" \
    --ks-pass env:CIIS_KS_PASS --key-pass env:CIIS_KS_PASS \
    --out /tmp/ciis-staff.apk android/app/build/outputs/apk/release/app-release.apk
  "$BT/apksigner" verify /tmp/ciis-staff.apk
  install -m 644 /tmp/ciis-staff.apk "$DOWNLOADS_DIR/ciis-staff.apk"
  rm -f /tmp/ciis-staff.apk
  # Installed apps read this on open and offer the download when this version is newer than theirs.
  printf '{"version":"%s","url":"%s/downloads/ciis-staff.apk","built_at":"%s"}\n' \
    "$RUNTIME" "$PUBLIC_URL" "$(date -u +%FT%TZ)" > "$DOWNLOADS_DIR/version.json"
  chmod 644 "$DOWNLOADS_DIR/version.json"
  echo "APK: $PUBLIC_URL/downloads/ciis-staff.apk (version $RUNTIME)"
fi

echo "== publish website =="
WEB_DIR="${WEB_DIR:-/var/www/ciis-web}"
rm -rf dist-web
npx expo export -p web --output-dir dist-web
# Swap in the new build in one step so visitors never see a half-copied site.
rm -rf "$WEB_DIR.new" && cp -r dist-web "$WEB_DIR.new"
rm -rf "$WEB_DIR.old" && { [ -d "$WEB_DIR" ] && mv "$WEB_DIR" "$WEB_DIR.old" || true; }
mv "$WEB_DIR.new" "$WEB_DIR"
echo "website: $WEB_DIR"

echo "== publish update =="
rm -rf dist
npx expo export -p android --output-dir dist
DEST="$UPDATES_SERVER_DIR/updates/$RUNTIME/$(date +%s)"
mkdir -p "$DEST"
cp -r dist/. "$DEST/"
npx expo config --json --type public > "$DEST/expoConfig.json"
echo "published: $DEST"

echo "== check =="
curl -s -o /dev/null -w "manifest: %{http_code}\n" \
  -H "expo-runtime-version: $RUNTIME" -H "expo-platform: android" -H "expo-protocol-version: 1" \
  "$PUBLIC_URL/updates/api/manifest"
