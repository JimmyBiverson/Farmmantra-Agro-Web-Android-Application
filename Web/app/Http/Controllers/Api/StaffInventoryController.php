<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\FranchiseInventory;
use App\Models\WarehouseInventory;
use App\Services\WarehouseReceiptService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class StaffInventoryController extends Controller
{
    public function warehouseStock(): JsonResponse
    {
        $stock = WarehouseInventory::with('product.category')->latest()->paginate(50);

        return response()->json($stock);
    }

    public function franchiseStock(): JsonResponse
    {
        $stock = FranchiseInventory::with(['franchise', 'product.category'])->latest()->paginate(50);

        return response()->json($stock);
    }

    public function updateWarehouseStock(Request $request, WarehouseReceiptService $service): JsonResponse
    {
        $data = $request->validate([
            'product_id' => 'required|exists:products,id',
            'quantity' => 'required|numeric|decimal:0,2|min:0|max:999999999',
            'reorder_level' => 'nullable|numeric|decimal:0,2|min:0|max:999999999',
            'reason' => 'nullable|string|max:1000',
        ]);

        $inventory = $service->adjust($request->user(), (int) $data['product_id'], (float) $data['quantity'], isset($data['reorder_level']) ? (float) $data['reorder_level'] : null, $data['reason'] ?? null);

        return response()->json(['message' => 'Warehouse stock updated.', 'data' => $inventory]);
    }
}
