@extends('layouts.app')
@section('title', $receipt->receipt_number)
@section('page-title', 'Receipt '.$receipt->receipt_number)

@section('content')
<div class="space-y-4">
    <div class="flex flex-wrap gap-2">
        <a class="fm-button" href="{{ route('web.ops.warehouseReceipts.index') }}">Receipt history</a>
        <a class="fm-button" href="{{ route('web.staff.inventory') }}">Warehouse stock</a>
        <a class="btn-primary" href="{{ route('web.ops.warehouseReceipts.create') }}">New Stock In receipt</a>
    </div>
    <section class="card-full p-4 space-y-4" aria-labelledby="receipt-heading">
        <div class="flex items-center gap-3 flex-wrap">
            <h2 class="font-semibold" id="receipt-heading">{{ $receipt->receipt_number }}</h2>
            <span class="badge {{ $receipt->reversed_at ? 'badge-warning' : 'badge-success' }}">{{ $receipt->reversed_at ? 'Reversed' : 'Posted' }}</span>
        </div>
        <dl class="grid gap-4 sm:grid-cols-2 lg:grid-cols-4 text-sm">
            <div><dt style="color:var(--text-secondary)">Source</dt><dd class="font-semibold">{{ \App\Models\WarehouseReceipt::SOURCES[$receipt->source] }}</dd></div>
            <div><dt style="color:var(--text-secondary)">Supplier</dt><dd class="font-semibold break-words">{{ $receipt->supplier }}</dd></div>
            <div><dt style="color:var(--text-secondary)">Shipment or invoice reference</dt><dd class="font-semibold break-words">{{ $receipt->reference }}</dd></div>
            <div><dt style="color:var(--text-secondary)">Arrival date</dt><dd class="font-semibold">{{ $receipt->received_at->format('d M Y') }}</dd></div>
            <div><dt style="color:var(--text-secondary)">Received by</dt><dd class="font-semibold">{{ $receipt->receiver?->name ?? 'Former user' }}</dd></div>
            <div><dt style="color:var(--text-secondary)">Posted at</dt><dd class="font-semibold">{{ $receipt->created_at->format('d M Y H:i') }}</dd></div>
        </dl>
        @if($receipt->notes)<p class="text-sm whitespace-pre-wrap">{{ $receipt->notes }}</p>@endif
    </section>
    <section class="card-full" aria-labelledby="receipt-items-heading">
        <div class="card-header"><h2 class="font-semibold" id="receipt-items-heading">Received products</h2></div>
        <div class="overflow-x-auto">
            <table class="w-full table-dark">
                <thead><tr>
                    <th scope="col" class="text-left px-4 py-3">Product</th>
                    <th scope="col" class="text-left px-4 py-3">Batch</th>
                    <th scope="col" class="text-left px-4 py-3">Manufactured</th>
                    <th scope="col" class="text-left px-4 py-3">Expires</th>
                    <th scope="col" class="text-right px-4 py-3">Received</th>
                    <th scope="col" class="text-right px-4 py-3">Accepted</th>
                    <th scope="col" class="text-right px-4 py-3">Available from lot</th>
                    <th scope="col" class="text-right px-4 py-3">Unit cost (UGX)</th>
                    <th scope="col" class="text-left px-4 py-3">Notes</th>
                </tr></thead>
                <tbody>
                    @foreach($receipt->items as $item)
                        <tr class="border-b" style="border-color:var(--border-color)">
                            <td class="px-4 py-3"><strong>{{ $item->product->name }}</strong><div class="text-xs" style="color:var(--text-muted)">{{ $item->product->sku }} · {{ $item->product->unit_of_measure }}</div></td>
                            <td class="px-4 py-3">{{ $item->batch_number }}</td>
                            <td class="px-4 py-3 whitespace-nowrap">{{ $item->manufactured_at?->format('d M Y') ?? '—' }}</td>
                            <td class="px-4 py-3 whitespace-nowrap">{{ $item->expires_at?->format('d M Y') ?? '—' }}</td>
                            <td class="px-4 py-3 text-right">{{ number_format($item->received_quantity, 2) }}</td>
                            <td class="px-4 py-3 text-right">{{ number_format($item->accepted_quantity, 2) }}</td>
                            <td class="px-4 py-3 text-right">{{ number_format($item->remaining_quantity, 2) }}</td>
                            <td class="px-4 py-3 text-right">{{ $item->unit_cost === null ? '—' : number_format($item->unit_cost, 2) }}</td>
                            <td class="px-4 py-3">{{ $item->notes ?? '—' }}</td>
                        </tr>
                    @endforeach
                </tbody>
            </table>
        </div>
    </section>
    @if($receipt->reversed_at)
        <section class="card-full p-4 space-y-2">
            <h2 class="font-semibold">Reversal</h2>
            <p class="text-sm">{{ $receipt->reversed_at->format('d M Y H:i') }} · {{ $receipt->reversedBy?->name ?? 'Former user' }}</p>
            <p class="text-sm whitespace-pre-wrap">{{ $receipt->reversal_reason }}</p>
        </section>
    @elseif(auth()->user()->isAdmin())
        <details class="card-full p-4" @if($errors->has('reason')) open @endif>
            <summary class="font-semibold cursor-pointer">Reverse this receipt</summary>
            <form class="mt-3 space-y-3" action="{{ route('web.ops.warehouseReceipts.reverse', $receipt) }}" method="post">
                @csrf
                <p class="text-sm" style="color:var(--text-secondary)">A reversal subtracts the accepted units and records why. It is available while the received stock is unallocated.</p>
                <label class="block text-sm font-medium">Reason for reversing
                    <textarea name="reason" required maxlength="1000" rows="2" class="mt-1 block w-full">{{ old('reason') }}</textarea>
                </label>
                @error('reason')<p role="alert" class="text-sm" style="color:var(--danger)">{{ $message }}</p>@enderror
                <button type="submit" class="fm-button">Confirm reversal</button>
            </form>
        </details>
    @endif
</div>
@endsection
