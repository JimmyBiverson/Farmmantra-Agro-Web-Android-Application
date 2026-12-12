@extends('layouts.app')
@section('title', 'My Orders')
@section('page-title', 'My Orders')

@section('content')
@include('partials.fm-ui')
@php
    $orderProducts = $products->map(fn ($product) => $product->catalogueLabel() + [
        'id' => (string) $product->id,
        'price' => 'UGX '.number_format($product->effective_price, 2),
    ]);
@endphp
<div x-data="{
        products: @js($orderProducts),
        search: @js(request()->string('q')->toString()),
        items: [{key: 0, product_id: @js(request()->string('product')->toString()), quantity: 1}],
        nextKey: 1,
        addItem() { this.items.push({key: this.nextKey++, product_id: '', quantity: 1}); },
        removeItem(i) { this.items.splice(i, 1); },
        visibleProducts(selected) {
            const term = this.search.trim().toLowerCase();
            return this.products.filter(product => product.id === selected || [product.trade_name, product.sku, product.pack_size].some(value => value.toLowerCase().includes(term)));
        }
    }">

    <div class="card-full mb-6" id="new-order">
        <div class="card-header">
            <h3 class="text-sm font-semibold" style="color:var(--text-primary)">Place New Order</h3>
        </div>
        <div class="card-body">
            <form action="{{ route('web.franchise.orders.place') }}" method="POST">
                @csrf
                <label class="fm-label" for="new-order-search">Search products by trade name or SKU</label>
                <input class="fm-input mb-4" id="new-order-search" type="search" x-model.debounce.150ms="search" placeholder="e.g. ROUTHLESS">

                <template x-for="(item, index) in items" :key="item.key">
                    <div class="flex gap-3 flex-wrap items-end mb-3">
                        <div class="min-w-0 w-full sm:flex-1">
                            <label class="block text-xs font-medium mb-1" style="color:var(--text-secondary)">Product</label>
                            <select :name="'items[' + index + '][product_id]'" x-model="item.product_id" required class="w-full rounded-lg border px-3 py-2.5 text-sm" style="background:var(--bg-input); border-color:var(--border-color); color:var(--text-primary)">
                                <option value="">Select product</option>
                                <template x-for="product in visibleProducts(item.product_id)" :key="product.id">
                                    <option :value="product.id" x-text="[product.trade_name, product.pack_size, product.sku, product.price].filter(Boolean).join(' · ')" :selected="item.product_id === product.id"></option>
                                </template>
                            </select>
                        </div>
                        <div class="w-28">
                            <label class="block text-xs font-medium mb-1" style="color:var(--text-secondary)">Qty</label>
                            <input type="number" :name="'items[' + index + '][quantity]'" x-model.number="item.quantity" min="0.01" step="0.01" required class="w-full rounded-lg border px-3 py-2.5 text-sm" style="background:var(--bg-input); border-color:var(--border-color); color:var(--text-primary)">
                        </div>
                        <button type="button" @click="removeItem(index)" x-show="items.length > 1" class="btn-delete mb-0.5" style="width:2rem;height:2rem"><i class="fas fa-trash-can text-xs"></i></button>
                    </div>
                </template>

                <button type="button" @click="addItem()" class="inline-flex items-center gap-1 text-xs font-medium mb-4" style="color:var(--accent)">
                    <i class="fas fa-plus"></i> Add Item
                </button>

                <div class="mb-4">
                    <label class="fm-label">Payment terms</label>
                    @if($creditPosition !== null && $creditPosition['available_credit'] !== null)
                        <p class="fm-muted">Available credit UGX {{ number_format($creditPosition['available_credit'], 2) }} · Open credit orders UGX {{ number_format($creditPosition['committed_credit'], 2) }}</p>
                    @endif
                    <div class="fm-row">
                        <label class="fm-check"><input type="radio" name="payment_terms" value="credit" checked> Credit (within credit limit — pay later)</label>
                        <label class="fm-check"><input type="radio" name="payment_terms" value="cash"> Cash (Finance accepts full payment before dispatch)</label>
                    </div>
                </div>

                <div class="mb-4">
                    <label class="block text-xs font-medium mb-1" style="color:var(--text-secondary)">Notes</label>
                    <textarea name="notes" rows="3" class="w-full rounded-lg border px-3 py-2.5 text-sm" style="background:var(--bg-input); border-color:var(--border-color); color:var(--text-primary)" placeholder="Any special instructions..."></textarea>
                </div>

                <button type="submit" class="gradient-indigo px-6 py-2.5 rounded-lg text-sm font-semibold text-white">
                    <i class="fas fa-paper-plane mr-1"></i> Place Order
                </button>
            </form>
        </div>
    </div>

    <div class="card-full">
        <div class="card-header">
            <h3 class="text-sm font-semibold" style="color:var(--text-primary)">Order History ({{ $orders->total() }})</h3>
        </div>
        <div class="card-body p-0">
            <div class="overflow-x-auto">
                <table class="fm-table">
                    <thead>
                        <tr><th>Order</th><th>Items</th><th class="num">Amount</th><th class="num">Paid / Balance</th><th>Tracking</th><th>Delivery</th><th style="text-align:right">Actions</th></tr>
                    </thead>
                    <tbody data-business-list="orders payments">
                        @forelse($orders as $o)
                        <tr>
                            <td><span style="color:var(--accent); font-weight:600">{{ $o->order_number }}</span><div class="fm-muted">{{ $o->created_at->format('d M Y') }} · {{ ucfirst($o->payment_terms ?? 'credit') }}</div></td>
                            <td>
                                <details>
                                    <summary class="cursor-pointer" style="color:var(--accent)">{{ $o->items->count() }} {{ Str::plural('item', $o->items->count()) }}</summary>
                                    <ul class="mt-2 space-y-2">
                                        @foreach($o->items as $item)
                                            @php $label = $item->catalogueLabel(); @endphp
                                            <li>
                                                <strong>{{ $label['trade_name'] }}</strong>
                                                <div class="fm-muted">{{ $label['sku'] }} · {{ $label['pack_size'] }}</div>
                                                <div>{{ $item->effective_quantity }} × UGX {{ number_format($item->unit_price, 2) }}</div>
                                            </li>
                                        @endforeach
                                    </ul>
                                </details>
                            </td>
                            <td class="num" style="color:var(--text-primary); font-weight:600">UGX {{ number_format($o->total_amount) }}</td>
                            @php
                                $due = $o->fulfillment_status === 'awaiting_payment' ? $o->cash_payment_remaining : $o->balance_due;
                            @endphp
                            <td class="num">{{ number_format(($o->received_amount ?? $o->total_amount) - $due, 2) }}<div class="fm-muted">Balance {{ number_format($due, 2) }}</div></td>
                            <td>
                                @include('partials.order-tracking-status', ['order' => $o])
                                @if($o->decline_reason)<div class="fm-muted">{{ $o->decline_reason }}</div>@endif
                                @if($o->delivery_declined_reason)<div class="fm-muted">{{ $o->delivery_declined_reason }}</div>@endif
                            </td>
                            <td class="fm-muted">
                                @if($o->dispatched_at)Dispatched {{ $o->dispatched_at->format('d M') }} by {{ \App\Models\Order::DISPATCH_MEANS[$o->dispatch_means] ?? '' }}{{ $o->dispatch_vehicle ? ' · '.$o->dispatch_vehicle : '' }}
                                @else Expected {{ $o->expected_delivery_date?->format('d M Y') ?? '—' }}@endif
                                @if($o->delivery_signature)<div class="fm-sig">{{ $o->delivery_signature }}</div>@endif
                            </td>
                            <td style="text-align:right">
                                <div class="fm-row" style="justify-content:flex-end">
                                    @if(in_array($o->fulfillment_status, ['in_transit', 'arrived'], true))
                                    <a href="{{ route('web.franchise.orders.receive', $o) }}" class="fm-btn fm-btn-success fm-btn-sm"><i class="fas fa-box-open"></i> Confirm receipt</a>
                                    @endif
                                    @if($due > 0 && in_array($o->fulfillment_status, ['awaiting_payment', 'received'], true))
                                    <a href="{{ route('web.franchise.payments', ['order_id' => $o->id]) }}" class="fm-btn fm-btn-sm"><i class="fas fa-wallet"></i> Submit payment</a>
                                    @endif
                                    <a href="{{ route('web.print', ['type' => 'order', 'id' => $o->id]) }}" target="_blank" class="fm-btn fm-btn-ghost fm-btn-sm" title="Print order"><i class="fas fa-print"></i></a>
                                    @if($o->status !== 'pending' && $o->status !== 'declined')
                                    <a href="{{ route('web.print', ['type' => 'delivery-note', 'id' => $o->id]) }}" target="_blank" class="fm-btn fm-btn-ghost fm-btn-sm" title="Print delivery note"><i class="fas fa-truck"></i></a>
                                    @endif
                                </div>
                            </td>
                        </tr>
                        @empty
                        <tr><td colspan="7" class="fm-muted" style="text-align:center; padding:1.5rem">No orders yet</td></tr>
                        @endforelse
                    </tbody>
                </table>
            </div>
        </div>
        <div class="px-4 py-3" style="border-top:1px solid var(--border-color)">{{ $orders->links() }}</div>
    </div>

</div>
@endsection
