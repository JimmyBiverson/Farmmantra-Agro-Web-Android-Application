export function initializeBusinessLists() {
    const region = document.querySelector('[data-business-list]');
    if (!region) return;

    const status = document.createElement('p');
    status.className = 'fm-muted px-4 pb-2';
    status.setAttribute('aria-live', 'polite');
    region.closest('table').before(status);
    status.textContent = 'Updates automatically';

    let running = false;
    let pending = false;
    let editing = false;

    region.addEventListener('input', () => { editing = true; });
    region.addEventListener('reset', () => { editing = false; });

    function isWorkingInList() {
        const current = document.activeElement;
        return editing
            || (region.contains(current) && current.matches(':focus-visible, input, textarea, select'))
            || [...document.querySelectorAll('dialog[open], [aria-modal="true"]')]
                .some(dialog => dialog.getClientRects().length > 0);
    }

    async function refresh() {
        if (document.hidden || isWorkingInList()) return;
        if (running) {
            pending = true;
            return;
        }
        running = true;
        try {
            const response = await fetch(location.href, {
                headers: { Accept: 'text/html' },
                cache: 'no-store',
                signal: AbortSignal.timeout(12000),
            });
            if (!response.ok || response.redirected) throw Error('Refresh unavailable');
            const html = new DOMParser().parseFromString(await response.text(), 'text/html');
            const updated = html.querySelector('[data-business-list]');
            if (!updated) throw Error('Business records unavailable');
            if (isWorkingInList()) return;
            if (region.innerHTML !== updated.innerHTML) region.replaceChildren(...updated.childNodes);
            status.textContent = 'Updated ' + new Date().toLocaleTimeString();
        } catch {
            status.textContent = 'Refresh unavailable · showing the last loaded records';
        } finally {
            running = false;
            if (pending) {
                pending = false;
                refresh();
            }
        }
    }

    window.addEventListener('farmmantra-business-data', event => {
        if (region.dataset.businessList.split(' ').includes(event.detail.area)) refresh();
    });
    window.addEventListener('farmmantra-notification', refresh);
    window.addEventListener('online', refresh);
    document.addEventListener('visibilitychange', refresh);
    setInterval(refresh, 30000);
}
