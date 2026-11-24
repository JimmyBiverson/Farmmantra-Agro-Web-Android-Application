@extends('layouts.app')
@section('title', 'Notifications')
@section('page-title', 'Notification center')
@section('content')
<div class="fm-welcome"><div><div class="fm-eyebrow">Stay connected</div><h2>Your notification center</h2><p>Order updates, payment confirmations, and activity across your workspace.</p></div><form method="POST" action="{{ route('web.notifications.readAll') }}">@csrf<button class="fm-button primary">Mark all as read</button></form></div>
<div class="flex gap-3 mb-5"><a class="fm-button" href="{{ route('web.notifications') }}">All notifications</a><a class="fm-button" href="{{ route('web.notifications', ['unread' => 1]) }}">Unread only</a></div>
<section class="card-full p-4 mb-5" aria-label="Device alerts">
    <div class="flex flex-wrap items-center gap-3">
        <button class="fm-button" type="button" id="fm-browser-alerts" aria-pressed="false" disabled>Enable browser alerts</button>
        <button class="fm-button" type="button" id="fm-notification-sound" aria-pressed="true">Mute website sound</button>
    </div>
    <p class="text-sm mt-2" id="fm-browser-alerts-status" style="color:var(--text-secondary)" role="status"></p>
</section>
<section class="card-full"><div class="card-body">@forelse($notifications as $notification)<article class="flex gap-4 py-5 border-b" style="border-color:var(--border-color)"><span class="fm-avatar"><i class="fas {{ $notification->read_at ? 'fa-envelope-open' : 'fa-envelope' }}"></i></span><div class="flex-1"><h3 class="font-semibold">{{ $notification->data['title'] ?? 'Notification' }}</h3><p class="text-sm mt-2" style="color:var(--text-secondary)">{{ $notification->data['message'] ?? '' }}</p><time class="text-xs block mt-2" style="color:var(--text-muted)" datetime="{{ $notification->created_at->toIso8601String() }}">{{ $notification->created_at->format('d M Y, H:i') }}</time>@php $type = $notification->data['type'] ?? ''; $role = auth()->user()->role?->name; $link = match(true) { str_contains($type, 'order'), str_contains($type, 'delivery') => $role === 'Franchise Partner' ? route('web.franchise.orders') : ($role === 'System Administrator' ? route('web.admin.orders') : route('web.staff.orders')), str_contains($type, 'payment') => $role === 'Franchise Partner' ? route('web.franchise.payments') : ($role === 'System Administrator' ? route('web.admin.payments') : route('web.finance.payments')), default => route('web.support.tickets') }; @endphp<a class="text-xs block mt-3" style="color:var(--accent)" href="{{ $link }}">View related activity →</a></div>@unless($notification->read_at)<form method="POST" action="{{ route('web.notifications.read', $notification->id) }}">@csrf<button class="fm-button">Mark as read</button></form>@endunless</article>@empty<div class="fm-chart-empty"><i class="fas fa-bell"></i><strong>You’re all caught up</strong><span>New activity will appear here.</span></div>@endforelse<div class="mt-5">{{ $notifications->links() }}</div></div></section>
@endsection
