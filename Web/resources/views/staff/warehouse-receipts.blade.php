@extends('layouts.app')
@section('title', 'Central Warehouse Receipts')
@section('page-title', 'Central Warehouse Receipts')

@section('content')
<section class="card-full">
    <div class="card-header flex-wrap gap-2">
        <a class="fm-button" href="{{ route('web.staff.inventory') }}">Warehouse stock</a>
        <p class="text-xs" style="color:var(--text-muted)" data-warehouse-live-status>Updated {{ now()->format('H:i:s') }}</p>
        <a class="btn-primary" href="{{ route('web.ops.warehouseReceipts.create') }}">New Stock In receipt</a>
    </div>
    <nav class="flex flex-wrap gap-2 px-4 py-3" aria-label="Filter receipts by source">
        @foreach([null => 'All receipts'] + \App\Models\WarehouseReceipt::SOURCES as $code => $label)
            <a class="{{ ($source ?? '') === $code ? 'btn-primary' : 'fm-button' }}" @if(($source ?? '') === $code) aria-current="page" @endif href="{{ route('web.ops.warehouseReceipts.index', $code === '' ? [] : ['source' => $code]) }}">{{ $label }}</a>
        @endforeach
    </nav>
    <div class="overflow-x-auto">
        <table class="w-full table-dark">
            <thead>
                <tr>
                    <th scope="col" class="text-left px-4 py-3">Receipt</th>
                    <th scope="col" class="text-left px-4 py-3">Source</th>
                    <th scope="col" class="text-left px-4 py-3">Supplier / reference</th>
                    <th scope="col" class="text-left px-4 py-3">Arrival date</th>
                    <th scope="col" class="text-left px-4 py-3">Received by</th>
                    <th scope="col" class="text-center px-4 py-3">Status</th>
                </tr>
            </thead>
            <tbody data-warehouse-fragment="receipts">
                @forelse($receipts as $receipt)
                    <tr class="border-b" style="border-color:var(--border-color)">
                        <td class="px-4 py-3">
                            <a class="font-semibold underline" style="color:var(--accent)" href="{{ route('web.ops.warehouseReceipts.show', $receipt) }}">{{ $receipt->receipt_number }}</a>
                            <div class="text-xs" style="color:var(--text-muted)">{{ $receipt->items_count }} {{ Str::plural('line', $receipt->items_count) }}</div>
                        </td>
                        <td class="px-4 py-3">{{ \App\Models\WarehouseReceipt::SOURCES[$receipt->source] }}</td>
                        <td class="px-4 py-3"><strong>{{ $receipt->supplier }}</strong><div class="text-xs" style="color:var(--text-muted)">{{ $receipt->reference }}</div></td>
                        <td class="px-4 py-3 whitespace-nowrap">{{ $receipt->received_at->format('d M Y') }}</td>
                        <td class="px-4 py-3">{{ $receipt->receiver?->name ?? 'Former user' }}</td>
                        <td class="px-4 py-3 text-center"><span class="badge {{ $receipt->reversed_at ? 'badge-warning' : 'badge-success' }}">{{ $receipt->reversed_at ? 'Reversed' : 'Posted' }}</span></td>
                    </tr>
                @empty
                    <tr><td colspan="6" class="px-4 py-6 text-center" style="color:var(--text-muted)">No receipts found.</td></tr>
                @endforelse
            </tbody>
        </table>
    </div>
    <div class="px-4 py-3" data-warehouse-fragment="pagination">{{ $receipts->links() }}</div>
</section>
@include('staff.warehouse-live-tables')
@endsection
