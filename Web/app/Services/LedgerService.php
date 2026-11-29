<?php

namespace App\Services;

use App\Models\AccountTransaction;
use App\Models\Franchise;
use App\Models\Order;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/**
 * Single place where a franchise's amount owed changes. Every change writes
 * a statement line and keeps franchises.account_balance in step with it.
 */
class LedgerService
{
    /**
     * @return array{committed_credit: float, net_committed_amount: float, credit_exposure: float, available_credit: ?float, credit_used_percentage: float}
     */
    public static function creditPosition(Franchise $franchise, ?int $excludedOrderId = null): array
    {
        $committed = (float) self::openCreditOrders()
            ->where('franchise_id', $franchise->id)
            ->when($excludedOrderId !== null, fn ($orders) => $orders->whereKeyNot($excludedOrderId))
            ->sum('total_amount');

        $cashAdvances = self::cashAdvances(self::unreceivedCashOrders()->where('franchise_id', $franchise->id)->get());

        return self::summarizeCreditPosition($franchise, $committed, $cashAdvances);
    }

    public static function creditRiskEntries(): Collection
    {
        $franchises = Franchise::query()->get(['id', 'name', 'code', 'account_balance', 'credit_limit']);
        $committed = self::openCreditOrders()->selectRaw('franchise_id, SUM(total_amount) as amount')
            ->groupBy('franchise_id')->pluck('amount', 'franchise_id');
        $cashAdvances = self::unreceivedCashOrders()->get()->groupBy('franchise_id')
            ->map(fn (Collection $orders) => self::cashAdvances($orders));
        $overdueBalance = Order::where('received_at', '<=', now()->subDays(15))
            ->whereRaw('COALESCE(received_amount, total_amount) > amount_paid')
            ->selectRaw('franchise_id, SUM(COALESCE(received_amount, total_amount) - amount_paid) as amount')
            ->groupBy('franchise_id')->pluck('amount', 'franchise_id');

        return $franchises->map(function (Franchise $franchise) use ($committed, $cashAdvances, $overdueBalance): array {
            $position = self::summarizeCreditPosition($franchise, (float) $committed->get($franchise->id, 0), (float) $cashAdvances->get($franchise->id, 0));

            return [
                'id' => $franchise->id,
                'name' => $franchise->name,
                'code' => $franchise->code,
                'balance' => $franchise->account_balance,
                'credit_limit' => $franchise->credit_limit,
                'utilization' => $position['credit_used_percentage'],
                'available_credit' => $position['available_credit'],
                'committed_credit' => $position['committed_credit'],
                'credit_exposure' => $position['credit_exposure'],
                'overdue_amount' => round((float) $overdueBalance->get($franchise->id, 0), 2),
            ];
        })->filter(fn (array $row) => $row['balance'] > 0 || $row['committed_credit'] > 0 || $row['credit_exposure'] > 0 || $row['overdue_amount'] > 0)
            ->sortByDesc('credit_exposure')->values();
    }

    private static function openCreditOrders(): Builder
    {
        return Order::where(fn (Builder $orders) => $orders->where('payment_terms', 'credit')->orWhereNull('payment_terms'))
            ->whereIn('status', ['pending', 'approved', 'adjusted'])
            ->whereNull('received_at');
    }

    private static function unreceivedCashOrders(): Builder
    {
        return Order::query()->select(['orders.id', 'orders.franchise_id', 'orders.total_amount', 'orders.payment_terms'])
            ->where('payment_terms', 'cash')
            ->where('status', 'approved')
            ->whereNull('received_at')
            ->withCashPaymentTotal();
    }

    private static function cashAdvances(Collection $orders): float
    {
        return (float) $orders->sum(fn (Order $order) => (float) $order->total_amount - $order->cash_payment_remaining);
    }

    private static function summarizeCreditPosition(Franchise $franchise, float $committed, float $cashAdvances): array
    {
        // Cash advances pay their own orders and do not fund new credit.
        $netCommitted = round((float) $franchise->account_balance + $committed + $cashAdvances, 2);
        $exposure = max(0.0, $netCommitted);
        $limit = (float) $franchise->credit_limit;

        return [
            'committed_credit' => round($committed, 2),
            'net_committed_amount' => $netCommitted,
            'credit_exposure' => $exposure,
            'available_credit' => $limit > 0 ? max(0.0, round($limit - $netCommitted, 2)) : null,
            'credit_used_percentage' => $limit > 0 ? round(($exposure / $limit) * 100, 1) : 0.0,
        ];
    }

