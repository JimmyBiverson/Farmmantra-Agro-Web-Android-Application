@push('scripts')
<script>
    (() => {
        const fragments = [...document.querySelectorAll('[data-warehouse-fragment]')];
        const status = document.querySelector('[data-warehouse-live-status]');
        let refreshing = false;

        async function refresh() {
            if (refreshing || document.hidden || fragments.some(fragment => fragment.querySelector(':focus-visible'))) return;
            refreshing = true;
            try {
                const response = await fetch(location.href, { cache: 'no-store', signal: AbortSignal.timeout(12000) });
                if (!response.ok) throw new Error('Warehouse refresh unavailable');
                const page = new DOMParser().parseFromString(await response.text(), 'text/html');
                const fresh = fragments.map(fragment => page.querySelector(`[data-warehouse-fragment="${fragment.dataset.warehouseFragment}"]`));
                if (fresh.some(fragment => !fragment)) throw new Error('Warehouse stock data missing');
                fragments.forEach((fragment, index) => {
                    if (fragment.innerHTML !== fresh[index].innerHTML && !fragment.querySelector(':focus-visible')) {
                        fragment.replaceChildren(...fresh[index].childNodes);
                    }
                });
                status.textContent = `Updated ${new Date().toLocaleTimeString()}`;
            } catch {
                status.textContent = 'Refresh unavailable · showing last loaded stock data';
            } finally {
                refreshing = false;
            }
        }

        window.addEventListener('farmmantra-notification', refresh);
        window.addEventListener('farmmantra-business-data', event => {
            if (event.detail.area === 'stock') refresh();
        });
        document.addEventListener('visibilitychange', refresh);
        setInterval(refresh, 30000);
    })();
</script>
@endpush
