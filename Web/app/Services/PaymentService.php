<?php

namespace App\Services;

use App\Events\BusinessDataChanged;
use App\Events\OrderStatusChanged;
use App\Models\AccountTransaction;
use App\Models\Franchise;
use App\Models\Order;
use App\Models\PaymentSubmission;
use App\Models\User;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Franchise payments. Franchises may pay any amount at any time (e.g. daily,
 * as their own customers pay them). Accepted payments reduce the account
 * balance and are applied to orders oldest-first, so each order shows what
 * has been paid and what is still due.
 */
class PaymentService
{
    /** Cash payments are made by mobile money or bank transfer. */
    public const METHODS = ['mobile_money' => 'Mobile Money', 'bank_transfer' => 'Bank Transfer'];

    public static function submit(User $user, array $data, ?UploadedFile $proof = null): PaymentSubmission
    {
        if (! array_key_exists($data['payment_method'] ?? '', self::METHODS)) {
            throw ValidationException::withMessages(['payment_method' => 'Payment method must be mobile money or bank transfer.']);
        }

        $orderIds = array_values(array_unique(array_filter((array) ($data['order_ids'] ?? []))));
        if (! empty($data['order_id'] ?? null) && empty($orderIds)) {
            $orderIds = [$data['order_id']];
        }

        if (! empty($orderIds)) {
            $valid = Order::whereIn('id', $orderIds)
                ->where('franchise_id', $user->franchise_id)
                ->whereIn('status', ['approved', 'delivered'])
                ->count();
            if ($valid !== count($orderIds)) {
                throw ValidationException::withMessages([
                    'order_ids' => 'One or more orders are invalid, not approved, or do not belong to your franchise.',
                ]);
            }
        }

        $proofPath = $proof?->store('payment-proofs', 'local');
        $payment = DB::transaction(function () use ($user, $data, $orderIds, $proofPath) {
            $payment = PaymentSubmission::create([
                'payment_number' => PaymentSubmission::generatePaymentNumber(),
                'franchise_id' => $user->franchise_id,
                'order_id' => $orderIds[0] ?? null,
                'amount' => $data['amount'],
                'payment_method' => $data['payment_method'],
                'transaction_reference' => $data['transaction_reference'] ?? null,
                'bank_name' => $data['bank_name'] ?? null,
                'proof_of_payment_path' => $proofPath,
                'finance_notes' => null,
                'status' => 'pending',
                'submitted_at' => now(),
            ]);
            $payment->orders()->attach($orderIds, ['allocated_amount' => 0]);

            return $payment;
        });

        ActivityLogger::paymentSubmitted($payment);

        $financeIds = User::whereHas('role', fn ($q) => $q->whereIn('name', ['Finance Department', 'System Administrator']))->pluck('id')->all();
        NotificationService::send(
            $financeIds,
            'New Payment '.$payment->payment_number,
            "{$user->franchise?->name} submitted a payment of ".number_format((float) $payment->amount, 0).' UGX.',
            'payment',
            PaymentSubmission::class,
            $payment->id,
            'finance/payments/detail',
        );

        BusinessDataChanged::publish('payments', (int) $payment->franchise_id);

        return $payment->load('orders');
    }

    public static function verify(PaymentSubmission $payment, User $actor, float $verifiedAmount, ?string $notes = null): PaymentSubmission
    {
        if ($payment->status !== 'pending') {
            throw ValidationException::withMessages(['payment' => 'Payment is not pending.']);
        }
        if ($verifiedAmount < 0 || $verifiedAmount > (float) $payment->amount) {
            throw ValidationException::withMessages(['verified_amount' => 'Verified amount must be between 0 and the submitted amount.']);
        }

        $updated = PaymentSubmission::whereKey($payment->id)->where('status', 'pending')->update([
            'status' => 'verified',
            'verified_by' => $actor->id,
            'verified_at' => now(),
            'verified_amount' => $verifiedAmount,
            'finance_notes' => $notes,
        ]);
        if (! $updated) {
            throw ValidationException::withMessages(['payment' => 'Payment is no longer pending.']);
        }
        $payment->refresh();

        ActivityLogger::paymentVerified($payment, $actor->id);

        NotificationService::send(
            [...OrderService::franchiseUserIds($payment->franchise_id), ...User::activeAdministrators()->pluck('id')->all()],
            'Payment Verified — '.$payment->payment_number,
            'Your payment of '.number_format($verifiedAmount, 0).' UGX was verified and is pending final acceptance.',
            'payment_verified',
            PaymentSubmission::class,
            $payment->id,
            'franchise/payments/detail',
        );

        BusinessDataChanged::publish('payments', (int) $payment->franchise_id);

        return $payment->fresh(['franchise', 'orders']);
    }