    /** Increase the amount owed (purchase / opening balance). */
    public static function charge(Franchise $franchise, string $type, float $amount, string $description, ?Model $reference = null, ?string $referenceNumber = null, ?int $userId = null): AccountTransaction
    {
        return self::post($franchise, $type, round($amount, 2), 0, $description, $reference, $referenceNumber, $userId);
    }

    /** Reduce the amount owed (payment / credit note / sales return). */
    public static function settle(Franchise $franchise, string $type, float $amount, string $description, ?Model $reference = null, ?string $referenceNumber = null, ?int $userId = null): AccountTransaction
    {
        return self::post($franchise, $type, 0, round($amount, 2), $description, $reference, $referenceNumber, $userId);
    }

    private static function post(Franchise $franchise, string $type, float $credit, float $debit, string $description, ?Model $reference, ?string $referenceNumber, ?int $userId): AccountTransaction
    {
        return DB::transaction(function () use ($franchise, $type, $credit, $debit, $description, $reference, $referenceNumber, $userId) {
            $locked = Franchise::whereKey($franchise->id)->lockForUpdate()->firstOrFail();
            $locked->account_balance = round((float) $locked->account_balance + $credit - $debit, 2);
            $locked->save();
            $franchise->account_balance = $locked->account_balance;

            return AccountTransaction::create([
                'franchise_id' => $locked->id,
                'type' => $type,
                'reference_number' => $referenceNumber,
                'reference_type' => $reference ? get_class($reference) : null,
                'reference_id' => $reference?->getKey(),
                'description' => $description,
                'credit' => $credit,
                'debit' => $debit,
                'transaction_date' => now()->toDateString(),
                'created_by' => $userId ?? auth()->id(),
            ]);
        });
    }

    /**
     * Statement for a period: opening balance brought forward, lines with a
     * running balance, totals and closing balance.
     */
    public static function statement(Franchise $franchise, ?string $from = null, ?string $to = null): array
    {
        $fromDate = $from ? Carbon::parse($from)->startOfDay() : null;
        $toDate = $to ? Carbon::parse($to)->endOfDay() : null;

        $opening = 0.0;
        if ($fromDate) {
            $opening = (float) AccountTransaction::where('franchise_id', $franchise->id)
                ->where('transaction_date', '<', $fromDate->toDateString())
                ->sum(DB::raw('credit - debit'));
        }

        $lines = AccountTransaction::where('franchise_id', $franchise->id)
            ->when($fromDate, fn ($q) => $q->where('transaction_date', '>=', $fromDate->toDateString()))
            ->when($toDate, fn ($q) => $q->where('transaction_date', '<=', $toDate->toDateString()))
            ->orderBy('transaction_date')
            ->orderBy('id')
            ->get();

        $running = $opening;
        $rows = $lines->map(function (AccountTransaction $t) use (&$running) {
            $running = round($running + (float) $t->credit - (float) $t->debit, 2);

            return [
                'id' => $t->id,
                'date' => $t->transaction_date?->toDateString(),
                'type' => $t->type,
                'type_label' => $t->type_label,
                'reference_number' => $t->reference_number,
                'description' => $t->description,
                'credit' => (float) $t->credit,
                'debit' => (float) $t->debit,
                'balance' => $running,
            ];
        })->values();

        return [
            'franchise' => [
                'id' => $franchise->id,
                'name' => $franchise->name,
                'code' => $franchise->code,
                'contact_person' => $franchise->contact_person,
                'phone' => $franchise->phone,
                'email' => $franchise->email,
                'location' => trim(implode(', ', array_filter([$franchise->address, $franchise->district?->name, $franchise->regionModel?->name ?? $franchise->region])), ', '),
                'credit_limit' => (float) $franchise->credit_limit,
            ],
            'period' => [
                'from' => $fromDate?->toDateString(),
                'to' => ($toDate ?? now())->toDateString(),
            ],
            'opening_balance' => round($opening, 2),
            'transactions' => $rows,
            'totals' => [
                'credit' => round((float) $lines->sum('credit'), 2),
                'debit' => round((float) $lines->sum('debit'), 2),
            ],
            'closing_balance' => round($running, 2),
            'current_balance' => (float) $franchise->fresh()->account_balance,
        ];
    }
}
