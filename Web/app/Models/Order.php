<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Query\Builder as QueryBuilder;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

class Order extends Model
{
    use HasFactory;

    protected $fillable = [
        'review_stage', 'review_history', 'closed_at', 'received_amount',
        'inventory_reserved_at', 'arrived_at', 'arrival_reported_by',
        'order_number', 'franchise_id', 'ordered_by', 'status',
        'delivery_status', 'delivery_declined_reason',
        'received_at', 'served_at', 'completed_at', 'notes',
        'expected_delivery_date', 'approved_by', 'approved_at',
        'declined_by', 'declined_at', 'decline_reason',
        'finance_verified_by', 'finance_verified_at',
        'total_amount', 'tax_amount', 'payment_terms', 'amount_paid',
        'dispatched_by', 'dispatched_at', 'dispatch_means', 'dispatch_vehicle', 'dispatch_remarks',
        'approval_signature', 'dispatch_signature', 'delivery_signature', 'delivery_confirmed_by',
    ];

    public const DISPATCH_MEANS = ['truck' => 'Truck', 'bus' => 'Bus', 'pickup' => 'Pick-up', 'motorcycle' => 'Motorcycle', 'collected' => 'Collected by franchise', 'other' => 'Other'];

    public const TRACKING_FIELDS = ['fulfillment_status', 'settlement_status', 'next_action', 'can_dispatch', 'dispatch_blocker', 'cash_payment_remaining', 'balance_due', 'payment_due_at'];

    private const DISPATCHED_STATUSES = ['out_for_delivery', 'delivered', 'confirmed', 'delivery_declined'];

    protected $hidden = ['tracking_cash_paid', 'tracking_payment_review', 'tracking_payment_verified', 'tracking_payment_rejected', 'tracking_payment_info_requested'];

    protected $casts = [
        'review_history' => 'array', 'closed_at' => 'datetime',
        'total_amount' => 'decimal:2',
        'tax_amount' => 'decimal:2',
        'amount_paid' => 'decimal:2',
        'dispatched_at' => 'datetime',
        'expected_delivery_date' => 'datetime',
        'approved_at' => 'datetime',
        'declined_at' => 'datetime',
        'finance_verified_at' => 'datetime',
        'received_at' => 'datetime',
        'served_at' => 'datetime',
        'completed_at' => 'datetime',
        'inventory_reserved_at' => 'datetime',
        'arrived_at' => 'datetime',
    ];

    public function franchise()
    {
        return $this->belongsTo(Franchise::class);
    }

    public function orderedByUser()
    {
        return $this->belongsTo(User::class, 'ordered_by');
    }

    public function approvedByUser()
    {
        return $this->belongsTo(User::class, 'approved_by');
    }

    public function declinedByUser()
    {
        return $this->belongsTo(User::class, 'declined_by');
    }

    public function dispatchedByUser()
    {
        return $this->belongsTo(User::class, 'dispatched_by');
    }

    public function deliveryConfirmedByUser()
    {
        return $this->belongsTo(User::class, 'delivery_confirmed_by');
    }

    public function arrivalReportedByUser()
    {
        return $this->belongsTo(User::class, 'arrival_reported_by');
    }

    public function signatures()
    {
        return $this->morphMany(DigitalSignature::class, 'signable')->orderBy('signed_at');
    }

    public static function dispatchTargetDays(): int
    {
        return max(1, (int) Setting::get('dispatch_target_days', 15));
    }

    /** Date by which the order should be dispatched (client target: 15 days). */
    public function getDispatchDueAtAttribute(): ?Carbon
    {
        return $this->created_at?->copy()->addDays(self::dispatchTargetDays());
    }

    public function getIsDispatchOverdueAttribute(): bool
    {
        if (in_array($this->status, ['declined'], true) || $this->dispatched_at || in_array($this->delivery_status, ['out_for_delivery', 'delivered', 'confirmed'], true)) {
            return false;
        }

        return $this->dispatch_due_at !== null && now()->greaterThan($this->dispatch_due_at);
    }

    /** Orders not yet dispatched and older than the dispatch target. */
    public function scopeDispatchOverdue($query)
    {
        return $query->whereIn('status', ['pending', 'approved'])
            ->whereNull('dispatched_at')
            ->whereNotIn('delivery_status', ['out_for_delivery', 'delivered', 'confirmed'])
            ->where('created_at', '<', now()->subDays(self::dispatchTargetDays()));
    }