    /** @return array{0: PaymentSubmission, 1: Franchise} */
    public static function accept(PaymentSubmission $payment, User $actor): array
    {
        if ($payment->status !== 'verified') {
            throw ValidationException::withMessages(['payment' => 'Payment must be verified first.']);
        }

        [$payment, $readyOrders] = DB::transaction(function () use ($payment, $actor) {
            $franchise = Franchise::whereKey($payment->franchise_id)->lockForUpdate()->firstOrFail();
            $locked = PaymentSubmission::whereKey($payment->id)->lockForUpdate()->firstOrFail();
            if ($locked->status !== 'verified') {
                throw ValidationException::withMessages(['payment' => 'Payment must be verified first.']);
            }

            $linkedIds = $locked->orders()->pluck('orders.id')->all();
            if ($linkedIds === [] && $locked->order_id !== null) {
                $linkedIds = [$locked->order_id];
            }
            $linkedOrders = Order::forFranchise($franchise->id)->whereKey($linkedIds)->withTracking()->get();
            $awaitingCashIds = $linkedOrders->filter(fn (Order $order) => $order->fulfillment_status === 'awaiting_payment')->modelKeys();

            $signature = SignatureService::sign($actor, 'payment_accepted', $locked, [
                'amount' => (string) $locked->verified_amount,
                'reference' => $locked->transaction_reference,
            ]);

            $locked->update([
                'status' => 'accepted',
                'accepted_by' => $actor->id,
                'accepted_at' => now(),
                'acceptance_signature' => $signature->signature_number,
            ]);

            LedgerService::settle($franchise, 'payment', (float) $locked->verified_amount, "Payment {$locked->payment_number} (".(self::METHODS[$locked->payment_method] ?? $locked->payment_method).')', $locked, $locked->payment_number, $actor->id);

            foreach ($linkedOrders as $order) {
                $order->update([
                    'finance_verified_by' => $actor->id,
                    'finance_verified_at' => now(),
                ]);
            }

            self::allocateOutstanding($franchise);
            $readyOrders = Order::forFranchise($franchise->id)->whereKey($awaitingCashIds)->readyToDispatch()->get();
            foreach ($readyOrders as $order) {
                $order->update(['delivery_status' => 'ready_for_delivery']);
            }

            return [$locked->fresh(['franchise', 'orders']), $readyOrders];
        });

        ActivityLogger::paymentAccepted($payment, $actor->id);

        foreach ($readyOrders as $order) {
            DB::afterCommit(fn () => event(new OrderStatusChanged($order, $order->status, $order->delivery_status)));
            NotificationService::send(
                OrderService::franchiseUserIds($order->franchise_id),
                'Ready for Delivery — '.$order->order_number,
                'Your payment was accepted. Order '.$order->order_number.' is ready for dispatch.',
                'delivery',
                Order::class,
                $order->id,
                'franchise/orders/detail',
            );
        }

        NotificationService::send(
            [...OrderService::franchiseUserIds($payment->franchise_id), ...User::activeAdministrators()->pluck('id')->all()],
            'Payment Accepted — '.$payment->payment_number,
            'Your payment of '.number_format((float) $payment->verified_amount, 0).' UGX was accepted. New balance: '.number_format((float) $payment->franchise->fresh()->account_balance, 0).' UGX.',
            'payment',
            PaymentSubmission::class,
            $payment->id,
            'franchise/payments/detail',
        );

        if ($readyOrders->isNotEmpty()) {
            NotificationService::send(
                User::orderWatchers()->whereNotIn('id', User::activeAdministrators()->select('id'))->pluck('id')->all(),
                'Payment Accepted — Ready for Dispatch',
                'Payment '.$payment->payment_number.' was accepted. Linked orders are ready for dispatch.',
                'payment_verified',
                PaymentSubmission::class,
                $payment->id,
                'staff/orders/detail',
            );
        }

        BusinessDataChanged::publish('payments', (int) $payment->franchise_id);
        BusinessDataChanged::publish('orders', (int) $payment->franchise_id);

        return [$payment, $payment->franchise->fresh()];
    }

    public static function reject(PaymentSubmission $payment, User $actor, string $reason): PaymentSubmission
    {
        if (! in_array($payment->status, ['pending', 'verified', 'info_requested'], true)) {
            throw ValidationException::withMessages(['payment' => 'Payment cannot be rejected in its current status.']);
        }

        $updated = PaymentSubmission::whereKey($payment->id)->whereIn('status', ['pending', 'verified', 'info_requested'])->update([
            'status' => 'rejected',
            'rejected_by' => $actor->id,
            'rejected_at' => now(),
            'rejection_reason' => $reason,
        ]);
        if (! $updated) {
            throw ValidationException::withMessages(['payment' => 'Payment cannot be rejected in its current status.']);
        }
        $payment->refresh();

        ActivityLogger::paymentRejected($payment, $actor->id, $reason);

        NotificationService::send(
            [...OrderService::franchiseUserIds($payment->franchise_id), ...User::activeAdministrators()->pluck('id')->all()],
            'Payment Rejected — '.$payment->payment_number,
            'Your payment was rejected: '.$reason.'. Please review and re-submit.',
            'payment_rejected',
            PaymentSubmission::class,
            $payment->id,
            'franchise/payments/detail',
        );

        BusinessDataChanged::publish('payments', (int) $payment->franchise_id);

        return $payment->fresh('franchise');
    }

