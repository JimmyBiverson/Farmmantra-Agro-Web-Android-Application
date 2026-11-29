@php
    $fulfillment = match ($order->fulfillment_status) {
        'pending_review' => match ($order->review_stage) {
            'sales_head' => ['Sales Head review', 'badge-warning'],
            'admin' => ['Admin review', 'badge-warning'],
            'warehouse' => ['Warehouse review', 'badge-warning'],
            default => ['Under review', 'badge-warning'],
        },
        'awaiting_payment' => ['Awaiting full payment', 'badge-warning'],
        'ready_for_dispatch' => ['Ready for dispatch', 'badge-primary'],
        'in_transit' => ['In transit', 'badge-info'],
        'arrived' => ['Arrived · receipt pending', 'badge-info'],
        'received' => ['Received by franchise', 'badge-success'],
        'delivery_declined' => ['Delivery issue', 'badge-danger'],
        default => ['Declined', 'badge-danger'],
    };
    $settlement = match ($order->settlement_status) {
        'settled' => 'Paid in full',
        'verified_pending_acceptance' => 'Verified · Finance acceptance pending',
        'pending_verification' => 'Finance verification pending',
        'payment_info_requested' => 'Finance requested more information',
        'partially_paid' => 'Partially paid',
        'payment_rejected' => 'Payment rejected',
        default => $order->payment_terms === 'cash' ? 'Payment due before dispatch' : 'On credit · unpaid',
    };
@endphp
<span class="badge {{ $fulfillment[1] }}">{{ $fulfillment[0] }}</span>
@if(!in_array($order->fulfillment_status, ['pending_review', 'declined'], true))
    <div class="fm-muted">{{ $settlement }}</div>
    @if($order->payment_due_at && $order->balance_due > 0)
        <div class="fm-muted">Due {{ $order->payment_due_at->format('d M Y') }}</div>
    @endif
@endif