    public function scopeReadyToDispatch(Builder $query): Builder
    {
        $cashPaid = self::cashPaidQuery();

        return $query->where('status', 'approved')
            ->whereNull('dispatched_at')
            ->whereNotIn('delivery_status', self::DISPATCHED_STATUSES)
            ->where(fn (Builder $order) => $order->where('payment_terms', '!=', 'cash')
                ->orWhereNull('payment_terms')
                ->orWhereRaw('('.$cashPaid->toSql().') >= orders.total_amount', $cashPaid->getBindings()));
    }

    public function scopeWithTracking(Builder $query): Builder
    {
        return $query->withCashPaymentTotal()->withExists([
            'payments as tracking_payment_review' => fn (Builder $payments) => $payments->where('payment_submissions.status', 'pending'),
            'payments as tracking_payment_verified' => fn (Builder $payments) => $payments->where('payment_submissions.status', 'verified'),
            'payments as tracking_payment_rejected' => fn (Builder $payments) => $payments->where('payment_submissions.status', 'rejected'),
            'payments as tracking_payment_info_requested' => fn (Builder $payments) => $payments->where('payment_submissions.status', 'info_requested'),
        ]);
    }

    public function scopeWithCashPaymentTotal(Builder $query): Builder
    {
        if ($query->getQuery()->columns === null) {
            $query->select('orders.*');
        }

        return $query->selectSub(self::cashPaidQuery(), 'tracking_cash_paid');
    }

