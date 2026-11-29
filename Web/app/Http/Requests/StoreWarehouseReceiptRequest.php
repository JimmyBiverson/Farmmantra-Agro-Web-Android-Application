<?php

namespace App\Http\Requests;

use App\Models\WarehouseReceipt;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

class StoreWarehouseReceiptRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->canManageOrders() ?? false;
    }

    /**
     * Get the validation rules that apply to the request.
     *
     * @return array<string, array<mixed>|string>
     */
    public function rules(): array
    {
        return [
            'source' => ['required', Rule::in(array_keys(WarehouseReceipt::SOURCES))],
            'supplier' => 'required|string|max:255',
            'reference' => 'required|string|max:255',
            'received_at' => 'required|date_format:Y-m-d|before_or_equal:today',
            'idempotency_key' => 'required|string|max:64|alpha_dash:ascii',
            'notes' => 'nullable|string|max:2000',
            'items' => 'required|list|min:1|max:50',
            'items.*' => 'required|array:product_id,batch_number,manufactured_at,expires_at,received_quantity,accepted_quantity,unit_cost,notes',
            'items.*.product_id' => ['required', 'integer', Rule::exists('products', 'id')->where('is_active', true)],
            'items.*.batch_number' => 'required|string|max:255',
            'items.*.manufactured_at' => 'nullable|date_format:Y-m-d|before_or_equal:received_at',
            'items.*.expires_at' => 'nullable|date_format:Y-m-d',
            'items.*.received_quantity' => 'required|numeric|decimal:0,2|min:0.01|max:999999999',
            'items.*.accepted_quantity' => 'required|numeric|decimal:0,2|min:0|max:999999999|lte:items.*.received_quantity',
            'items.*.unit_cost' => 'nullable|numeric|decimal:0,2|min:0|max:999999999',
            'items.*.notes' => 'nullable|string|max:1000',
        ];
    }

    public function after(): array
    {
        return [function (Validator $validator): void {
            if ($validator->errors()->isNotEmpty()) {
                return;
            }

            foreach ($validator->getData()['items'] as $index => $item) {
                $expiry = $item['expires_at'] ?? null;
                $receivedAt = $validator->getData()['received_at'];
                if ($expiry && ($expiry < ($item['manufactured_at'] ?? '') || ((float) $item['accepted_quantity'] > 0 && $expiry < $receivedAt))) {
                    $validator->errors()->add("items.$index.expires_at", 'Expiry must follow manufacture and cannot precede arrival for accepted stock.');
                }

                if ((float) $item['accepted_quantity'] < (float) $item['received_quantity'] && empty($item['notes'])) {
                    $validator->errors()->add("items.$index.notes", 'Enter a reason for the quantity not accepted.');
                }

                if ((float) $item['accepted_quantity'] * (float) ($item['unit_cost'] ?? 0) > 9999999999999.99) {
                    $validator->errors()->add("items.$index.unit_cost", 'The total cost for this line is too large.');
                }
            }
        }];
    }
}