    /**
     * Re-apply everything the franchise has settled (payments, credit notes,
     * sales returns) to its orders, oldest first. Idempotent: amounts are
     * recomputed from the ledger every time.
     */
    public static function allocateOutstanding(Franchise $franchise): void
    {
        DB::transaction(function () use ($franchise) {
            Franchise::whereKey($franchise->id)->lockForUpdate()->firstOrFail();
            self::reconcileAllocations($franchise);
        });
    }

    private static function reconcileAllocations(Franchise $franchise): void
    {
        $settled = (float) AccountTransaction::where('franchise_id', $franchise->id)->sum('debit');
        // Settlements first clear any opening balance / adjustments.
        $settled -= (float) AccountTransaction::where('franchise_id', $franchise->id)
            ->whereIn('type', ['opening_balance', 'adjustment'])
            ->sum('credit');
        $charged = AccountTransaction::where('franchise_id', $franchise->id)
            ->where('type', 'purchase')
            ->where('reference_type', Order::class)
            ->selectRaw('reference_id, SUM(credit) as amount')
            ->groupBy('reference_id')
            ->pluck('amount', 'reference_id');

        $orders = Order::where('franchise_id', $franchise->id)
            ->whereIn('status', ['approved', 'delivered'])
            ->orderBy('created_at')
            ->orderBy('id')
            ->get();

        $allocated = array_fill_keys($orders->pluck('id')->all(), 0.0);
        $payments = PaymentSubmission::where('franchise_id', $franchise->id)->where('status', 'accepted')->with('orders')->orderBy('accepted_at')->orderBy('id')->get();
        $cashAllocationByPayment = [];

        // Money specifically linked to a cash order covers that order first.
        // Account credits and unlinked payments cannot release a cash shipment.
        foreach ($payments as $payment) {
            $remaining = (float) ($payment->verified_amount ?? $payment->amount);
            $cashAllocationByPayment[$payment->id] = 0.0;
            $links = $payment->orders;
            if ($links->isEmpty() && $payment->order_id !== null) {
                $links = $orders->where('id', $payment->order_id);
            }
            foreach ($links->where('payment_terms', 'cash')->sortBy('id') as $linked) {
                if (! array_key_exists($linked->id, $allocated)) {
                    continue;
                }
                $due = (float) ($charged[$linked->id] ?? $linked->received_amount ?? $linked->total_amount);
                $part = round(min(max(0, $due - $allocated[$linked->id]), $remaining), 2);
                $allocated[$linked->id] += $part;
                $cashAllocationByPayment[$payment->id] += $part;
                $remaining -= $part;
                if ($linked->pivot !== null) {
                    $payment->orders()->updateExistingPivot($linked->id, ['allocated_amount' => $part]);
                }
            }
        }

        $pool = max(0, round($settled - array_sum($cashAllocationByPayment), 2));
        foreach ($payments as $payment) {
            $remaining = min($pool, max(0, (float) ($payment->verified_amount ?? $payment->amount) - $cashAllocationByPayment[$payment->id]));
            foreach ($payment->orders->sortBy('id') as $linked) {
                if ($linked->payment_terms === 'cash' || ! array_key_exists($linked->id, $allocated)) {
                    continue;
                }
                $due = (float) ($charged[$linked->id] ?? $linked->received_amount ?? $linked->total_amount);
                $part = round(min(max(0, $due - $allocated[$linked->id]), $remaining), 2);
                $allocated[$linked->id] += $part;
                $remaining -= $part;
                $pool -= $part;
                $payment->orders()->updateExistingPivot($linked->id, ['allocated_amount' => $part]);
            }
        }
        foreach ($orders as $order) {
            $due = (float) ($charged[$order->id] ?? $order->received_amount ?? $order->total_amount);
            $extra = $order->payment_terms === 'cash' && $order->delivery_status !== 'confirmed'
                ? 0.0
                : round(min(max(0, $due - $allocated[$order->id]), $pool), 2);
            $pool = round($pool - $extra, 2);
            $paid = round($allocated[$order->id] + $extra, 2);
            $closed = $order->delivery_status === 'confirmed' && $paid >= $due;
            $order->forceFill(['amount_paid' => $paid, 'closed_at' => $closed ? ($order->closed_at ?? now()) : null])->saveQuietly();
        }
    }
}
