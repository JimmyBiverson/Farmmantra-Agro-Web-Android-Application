const registrationName = 'farmmantra-web';
const ownerCache = 'farmmantra-browser-push-owner';

export function initializeNotifications() {
    const configuration = document.getElementById('fm-notification-config');
    if (!configuration) return;

    const config = JSON.parse(configuration.textContent);
    const userId = String(config.userId);
    const ownerUrl = new URL('.farmmantra-browser-push-owner', new URL(config.worker, window.location.origin));
    const storageKey = `fm-web-alerts-${config.userId}`;
    const tokenKey = `${storageKey}-token`;
    const seenKey = `${storageKey}-seen`;
    const badge = document.getElementById('fm-unread');
    const toggle = document.getElementById('fm-browser-alerts');
    const status = document.getElementById('fm-browser-alerts-status');
    const soundToggle = document.getElementById('fm-notification-sound');
    const browserPushAvailable = Boolean(
        window.isSecureContext && 'Notification' in window && 'serviceWorker' in navigator
        && 'PushManager' in window && 'caches' in window && config.web?.vapid_key
        && Object.values(config.web.firebase).every(Boolean)
    );

    let initialized = false;
    let refreshing = false;
    let queuedRefresh = false;
    let pendingActivation = false;
    let firebasePromise;
    let workerRegistration;
    let audioContext;
    let registrationBusy = false;
    let signingOut = false;
    let ownerOperations = Promise.resolve();
    const observed = new Set();
    const targeted = new Set();

    const readLocal = key => {
        try { return localStorage.getItem(key); } catch { return null; }
    };
    const writeLocal = (key, value) => {
        try {
            if (value === null) localStorage.removeItem(key);
            else localStorage.setItem(key, value);
        } catch { /* Alerts remain usable without persistent browser storage. */ }
    };
    let token = readLocal(tokenKey);

    function updateOwner(operation) {
        const pending = ownerOperations.then(() => navigator.locks?.request
            ? navigator.locks.request(ownerCache, operation)
            : operation());
        ownerOperations = pending.catch(() => {});
        return pending;
    }

    function bindOwner() {
        return updateOwner(async () => {
            if (signingOut) return;
            const cache = await caches.open(ownerCache);
            await cache.put(ownerUrl, new Response(userId));
        });
    }

    async function clearOwner({ currentOnly = false } = {}) {
        if (!('caches' in window)) return;
        return updateOwner(async () => {
            const cache = await caches.open(ownerCache);
            const binding = await cache.match(ownerUrl);
            const owner = binding ? await binding.text() : null;
            if (owner && (currentOnly ? owner === userId : owner !== userId)) {
                await cache.delete(ownerUrl);
                return owner;
            }
        });
    }

    function updateAppBadge(count) {
        const amount = Number(count);
        const result = amount > 0 ? navigator.setAppBadge?.(amount) : navigator.clearAppBadge?.();
        void result?.catch(() => {});
    }

    function updateBrowserControls() {
        if (toggle) {
            toggle.disabled = registrationBusy || (!browserPushAvailable && !token);
            toggle.textContent = token ? 'Disable browser alerts' : 'Enable browser alerts';
            toggle.setAttribute('aria-pressed', token ? 'true' : 'false');
        }
        for (const field of document.querySelectorAll('input[data-fm-push-token]')) {
            field.value = token ?? '';
        }
    }

    const request = (url, method = 'GET', body) => fetch(url, {
        method,
        credentials: 'same-origin',
        cache: 'no-store',
        headers: {
            Accept: 'application/json',
            'Content-Type': 'application/json',
            'X-CSRF-TOKEN': config.csrfToken,
        },
        body: body === undefined ? undefined : JSON.stringify(body),
    });

    function acknowledge(id) {
        if (document.hidden) return;
        void request(config.seen, 'POST', id ? { notification_id: id } : {})
            .catch(() => { /* Keep alert delivery available if the connection drops. */ });
    }

    function unlockSound() {
        const Audio = window.AudioContext || window.webkitAudioContext;
        if (!Audio) return;
        try {
            audioContext ??= new Audio();
            if (audioContext.state === 'suspended') void audioContext.resume().catch(() => {});
        } catch { /* Audio may remain unavailable under browser media rules. */ }
    }

    function playChime() {
        if (readLocal(`${storageKey}-muted`) === '1' || audioContext?.state !== 'running') return;
        const time = audioContext.currentTime;
        [880, 1108].forEach((frequency, index) => {
            const start = time + index * .19;
            const oscillator = audioContext.createOscillator();
            const gain = audioContext.createGain();
            oscillator.frequency.value = frequency;
            oscillator.connect(gain);
            gain.connect(audioContext.destination);
            gain.gain.setValueAtTime(.001, start);
            gain.gain.exponentialRampToValueAtTime(.16, start + .035);
            gain.gain.exponentialRampToValueAtTime(.001, start + .42);
            oscillator.start(start);
            oscillator.stop(start + .45);
            oscillator.addEventListener('ended', () => {
                oscillator.disconnect();
                gain.disconnect();
            }, { once: true });
        });
    }

    function setSoundToggle() {
        if (soundToggle) {
            const muted = readLocal(`${storageKey}-muted`) === '1';
            soundToggle.textContent = muted ? 'Unmute website sound' : 'Mute website sound';
            soundToggle.setAttribute('aria-pressed', muted ? 'false' : 'true');
        }
    }

    function vibrate() {
        if (window.matchMedia('(pointer: coarse)').matches) {
            navigator.vibrate?.([120, 60, 120]);
        }
    }

    function claimAlert(key) {
        let shared = [];
        try { shared = JSON.parse(readLocal(seenKey) || '[]'); } catch { /* Ignore invalid local data. */ }
        if (!Array.isArray(shared)) shared = [];
        if (observed.has(key) || shared.includes(key)) return false;
        observed.add(key);
        if (observed.size > 200) observed.delete(observed.values().next().value);
        writeLocal(seenKey, JSON.stringify([...shared.slice(-199), key]));
        return true;
    }

    async function notifyInPage(notification, isReminder) {
        const reminderAt = isReminder ? Date.parse(notification.reminder_sent_at) || 0 : 0;
        const key = `${notification.id}:${reminderAt}`;
        const notify = async () => {
            if (document.hidden) return;
            if (workerRegistration?.getNotifications) {
                const systemAlerts = await workerRegistration.getNotifications({
                    tag: `farmmantra-${notification.id}`,
                }).catch(() => []);
                if (systemAlerts.some(item => (item.data?.reminderAt ?? 0) >= reminderAt)) {
                    if (claimAlert(key)) acknowledge(notification.id);
                    return;
                }
            }
            if (document.hidden || !claimAlert(key)) return;
            if (config.toasts) {
                const destination = new URL(config.center, window.location.origin);
                destination.searchParams.set('notification', notification.id);
                window.showToast?.(notification.message, 'info', notification.title, destination.href);
            }
            playChime();
            vibrate();
            acknowledge(notification.id);
        };
        if (navigator.locks?.request) await navigator.locks.request(`${storageKey}-deliver`, notify);
        else await notify();
    }

    async function refreshNotifications(notificationId) {
        if (notificationId) targeted.add(notificationId);
        if (document.hidden || signingOut) return;
        if (refreshing) {
            queuedRefresh = true;
            return;
        }
        refreshing = true;
        const target = targeted.values().next().value;
        if (target) targeted.delete(target);
        try {
            const feed = new URL(config.feed, window.location.origin);
            if (target) feed.searchParams.set('notification', target);
            const response = await request(feed);
            if (!response.ok) return;
            const data = await response.json();
            if (badge) badge.textContent = data.unread_count;
            updateAppBadge(data.unread_count);
            const activate = pendingActivation;
            pendingActivation = false;
            for (const notification of [...data.notifications].reverse()) {
                if ((!initialized && notification.id !== target) || notification.read_at) {
                    claimAlert(`${notification.id}:0`);
                    if (notification.reminder_sent_at) {
                        claimAlert(`${notification.id}:${Date.parse(notification.reminder_sent_at) || 0}`);
                    }
                    continue;
                }
                await notifyInPage(notification, Boolean(notification.reminder_sent_at));
            }
            initialized = true;
            if (activate) acknowledge();
        } catch { /* Keep the current page usable while offline. */ }
        finally {
            refreshing = false;
            if (queuedRefresh || targeted.size > 0) {
                queuedRefresh = false;
                void refreshNotifications();
            }
        }
    }

    async function firebaseMessaging() {
        const load = async () => {
            const base = `https://www.gstatic.com/firebasejs/${config.web.sdk_version}`;
            const [appSdk, messagingSdk] = await Promise.all([
                import(/* @vite-ignore */ `${base}/firebase-app.js`),
                import(/* @vite-ignore */ `${base}/firebase-messaging.js`),
            ]);
            if (!(await messagingSdk.isSupported())) throw new Error('Browser alerts are unsupported');
            const app = appSdk.getApps().find(candidate => candidate.name === registrationName)
                ?? appSdk.initializeApp(config.web.firebase, registrationName);
            const messaging = messagingSdk.getMessaging(app);
            messagingSdk.onMessage(messaging, ({ data }) => {
                if (data?.user_id === userId) void refreshNotifications(data.notification_id);
            });
            return { messaging, ...messagingSdk };
        };
        firebasePromise ??= load().catch(error => {
            firebasePromise = undefined;
            throw error;
        });
        return firebasePromise;
    }

    async function registerBrowser() {
        const firebase = await firebaseMessaging();
        workerRegistration = await navigator.serviceWorker.register(config.worker);
        const nextToken = await firebase.getToken(firebase.messaging, {
            serviceWorkerRegistration: workerRegistration,
            vapidKey: config.web.vapid_key,
        });
        if (signingOut) return;
        if (!nextToken || !(await request(config.pushToken, 'POST', { token: nextToken })).ok) {
            throw new Error('Unable to register browser alerts');
        }
        if (signingOut) {
            await request(config.pushToken, 'DELETE', { token: nextToken }).catch(() => {});
            return;
        }
        await bindOwner();
        if (signingOut) {
            await request(config.pushToken, 'DELETE', { token: nextToken }).catch(() => {});
            return;
        }
        const previous = token;
        token = nextToken;
        writeLocal(tokenKey, token);
        updateBrowserControls();
        if (previous && previous !== nextToken) {
            await request(config.pushToken, 'DELETE', { token: previous }).catch(() => {});
        }
    }

    async function closeSystemAlerts(owner = userId) {
        if (!('serviceWorker' in navigator)) return;
        workerRegistration ??= await navigator.serviceWorker.getRegistration(config.worker);
        const alerts = await workerRegistration?.getNotifications();
        for (const alert of alerts ?? []) {
            if (alert.data?.source === 'farmmantra' && alert.data.owner === owner) alert.close();
        }
    }

    async function disableBrowser() {
        if (!(await request(config.pushToken, 'DELETE', { token })).ok) throw new Error('Unable to disable browser alerts');
        token = null;
        writeLocal(tokenKey, null);
        updateBrowserControls();
        await Promise.allSettled([clearOwner({ currentOnly: true }), closeSystemAlerts()]);
        try {
            const firebase = await firebaseMessaging();
            await firebase.deleteToken(firebase.messaging);
        } catch { /* The disconnected token is already removed from the account. */ }
    }

    toggle?.addEventListener('click', async () => {
        if (registrationBusy || (!browserPushAvailable && !token)) return;
        registrationBusy = true;
        updateBrowserControls();
        unlockSound();
        try {
            if (token) {
                await disableBrowser();
                status.textContent = 'Browser alerts disabled.';
            } else {
                const permission = await Notification.requestPermission();
                if (permission !== 'granted') {
                    status.textContent = 'Allow notifications in your browser settings to receive alerts when the website is closed.';
                    return;
                }
                await registerBrowser();
                status.textContent = 'Browser alerts enabled for this device.';
                playChime();
                vibrate();
            }
        } catch {
            status.textContent = 'Could not update browser alerts. Please try again.';
        } finally {
            registrationBusy = false;
            updateBrowserControls();
        }
    });

    if (status && !browserPushAvailable) {
        status.textContent = 'Background browser alerts are unavailable here. Website alerts still work when this page is open.';
    }

    soundToggle?.addEventListener('click', () => {
        const muted = readLocal(`${storageKey}-muted`) === '1';
        writeLocal(`${storageKey}-muted`, muted ? null : '1');
        setSoundToggle();
        if (muted) playChime();
    });

    const ownerReady = clearOwner().then(previousOwner => {
        if (previousOwner) {
            updateAppBadge(0);
            return closeSystemAlerts(previousOwner);
        }
    }).catch(() => {});
    if (token && browserPushAvailable && Notification.permission === 'granted') {
        registrationBusy = true;
        void ownerReady.then(registerBrowser).catch(() => {
            if (status) status.textContent = 'Browser alerts could not refresh. Try disabling and enabling browser alerts.';
        }).finally(() => {
            registrationBusy = false;
            updateBrowserControls();
        });
    } else if (token && 'Notification' in window && Notification.permission === 'denied') {
        void disableBrowser().catch(() => {});
    }

    document.addEventListener('submit', async event => {
        if (!event.target.matches('[data-fm-logout]')) return;
        event.preventDefault();
        if (signingOut) return;
        signingOut = true;
        token = readLocal(tokenKey) ?? token;
        updateBrowserControls();
        writeLocal(tokenKey, null);
        updateAppBadge(0);
        await Promise.race([
            Promise.allSettled([clearOwner({ currentOnly: true }), closeSystemAlerts()]),
            new Promise(resolve => setTimeout(resolve, 1000)),
        ]);
        HTMLFormElement.prototype.submit.call(event.target);
    });

    function activate() {
        if (document.hidden) return;
        pendingActivation = true;
        void refreshNotifications();
    }

    document.addEventListener('pointerdown', unlockSound, { passive: true });
    document.addEventListener('keydown', unlockSound);
    document.addEventListener('click', event => {
        if (!event.isTrusted || !event.detail || !navigator.vibrate) return;
        const action = event.target instanceof Element
            && event.target.closest('a[href], button, label, summary, select, [role="button"], input[type="checkbox"], input[type="radio"]');
        if (!action || action.matches(':disabled, [aria-disabled="true"]')) return;
        if (event.pointerType === 'touch' || (!event.pointerType && matchMedia('(pointer: coarse)').matches)) {
            navigator.vibrate(18);
        }
    }, { passive: true });
    document.addEventListener('visibilitychange', activate);
    window.addEventListener('farmmantra-notification', () => void refreshNotifications());
    updateBrowserControls();
    setSoundToggle();
    activate();
    setInterval(() => void refreshNotifications(), 15000);
}
