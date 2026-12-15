/* NB CRM dedicated Web Push service worker (no Flutter asset caching). */
/* eslint-disable no-restricted-globals */

self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch (_) {
    try {
      data = { body: event.data ? event.data.text() : '' };
    } catch (__) {
      data = {};
    }
  }
  const title = data.title || 'NB CRM';
  const body = data.body || '';
  const path = data.path || '/notifications';
  const options = {
    body,
    data: { path, kind: data.kind, id: data.id },
    icon: '/icons/nb-logo.png',
    badge: '/icons/Icon-192.png',
    ...(data.image ? { image: data.image } : {}),
    tag: data.id ? `nb-push-${data.id}` : `nb-push-${data.kind || 'general'}`,
    renotify: true,
    vibrate: [120, 60, 120],
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const path = (event.notification && event.notification.data && event.notification.data.path) || '/notifications';
  event.waitUntil(
    (async () => {
      const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      for (const client of all) {
        try {
          client.postMessage({ type: 'nb_push_click', path });
          if ('focus' in client) {
            await client.focus();
            return;
          }
        } catch (_) {}
      }
      if (self.clients.openWindow) {
        const url = path.startsWith('http') ? path : new URL(path, self.location.origin).href;
        await self.clients.openWindow(url);
      }
    })(),
  );
});
