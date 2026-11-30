# Deploying CIIS Mobile (self-hosted, no Expo account)

Everything is served from `https://pakistancustomsapp.clickmasters.pk` on the **.138** server:

| Path | What |
|---|---|
| `/api/...` | Django backend on .137 (existing nginx proxy) |
| `/downloads/ciis-staff.apk` | Android app download |
| `/updates/api/manifest` | Auto-update server (Expo Updates protocol, signed) |

## Layout on .138

| Path | Contents |
|---|---|
| `/srv/ciis-mobile/app` | This repo (`git pull` from GitHub with a read-only deploy key) |
| `/srv/ciis-mobile/updates-server` | Expo's open-source update server (systemd `ciis-updates`, 127.0.0.1:3100) |
| `/srv/ciis-mobile/updates-server/expo-updates-server/updates/<runtime>/<timestamp>/` | Published updates |
| `/var/www/ciis-downloads/ciis-staff.apk` | Current APK |
| `/root/ciis-keys/` | APK keystore + password, update-signing private key (never in git) |
| `/etc/ciis-mobile.env` | Settings used by the scripts below |
| `/opt/android-sdk` | Android SDK (for building the APK) |

## One-time setup

```bash
bash /srv/ciis-mobile/app/deploy/setup-server.sh
```

## Every deployment

On your PC: commit and `git push` to `master`. Then on .138:

```bash
/srv/ciis-mobile/app/deploy/deploy.sh          # pull + publish an auto-update (JS changes)
/srv/ciis-mobile/app/deploy/deploy.sh --apk    # also build + publish a new APK (native changes)
```

- **JS / screens / text changes:** `deploy.sh` is enough. Phones pick it up on the next app open and run it on the open after.
- **Native changes** (new native library, permissions, `app.json` native settings, SDK upgrade): bump `version` in `app.json` (e.g. `1.0.1`), then `deploy.sh --apk`. Old APKs keep receiving only updates for their own version.
- **Roll back:** delete the newest folder in `updates/<runtime>/` (or `touch updates/<runtime>/$(date +%s)/rollback` after creating it) — phones go back to the previous update / the embedded one.
