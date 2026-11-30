// Retires the old staff PWA's service worker (it was registered at /sw.js).
// Browsers that still have it check this file, install this version, which clears the
// old caches, unregisters itself and reloads open tabs onto the current site.
self.addEventListener("install", () => self.skipWaiting())

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys()
      await Promise.all(keys.map((key) => caches.delete(key)))
      await self.registration.unregister()
      const windows = await self.clients.matchAll({ type: "window" })
      windows.forEach((client) => client.navigate(client.url))
    })(),
  )
})
