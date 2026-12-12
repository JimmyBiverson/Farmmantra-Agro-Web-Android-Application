@extends('layouts.app')
@section('title', 'Stock In')
@section('page-title', 'Stock In')

@section('content')
@php
    $blankLine = ['product_id' => '', 'batch_number' => '', 'received_quantity' => '', 'accepted_quantity' => '', 'manufactured_at' => '', 'expires_at' => '', 'unit_cost' => '', 'notes' => ''];
    $previousLines = collect(old('items', []))->filter(fn ($line) => is_array($line))->take(50)->map(fn ($line) => array_intersect_key($line, $blankLine) + $blankLine)->values();
    $lines = $previousLines->isEmpty() ? [$blankLine] : $previousLines->all();
@endphp
<div class="space-y-4">
    <div class="flex flex-wrap gap-2">
        <a class="fm-button" href="{{ route('web.staff.inventory') }}">Warehouse stock</a>
        <a class="fm-button" href="{{ route('web.ops.warehouseReceipts.index') }}">Receipt history</a>
        <a class="fm-button" href="{{ route('web.workspace', ['tab' => 'returns', 'status' => 'in_transit']) }}">Receive franchise returns</a>
    </div>
    <form action="{{ route('web.ops.warehouseReceipts.store') }}" method="post" class="space-y-4"
        x-data="{ lines: @js($lines), keys: @js(array_keys($lines)), nextKey: {{ count($lines) }}, blank: @js($blankLine), posting: false }"
        @submit="posting = true">
        @csrf
        <input type="hidden" name="idempotency_key" value="{{ old('idempotency_key', $idempotencyKey) }}">
        <section class="card-full p-4 space-y-4" aria-labelledby="arrival-heading">
            <div>
                <h2 class="font-semibold" id="arrival-heading">Goods arrival</h2>
                <p class="mt-1 text-sm" style="color:var(--text-secondary)">Post this receipt once the goods arrive and pass inspection. Only the accepted quantities increase central warehouse stock.</p>
            </div>
            @if($errors->any())
                <ul class="list-disc list-inside text-sm" style="color:var(--danger)" role="alert">
                    @foreach($errors->all() as $error)<li>{{ $error }}</li>@endforeach
                </ul>
            @endif
            <div class="grid gap-4 md:grid-cols-2">
                <label class="block text-sm font-medium">Source
                    <select name="source" required class="mt-1 block w-full">
                        <option value="">Select source</option>
                        @foreach(\App\Models\WarehouseReceipt::SOURCES as $code => $label)
                            <option value="{{ $code }}" @selected(old('source') === $code)>{{ $label }}</option>
                        @endforeach
                    </select>
                </label>
                <label class="block text-sm font-medium">Arrival date
                    <input name="received_at" type="date" max="{{ today()->toDateString() }}" value="{{ old('received_at', today()->toDateString()) }}" required class="mt-1 block w-full">
                </label>
                <label class="block text-sm font-medium">Supplier
                    <input name="supplier" value="{{ old('supplier') }}" maxlength="255" required class="mt-1 block w-full">
                </label>
                <label class="block text-sm font-medium">Shipment or invoice reference
                    <input name="reference" value="{{ old('reference') }}" maxlength="255" required class="mt-1 block w-full">
                </label>
            </div>
            <label class="block text-sm font-medium">Receipt notes
                <textarea name="notes" rows="2" maxlength="2000" class="mt-1 block w-full">{{ old('notes') }}</textarea>
            </label>
        </section>
        <section class="card-full p-4 space-y-4" aria-labelledby="receipt-lines-heading">
            <h2 class="font-semibold" id="receipt-lines-heading">Products received</h2>
            <template x-for="(line, index) in lines" :key="keys[index]">
                <fieldset class="border rounded-lg p-4 space-y-4" style="border-color:var(--border-color)">
                    <legend class="px-2 text-sm font-semibold" x-text="'Line ' + (index + 1)"></legend>
                    <div class="grid gap-4 md:grid-cols-2 lg:grid-cols-4">
                        <label class="block text-sm font-medium md:col-span-2">Product / SKU
                            <select :name="`items[${index}][product_id]`" x-model="line.product_id" required class="mt-1 block w-full">
                                <option value="">Choose a product</option>
                                @foreach($products as $product)
                                    <option value="{{ $product->id }}">{{ $product->name }} ({{ $product->sku }} · {{ $product->unit_of_measure }})</option>
                                @endforeach
                            </select>
                        </label>
                        <label class="block text-sm font-medium">Batch / lot number
                            <input :name="`items[${index}][batch_number]`" x-model="line.batch_number" required maxlength="255" class="mt-1 block w-full">
                        </label>
                        <label class="block text-sm font-medium">Unit cost (UGX)
                            <input :name="`items[${index}][unit_cost]`" x-model="line.unit_cost" type="number" min="0" max="999999999" step="0.01" class="mt-1 block w-full">
                        </label>
                        <label class="block text-sm font-medium">Received quantity
                            <input :name="`items[${index}][received_quantity]`" x-model="line.received_quantity" type="number" min="0.01" max="999999999" step="0.01" required class="mt-1 block w-full">
                        </label>
                        <label class="block text-sm font-medium">Accepted quantity
                            <input :name="`items[${index}][accepted_quantity]`" x-model="line.accepted_quantity" type="number" min="0" :max="line.received_quantity || 999999999" step="0.01" required class="mt-1 block w-full">
                        </label>
                        <label class="block text-sm font-medium">Manufactured on
                            <input :name="`items[${index}][manufactured_at]`" x-model="line.manufactured_at" type="date" class="mt-1 block w-full">
                        </label>
                        <label class="block text-sm font-medium">Expiry date
                            <input :name="`items[${index}][expires_at]`" x-model="line.expires_at" type="date" class="mt-1 block w-full">
                        </label>
                    </div>
                    <label class="block text-sm font-medium">
                        <span x-text="Number(line.accepted_quantity) < Number(line.received_quantity) ? 'Reason for any rejected units (required)' : 'Line notes'"></span>
                        <textarea :name="`items[${index}][notes]`" x-model="line.notes" :required="Number(line.accepted_quantity) < Number(line.received_quantity)" maxlength="1000" rows="2" class="mt-1 block w-full"></textarea>
                    </label>
                    <button type="button" class="fm-button" x-show="lines.length > 1" :aria-label="`Remove line ${index + 1}`" @click="lines.splice(index, 1); keys.splice(index, 1)">Remove line</button>
                </fieldset>
            </template>
            <div class="flex flex-wrap gap-3">
                <button type="button" class="fm-button" :disabled="lines.length >= 50" @click="lines.push({ ...blank }); keys.push(nextKey++)">Add product line</button>
                <button type="submit" class="btn-primary" :disabled="posting || {{ $products->isEmpty() ? 'true' : 'false' }}">Confirm and post receipt</button>
            </div>
        </section>
    </form>
</div>
@endsection
