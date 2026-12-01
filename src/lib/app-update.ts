import { Alert, Linking, Platform } from "react-native"
import * as Updates from "expo-updates"
import { UPDATE_ORIGIN } from "../config"

/**
 * Tells the employee when a newer app is available, each time the app is opened.
 *  - New APK (native change): deploy.sh --apk writes /downloads/version.json; if its version is
 *    newer than this install's runtime version, offer to download the APK.
 *  - Auto-update (JS change): download it in the background, then offer to restart into it.
 */

const MIN_GAP_MS = 10 * 60 * 1000
let lastCheck = 0
let checking = false
let prompted = false

type ApkInfo = { version?: string; url?: string; notes?: string }

/** Compare dotted versions numerically: 1.0.10 > 1.0.9. */
export function isNewerVersion(remote: string, local: string): boolean {
  const a = remote.split(".").map((n) => parseInt(n, 10) || 0)
  const b = local.split(".").map((n) => parseInt(n, 10) || 0)
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if ((a[i] ?? 0) !== (b[i] ?? 0)) return (a[i] ?? 0) > (b[i] ?? 0)
  }
  return false
}

async function checkApk(): Promise<boolean> {
  const local = Updates.runtimeVersion
  if (!local) return false
  const res = await fetch(`${UPDATE_ORIGIN}/downloads/version.json?t=${Date.now()}`, {
    headers: { "Cache-Control": "no-cache" },
  })
  if (!res.ok) return false
  const info = (await res.json()) as ApkInfo
  if (!info.version || !isNewerVersion(info.version, local)) return false
  const url = info.url || `${UPDATE_ORIGIN}/downloads/ciis-staff.apk`
  prompted = true
  Alert.alert(
    "New version of CIIS",
    `Version ${info.version} is available (you have ${local}).${info.notes ? `\n\n${info.notes}` : ""}\n\nDownload and install it to keep CIIS working.`,
    [
      { text: "Later", style: "cancel", onPress: () => (prompted = false) },
      { text: "Download", onPress: () => void Linking.openURL(url) },
    ],
  )
  return true
}

async function checkOta(): Promise<void> {
  const check = await Updates.checkForUpdateAsync()
  if (!check.isAvailable) return
  const fetched = await Updates.fetchUpdateAsync()
  if (!fetched.isNew) return
  prompted = true
  Alert.alert("Update ready", "A new update of CIIS has been downloaded. Restart the app to use it.", [
    { text: "Later", style: "cancel", onPress: () => (prompted = false) },
    { text: "Restart now", onPress: () => void Updates.reloadAsync() },
  ])
}

/** Safe to call often (launch + every return to foreground); it throttles itself. */
export async function checkForAppUpdate(force = false): Promise<void> {
  if (Platform.OS === "web" || __DEV__ || !Updates.isEnabled) return
  if (checking || prompted) return
  if (!force && Date.now() - lastCheck < MIN_GAP_MS) return
  checking = true
  lastCheck = Date.now()
  try {
    if (await checkApk().catch(() => false)) return
    await checkOta()
  } catch {
    // Offline or update server unreachable — try again next time the app opens.
  } finally {
    checking = false
  }
}
