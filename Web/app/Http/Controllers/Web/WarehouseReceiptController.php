<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Http\Requests\StoreWarehouseReceiptRequest;
use App\Models\Product;
use App\Models\WarehouseReceipt;
use App\Services\WarehouseReceiptService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\View\View;

class WarehouseReceiptController extends Controller
{
    public function index(Request $request): View
    {
        $data = $request->validate(['source' => ['nullable', Rule::in(array_keys(WarehouseReceipt::SOURCES))]]);
        $source = $data['source'] ?? null;
        $receipts = WarehouseReceipt::history($source)->paginate(25)->withQueryString();

        return view('staff.warehouse-receipts', compact('receipts', 'source'));
    }

    public function create(): View
    {
        $products = Product::where('is_active', true)->orderBy('name')->get(['id', 'sku', 'name', 'unit_of_measure']);
        $idempotencyKey = (string) Str::uuid();

        return view('staff.warehouse-receipt-create', compact('products', 'idempotencyKey'));
    }

    public function store(StoreWarehouseReceiptRequest $request, WarehouseReceiptService $service): RedirectResponse
    {
        $receipt = $service->post($request->user(), $request->validated());

        return redirect()->route('web.ops.warehouseReceipts.show', $receipt)
            ->with('success', $receipt->wasRecentlyCreated ? 'Warehouse receipt posted.' : 'Warehouse receipt already posted.');
    }

    public function show(WarehouseReceipt $warehouseReceipt): View
    {
        return view('staff.warehouse-receipt-show', ['receipt' => $warehouseReceipt->loadDetails()]);
    }

    public function reverse(Request $request, WarehouseReceipt $warehouseReceipt, WarehouseReceiptService $service): RedirectResponse
    {
        abort_unless($request->user()->isAdmin(), 403);
        $data = $request->validate(['reason' => 'required|string|max:1000']);
        $service->reverse($request->user(), $warehouseReceipt, $data['reason']);

        return back()->with('success', 'Warehouse receipt reversed.');
    }
}
