const notificationCenter = {!! \Illuminate\Support\Js::encode(route('web.notifications', [], false)) !!};
const ownerCache = 'farmmantra-browser-push-owner';
const ownerUrl = new URL('.farmmantra-browser-push-owner', self.location.href);

async function currentOwner() {
    const binding = await self.caches.match(ownerUrl, { cacheName: ownerCache });
    return binding ? binding.text() : null;
}

self.addEventListener('notificationclick', event => {
    if (event.notification.data?.source !== 'farmmantra') return;
    event.stopImmediatePropagation();
    event.notification.close();
    event.waitUntil((async () => {
        if (await currentOwner() !== event.notification.data.owner) return;
        const destination = new URL(notificationCenter, self.location.origin);
        destination.searchParams.set('notification', event.notification.data.id);
        const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
        const tab = tabs.find(client => new URL(client.url).pathname === destination.pathname);
        const target = tab?.url === destination.href ? tab : await tab?.navigate(destination.href);
        await (target ? target.focus() : self.clients.openWindow(destination.href));
    })());
});

const sdk = @json(config('fcm.web.sdk_version'));
importScripts(
    `https://www.gstatic.com/firebasejs/${sdk}/firebase-app-compat.js`,
    `https://www.gstatic.com/firebasejs/${sdk}/firebase-messaging-compat.js`,
);

firebase.initializeApp(@json($firebase), 'farmmantra-web');
firebase.app('farmmantra-web').messaging().onBackgroundMessage(async ({ data }) => {
    if (!data?.notification_id || !data.user_id || await currentOwner() !== data.user_id) return;
    const id = data.notification_id;
    const tag = `farmmantra-${id}`;
    const isReminder = data.is_reminder === '1' || data.is_reminder === 'true';
    const reminderAt = isReminder ? Date.parse(data.sent_at) || 0 : 0;
    const open = await self.registration.getNotifications({ tag });
    if (open.some(notification => (notification.data?.reminderAt ?? 0) >= reminderAt)) return;

    const count = Number(data.unread_count);
    const badge = count > 0 ? self.navigator.setAppBadge?.(count) : self.navigator.clearAppBadge?.();
    void badge?.catch(() => {});
    if (await currentOwner() !== data.user_id) return;
    return self.registration.showNotification(data.title || 'Farmmantra', {
        body: data.body || '',
        icon: @json(asset('images/farmmantra-icon.png')),
        badge: @json(asset('images/farmmantra-icon.png')),
        tag,
        renotify: isReminder,
        vibrate: [140, 80, 140],
        data: { source: 'farmmantra', id, reminderAt, owner: data.user_id },
    });
});
