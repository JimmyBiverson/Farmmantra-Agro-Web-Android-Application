<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\StoreWarehouseReceiptRequest;
use App\Models\WarehouseReceipt;
use App\Services\WarehouseReceiptService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class WarehouseReceiptController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate(['source' => ['nullable', Rule::in(array_keys(WarehouseReceipt::SOURCES))]]);

        return response()->json(WarehouseReceipt::history($data['source'] ?? null)->paginate(25)->withQueryString());
    }

    public function show(WarehouseReceipt $warehouseReceipt): JsonResponse
    {
        return response()->json(['data' => $warehouseReceipt->loadDetails()]);
    }

    public function store(StoreWarehouseReceiptRequest $request, WarehouseReceiptService $service): JsonResponse
    {
        $receipt = $service->post($request->user(), $request->validated());

        return response()->json([
            'message' => $receipt->wasRecentlyCreated ? 'Warehouse receipt posted.' : 'Warehouse receipt already posted.',
            'data' => $receipt,
        ], $receipt->wasRecentlyCreated ? 201 : 200);
    }
}
