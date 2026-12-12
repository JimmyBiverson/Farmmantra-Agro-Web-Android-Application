@extends('layouts.app')
@section('title', 'Products')
@section('page-title', 'Products')

@section('content')
@include('partials.fm-ui')
<form class="fm-panel fm-row mb-4" method="GET" action="{{ route('web.franchise.products') }}">
    <label class="sr-only" for="catalogue-search">Search by trade name, SKU or pack size</label>
    <input class="fm-input flex-1" id="catalogue-search" type="search" name="q" value="{{ $search }}" placeholder="Search trade name, SKU or pack size">
    <button class="fm-btn" type="submit">Search</button>
</form>
<div class="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 gap-4">
    @forelse($products as $product)
        @php $label = $product->catalogueLabel(); @endphp
        <article class="fm-panel flex flex-col gap-2">
            @if($product->image_url)
                <img class="h-32 w-full object-contain rounded-lg" src="{{ $product->image_url }}" alt="{{ $label['trade_name'] }}" loading="lazy">
            @endif
            <strong>{{ $label['trade_name'] }}</strong>
            <p class="fm-muted">{{ $label['pack_size'] }} · {{ $label['sku'] }}</p>
            <p class="fm-muted">Franchise UGX {{ number_format($product->effective_price, 2) }}</p>
            <p class="fm-muted">Retail UGX {{ number_format($product->retail_price, 2) }} · Farmer UGX {{ number_format($product->farmer_unit_price, 2) }}</p>
            @if($product->price_changed_at)<p class="fm-muted">Price updated {{ \Illuminate\Support\Carbon::parse($product->price_changed_at)->format('d M Y') }}</p>@endif
            <a class="fm-btn fm-btn-ghost mt-auto" href="{{ route('web.franchise.orders', ['product' => $product->id]).'#new-order' }}">Add to new order</a>
        </article>
    @empty
        <p class="fm-muted col-span-full">No matching products.</p>
    @endforelse
</div>
<div class="mt-5">{{ $products->links() }}</div>
@endsection
