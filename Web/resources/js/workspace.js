import Chart from 'chart.js/auto';
import { initializeAdminDashboard } from './admin-dashboard';

export function initializeWorkspace() {
    const wrapTables = () => document.querySelectorAll('main table').forEach(table => {
        if (table.closest('.table-responsive,.overflow-x-auto,.fm-table-wrap')) return;
        const wrapper = document.createElement('div');
        wrapper.className = 'table-responsive';
        table.before(wrapper);
        wrapper.append(table);
    });
    let currentDialog = null;
    let returnFocus = null;
    let scheduled = false;
    let dialogFieldSequence = 0;
    const dialogInert = new Set();

    function isolateDialog(dialog) {
        const outside = new Set();
        for (let inside = dialog; inside && inside !== document.body; inside = inside.parentElement) {
            for (const sibling of inside.parentElement.children) {
                if (sibling !== inside && sibling instanceof HTMLElement) outside.add(sibling);
            }
        }
        for (const element of dialogInert) {
            if (!outside.has(element)) {
                element.inert = false;
                dialogInert.delete(element);
            }
        }
        for (const element of outside) {
            if (!element.inert) {
                element.inert = true;
                dialogInert.add(element);
            }
        }
    }

    function synchronizeDialogs() {
        scheduled = false;
        const dialogs = [...document.querySelectorAll('.modal-overlay')].filter(dialog => getComputedStyle(dialog).display !== 'none' && dialog.getClientRects().length);
        const next = dialogs.at(-1) || null;
        const open = Boolean(next);
        const previousFocus = document.activeElement;
        if (document.documentElement.classList.contains('fm-dialog-open') !== open) document.documentElement.classList.toggle('fm-dialog-open', open);
        isolateDialog(next);
        if (next !== currentDialog) {
            currentDialog?.removeAttribute('aria-modal');
            if (next) {
                returnFocus = currentDialog ? returnFocus : previousFocus;
                next.setAttribute('role', 'dialog');
                next.setAttribute('aria-modal', 'true');
                const heading = next.querySelector('h3');
                if (heading) next.setAttribute('aria-label', heading.textContent.trim());
                next.querySelectorAll('label:not([for])').forEach(label => {
                    const control = label.parentElement.querySelector('input,select,textarea');
                    if (control) {
                        control.id ||= `fm-dialog-field-${++dialogFieldSequence}`;
                        label.htmlFor = control.id;
                    }
                });
                next.querySelector('.modal-panel>div:first-child button')?.setAttribute('aria-label', 'Close dialog');
                (next.querySelector('input:not([type=hidden]),select,textarea') || next.querySelector('button'))?.focus({preventScroll:true});
            } else if (returnFocus?.isConnected) {
                returnFocus.focus({preventScroll:true});
            }
            currentDialog = next;
        }
        wrapTables();
    }
    document.addEventListener('keydown', event => {
        if (event.key !== 'Tab' || !currentDialog) return;
        const focusable = [...currentDialog.querySelectorAll('button,a[href],input,select,textarea,[tabindex="0"]')].filter(element => !element.disabled && element.getClientRects().length);
        if (!focusable.length) return;
        const first = focusable[0], last = focusable.at(-1);
        if (event.shiftKey && (document.activeElement === first || !currentDialog.contains(document.activeElement))) { event.preventDefault(); last.focus(); }
        else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    });
    new MutationObserver(() => {
        if (!scheduled) { scheduled = true; requestAnimationFrame(synchronizeDialogs); }
    }).observe(document.body, {subtree:true,childList:true,attributes:true,attributeFilter:['style']});
    synchronizeDialogs();

    const dashboard = document.getElementById('fm-dashboard-content');
    if (!dashboard) return;
    const mountAdminDashboard = initializeAdminDashboard(dashboard);
    const palette = ['#3e8054','#9fbc75','#c4a45e','#709c95','#ae7661','#647f64'];
    function renderCharts() {
        const script = dashboard.querySelector('[data-dashboard-charts]');
        const charts = script ? JSON.parse(script.textContent) : {};
        Object.entries(charts).forEach(([id, config]) => {
            const canvas = dashboard.querySelector(`#${id}`);
            if (!canvas) return;
            Chart.getChart(canvas)?.destroy();
            const line = config.type === 'line';
            const dark = document.documentElement.classList.contains('dark');
            const chartText = dark ? '#b5c9bf' : '#4b6257';
            const adminTrend = canvas.closest('.fm-admin-sales');
            const lineColor = dark && adminTrend ? '#8dec81' : '#428850';
            new Chart(canvas, {
                type: config.type,
                data: {labels:config.labels,datasets:[{label:line?'Sales (UGX)':'Total',data:config.values,borderColor:line?lineColor:undefined,backgroundColor:line?(dark && adminTrend?'rgba(95,190,88,.2)':'rgba(117,161,88,.1)'):palette,borderWidth:line?2:0,fill:line,tension:.3,cubicInterpolationMode:adminTrend?'monotone':'default',pointRadius:2,hoverOffset:4}]},
                options:{responsive:true,maintainAspectRatio:false,animation:{duration:250},...(line?{}:{cutout:'67%'}),plugins:{legend:{display:!line,position:'bottom',labels:{color:chartText,boxWidth:9,padding:15}}},...(line?{scales:{x:{grid:{display:false},ticks:{maxTicksLimit:6,color:chartText,font:{size:10}}},y:{beginAtZero:true,grid:{color:'rgba(128,150,128,.1)'},ticks:{color:chartText,font:{size:10},callback:value=>new Intl.NumberFormat('en',{notation:'compact'}).format(value)}}}}:{})}
            });
        });
    }
    let busy = false;
    async function refreshDashboard() {
        const active = document.activeElement;
        if (busy || document.hidden || currentDialog || (dashboard.contains(active) && active.matches(':focus-visible,input,textarea,select'))) return;
        busy = true;
        const status = document.getElementById('fm-live-status');
        try {
            const response = await fetch(dashboard.dataset.liveUrl, {headers:{Accept:'application/json'},cache:'no-store',signal:AbortSignal.timeout(12000)});
            if (!response.ok || !response.headers.get('content-type')?.includes('application/json')) throw new Error('Refresh unavailable');
            const data = await response.json();
            dashboard.querySelectorAll('canvas').forEach(canvas => Chart.getChart(canvas)?.destroy());
            dashboard.innerHTML = data.html;
            mountAdminDashboard();
            renderCharts();
            wrapTables();
            status.dataset.state = 'online';
            document.getElementById('fm-live-label').textContent = `Updated ${new Date(data.updated_at).toLocaleTimeString([], {hour:'2-digit',minute:'2-digit',second:'2-digit'})} · from business records`;
        } catch {
            status.dataset.state = 'offline';
            document.getElementById('fm-live-label').textContent = 'Refresh unavailable · showing the last loaded records';
        } finally { busy = false; }
    }
    renderCharts();
    new MutationObserver(renderCharts).observe(document.documentElement, {attributes:true,attributeFilter:['class']});
    document.getElementById('fm-refresh-dashboard')?.addEventListener('click',refreshDashboard);
    window.addEventListener('farmmantra-notification',refreshDashboard);
    window.addEventListener('farmmantra-business-data',refreshDashboard);
    document.addEventListener('visibilitychange',()=>{if(!document.hidden)refreshDashboard();});
    setInterval(refreshDashboard,20000);
}