    private static function cashPaidQuery(): QueryBuilder
    {
        $allocated = DB::table('payment_order')
            ->join('payment_submissions', 'payment_submissions.id', '=', 'payment_order.payment_submission_id')
            ->whereColumn('payment_order.order_id', 'orders.id')
            ->whereColumn('payment_submissions.franchise_id', 'orders.franchise_id')
            ->where('payment_submissions.status', 'accepted')
            ->selectRaw('coalesce(sum(case when not exists (
                select 1 from payment_order as other_links
                where other_links.payment_submission_id = payment_order.payment_submission_id
                and other_links.order_id <> payment_order.order_id
            ) then coalesce(payment_submissions.verified_amount, payment_submissions.amount)
            else payment_order.allocated_amount end), 0)');

        $legacy = DB::table('payment_submissions')
            ->whereColumn('payment_submissions.order_id', 'orders.id')
            ->whereColumn('payment_submissions.franchise_id', 'orders.franchise_id')
            ->where('payment_submissions.status', 'accepted')
            ->whereNotExists(fn (QueryBuilder $links) => $links->selectRaw('1')->from('payment_order')
                ->whereColumn('payment_order.payment_submission_id', 'payment_submissions.id'))
            ->selectRaw('coalesce(sum(coalesce(payment_submissions.verified_amount, payment_submissions.amount)), 0)');

        return DB::query()->selectRaw('('.$allocated->toSql().') + ('.$legacy->toSql().')', [...$allocated->getBindings(), ...$legacy->getBindings()]);
    }

    public function getCashPaymentRemainingAttribute(): ?float
    {
        if ($this->payment_terms !== 'cash') {
            return null;
        }

        $paid = $this->attributes['tracking_cash_paid'] ?? self::query()->whereKey($this->id)->selectSub(self::cashPaidQuery(), 'cash_paid')->value('cash_paid');

        return max(0, round((float) $this->total_amount - (float) $paid, 2));
    }

    public function getCanDispatchAttribute(): bool
    {
        return $this->status === 'approved' && $this->dispatched_at === null
            && ! in_array($this->delivery_status, self::DISPATCHED_STATUSES, true)
            && ($this->cash_payment_remaining ?? 0.0) === 0.0;
    }

    public function getDispatchBlockerAttribute(): ?string
    {
        return $this->fulfillment_status === 'awaiting_payment'
            ? 'Finance must accept the full payment linked to this cash order before dispatch.'
            : null;
    }

    public function getFulfillmentStatusAttribute(): string
    {
        return match (true) {
            $this->status === 'declined' => 'declined',
            $this->delivery_status === 'delivery_declined' => 'delivery_declined',
            $this->delivery_status === 'confirmed', $this->received_at !== null => 'received',
            $this->delivery_status === 'delivered' => 'arrived',
            $this->status === 'delivered' => 'received',
            $this->delivery_status === 'out_for_delivery', $this->dispatched_at !== null => 'in_transit',
            $this->status !== 'approved' => 'pending_review',
            $this->can_dispatch => 'ready_for_dispatch',
            default => 'awaiting_payment',
        };
    }

    public function getSettlementStatusAttribute(): string
    {
        $cashBeforeReceipt = $this->payment_terms === 'cash' && $this->fulfillment_status !== 'received';
        $balance = $cashBeforeReceipt ? $this->cash_payment_remaining : $this->balance_due;
        $due = $cashBeforeReceipt ? (float) $this->total_amount : (float) ($this->received_amount ?? $this->total_amount);

        return match (true) {
            $balance === 0.0 => 'settled',
            $this->hasPaymentWithStatus('verified', 'tracking_payment_verified') => 'verified_pending_acceptance',
            $this->hasPaymentWithStatus('pending', 'tracking_payment_review') => 'pending_verification',
            $this->hasPaymentWithStatus('info_requested', 'tracking_payment_info_requested') => 'payment_info_requested',
            $balance < $due => 'partially_paid',
            $this->hasPaymentWithStatus('rejected', 'tracking_payment_rejected') => 'payment_rejected',
            default => 'unpaid',
        };
    }

    public function getNextActionAttribute(): string
    {
        return match ($this->fulfillment_status) {
            'pending_review' => 'await_review',
            'awaiting_payment' => $this->paymentNextAction('submit_payment'),
            'ready_for_dispatch' => 'dispatch',
            'in_transit' => 'await_delivery',
            'arrived' => 'confirm_receipt',
            'received' => $this->balance_due > 0 ? $this->paymentNextAction('pay_balance') : 'none',
            'delivery_declined' => 'resolve_delivery_issue',
            default => 'none',
        };
    }

    private function paymentNextAction(string $default): string
    {
        return match ($this->settlement_status) {
            'pending_verification' => 'finance_verify',
            'verified_pending_acceptance' => 'finance_accept',
            'payment_info_requested' => 'provide_payment_info',
            default => $default,
        };
    }

    private function hasPaymentWithStatus(string $status, string $attribute): bool
    {
        return array_key_exists($attribute, $this->attributes)
            ? (bool) $this->attributes[$attribute]
            : $this->payments()->where('payment_submissions.status', $status)->exists();
    }

    public function getPaymentDueAtAttribute(): ?Carbon
    {
        return $this->payment_terms !== 'cash' ? $this->received_at?->copy()->addDays(15) : null;
    }

    public function getBalanceDueAttribute(): float
    {
        return max(0, round((float) ($this->received_amount ?? $this->total_amount) - (float) $this->amount_paid, 2));
    }

    public function financeVerifiedByUser()
    {
        return $this->belongsTo(User::class, 'finance_verified_by');
    }

    public function paymentSubmissions()
    {
        return $this->hasMany(PaymentSubmission::class, 'order_id');
    }

    public function payments()
    {
        return $this->belongsToMany(PaymentSubmission::class, 'payment_order')
            ->withPivot('allocated_amount')
            ->withTimestamps();
    }

    public function acceptedPayments()
    {
        return $this->payments()->where('payment_submissions.status', 'accepted');
    }

    public function items()
    {
        return $this->hasMany(OrderItem::class);
    }

    public function stockReceipt()
    {
        return $this->hasOne(StockReceipt::class);
    }

    public function scopePending($query)
    {
        return $query->where('status', 'pending');
    }

    public function scopeForFranchise($query, $franchiseId)
    {
        return $query->where('franchise_id', $franchiseId);
    }

    /**
     * Base order value (excluding tax).
     */
    public function getSubtotalAmountAttribute(): float
    {
        return round((float) $this->total_amount - (float) $this->tax_amount, 2);
    }

    /**
     * True when finance has accepted an accepted payment for this order.
     */
    public function getPaymentVerifiedAttribute(): bool
    {
        return $this->acceptedPayments()->exists()
            || ($this->finance_verified_by !== null && $this->delivery_status !== 'pending');
    }

    public static function generateOrderNumber(): string
    {
        $prefix = 'ORD-'.date('Ym');
        $last = self::where('order_number', 'like', $prefix.'%')
            ->orderByDesc('id')
            ->first();

        if ($last) {
            $sequence = intval(substr($last->order_number, -4)) + 1;
        } else {
            $sequence = 1;
        }

        return $prefix.'-'.str_pad($sequence, 4, '0', STR_PAD_LEFT);
    }
}
