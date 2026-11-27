export function initializeAdminDashboard(dashboard) {
    const initial = dashboard.querySelector('[data-admin-dashboard]');
    if (!initial) return () => {};

    const storageKey = `fm-admin-alerts-${initial.dataset.adminDashboard}`;
    const ringKey = `${storageKey}-ring-paused`;
    const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    const canHover = window.matchMedia('(hover: hover)');
    let root;
    let track;
    let viewport;
    let loop;
    let offset = 0;
    let cleanup = () => {};
    let sort = 'severity';
    let filter = 'all';
    let paused = false;
    let rotatedFor = 0;
    let runningSince = performance.now();
    let acknowledged = {};

    try {
        acknowledged = JSON.parse(localStorage.getItem(storageKey) || '{}') ?? {};
        paused = localStorage.getItem(ringKey) === 'true';
    } catch { /* Browser storage is optional. */ }

    function writePreference(key, value) {
        try { localStorage.setItem(key, value); } catch { /* Keep this page usable. */ }
    }

    function isAcknowledged(alert) {
        return acknowledged[alert.dataset.adminAlert] === alert.dataset.revision;
    }

    function updateAlerts() {
        const list = root.querySelector('[data-admin-alert-list]');
        const items = [...list.children];
        const recordedAt = alert => Date.parse(alert.dataset.latest) || 0;

        items.sort((first, second) => {
            if (sort === 'severity' && first.dataset.severity !== second.dataset.severity) {
                return Number(second.dataset.severity) - Number(first.dataset.severity);
            }
            return recordedAt(second) - recordedAt(first);
        });

        let visible = 0;
        items.forEach(alert => {
            const acknowledged = isAcknowledged(alert);
            alert.dataset.unacknowledged = String(!acknowledged);
            alert.querySelector('.fm-admin-alert-icon i').className = acknowledged
                ? 'fas fa-check'
                : alert.dataset.severity === '3' ? 'fas fa-triangle-exclamation' : 'fas fa-clock';
            const ack = alert.querySelector('[data-admin-ack]');
            ack.setAttribute('aria-pressed', String(acknowledged));
            const description = alert.querySelector('strong').textContent;
            ack.setAttribute('aria-label', acknowledged ? `Mark ${description} as unacknowledged` : `Acknowledge ${description}`);
            ack.title = acknowledged ? 'Acknowledged · click to reset' : 'Acknowledge alert';
            alert.hidden = !(
                filter === 'all'
                || alert.dataset.group.split(' ').includes(filter)
                || filter === 'unacknowledged' && !acknowledged
                || filter === 'acknowledged' && acknowledged
            );
            if (!alert.hidden) visible++;
        });
        items.forEach((alert, index) => {
            if (list.children[index] !== alert) list.insertBefore(alert, list.children[index] ?? null);
        });
        root.querySelector('[data-admin-alert-empty]').hidden = visible > 0;
        track.querySelectorAll('[data-admin-filter]').forEach(chip => {
            chip.setAttribute('aria-pressed', String(chip.dataset.adminFilter === filter));
        });
    }

    function updateRing() {
        root.dataset.ringPaused = String(paused);
        const button = root.querySelector('[data-admin-pause-ring]');
        if (!button) return;
        const label = paused ? 'Play budget animation' : 'Pause budget animation';
        button.title = label;
        button.setAttribute('aria-label', label);
        button.firstElementChild.className = paused ? 'fas fa-play' : 'fas fa-pause';
    }

    function setUpLoop() {
        const control = root.querySelector('[data-admin-scroll-chips]');
        track.querySelectorAll('[data-chip-clone]').forEach(chip => chip.remove());
        loop = 0;
        const active = track.scrollWidth > track.clientWidth;
        viewport.dataset.loop = String(active);
        control.hidden = !active;
        if (!active || reduceMotion.matches) return;

        const originals = [...track.children];
        const clone = button => {
            const duplicate = button.cloneNode(true);
            duplicate.dataset.chipClone = '';
            duplicate.tabIndex = -1;
            duplicate.setAttribute('aria-hidden', 'true');
            return duplicate;
        };
        track.prepend(...originals.map(clone));
        track.append(...originals.map(clone));
        loop = originals[0].offsetLeft - track.firstElementChild.offsetLeft;
        track.scrollLeft = loop + (offset % loop);
    }

    function handleScroll() {
        if (!loop) return;
        if (!track.contains(document.activeElement) || !document.activeElement.matches(':focus-visible')) {
            if (track.scrollLeft <= 1) track.scrollLeft += loop;
            else if (track.scrollLeft >= track.scrollWidth - track.clientWidth - 1) track.scrollLeft -= loop;
        }
        offset = track.scrollLeft - loop;
    }

    function mount() {
        cleanup();
        root = dashboard.querySelector('[data-admin-dashboard]');
        if (!root) return;
        track = root.querySelector('[data-admin-chips]');
        viewport = root.querySelector('[data-admin-chip-viewport]');
        const controls = viewport.parentElement;
        const listeners = new AbortController();
        const { signal } = listeners;
        let frame = 0;
        let resumeTimer = 0;
        let previousFrame = 0;
        let remainder = 0;
        let hovered = false;
        let pointerId = null;

        function stopMotion() {
            cancelAnimationFrame(frame);
            frame = 0;
            previousFrame = 0;
        }

        function startMotion() {
            if (signal.aborted || frame || resumeTimer || !loop || reduceMotion.matches || document.hidden
                || hovered || (canHover.matches && controls.matches(':hover'))
                || pointerId !== null || controls.contains(document.activeElement)) return;
            frame = requestAnimationFrame(advance);
        }

        function advance(now) {
            frame = 0;
            if (previousFrame) {
                remainder += Math.min(now - previousFrame, 50) * .015;
                const pixels = Math.floor(remainder);
                if (pixels) {
                    track.scrollLeft += pixels;
                    remainder -= pixels;
                }
            }
            previousFrame = now;
            startMotion();
        }

        function pauseBriefly() {
            stopMotion();
            clearTimeout(resumeTimer);
            resumeTimer = setTimeout(() => {
                resumeTimer = 0;
                startMotion();
            }, 950);
        }

        function updateLoop() {
            stopMotion();
            setUpLoop();
            startMotion();
        }

        root.querySelector('[data-admin-sort]').value = sort;
        updateAlerts();
        const elapsed = rotatedFor + (paused ? 0 : performance.now() - runningSince);
        root.style.setProperty('--ring-delay', `${-elapsed}ms`);
        updateRing();
        updateLoop();

        const observer = new ResizeObserver(updateLoop);
        observer.observe(viewport);
        track.addEventListener('scroll', handleScroll, { passive: true, signal });
        track.addEventListener('wheel', pauseBriefly, { passive: true, signal });
        controls.addEventListener('pointerenter', event => {
            if (event.pointerType === 'touch') return;
            hovered = true;
            stopMotion();
        }, { signal });
        controls.addEventListener('pointerleave', () => {
            hovered = false;
            startMotion();
        }, { signal });
        controls.addEventListener('focusin', stopMotion, { signal });
        controls.addEventListener('focusout', () => queueMicrotask(startMotion), { signal });
        controls.addEventListener('pointerdown', event => {
            pointerId = event.pointerId;
            stopMotion();
        }, { signal });
        const releasePointer = event => {
            if (event.pointerId !== pointerId) return;
            pointerId = null;
            pauseBriefly();
        };
        window.addEventListener('pointerup', releasePointer, { signal });
        window.addEventListener('pointercancel', releasePointer, { signal });
        window.addEventListener('blur', () => {
            if (pointerId === null) return;
            pointerId = null;
            pauseBriefly();
        }, { signal });
        document.addEventListener('visibilitychange', () => {
            if (document.hidden) stopMotion();
            else startMotion();
        }, { signal });
        reduceMotion.addEventListener('change', updateLoop, { signal });
        cleanup = () => {
            stopMotion();
            clearTimeout(resumeTimer);
            observer.disconnect();
            listeners.abort();
        };
    }

    dashboard.addEventListener('change', event => {
        if (!event.target.matches('[data-admin-sort]')) return;
        sort = event.target.value;
        updateAlerts();
    });

    dashboard.addEventListener('click', event => {
        const button = event.target.closest('button');
        if (!button) return;
        if (button.hasAttribute('data-admin-pause-ring')) {
            const now = performance.now();
            if (paused) runningSince = now;
            else rotatedFor += now - runningSince;
            paused = !paused;
            writePreference(ringKey, String(paused));
            updateRing();
        } else if (button.hasAttribute('data-admin-scroll-chips')) {
            const next = track.scrollLeft + Math.max(90, track.clientWidth * .64);
            if (reduceMotion.matches) {
                track.scrollLeft = track.scrollLeft >= track.scrollWidth - track.clientWidth - 1 ? 0 : next;
            } else {
                track.scrollTo({ left: next, behavior: 'smooth' });
            }
        } else if (button.hasAttribute('data-admin-filter')) {
            filter = button.dataset.adminFilter;
            updateAlerts();
        } else if (button.hasAttribute('data-admin-ack')) {
            const alert = button.closest('[data-admin-alert]');
            if (isAcknowledged(alert)) delete acknowledged[alert.dataset.adminAlert];
            else acknowledged[alert.dataset.adminAlert] = alert.dataset.revision;
            writePreference(storageKey, JSON.stringify(acknowledged));
            updateAlerts();
            if (alert.hidden) root.querySelector('[data-admin-sort]').focus();
        }
    });
    window.addEventListener('storage', event => {
        if (event.key !== storageKey) return;
        try {
            acknowledged = JSON.parse(event.newValue || '{}') ?? {};
            updateAlerts();
        } catch { /* Ignore invalid saved preferences. */ }
    });

    mount();
    return mount;
}
