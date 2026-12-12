<?php

namespace Database\Seeders;

use App\Models\Category;
use App\Models\Product;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;

class ClientPackSkuSeeder extends Seeder
{
    private const PACKS = [
        ['herbicides', 'ROUTHLESS', 'Glyphosate isopropylamine salt 480 g/L SL', ['HRB-ROU-020L' => '20 LTR', 'HRB-ROU-001L' => '1 LTR', 'HRB-ROU-500M' => '500 ML']],
        ['fungicides', 'CAPTAN', 'CAPTAN 80 % WG', ['FUN-CAP-001K' => '1 KG', 'FUN-CAP-500G' => '500 GM', 'FUN-CAP-250G' => '250 GM', 'FUN-CAP-100G' => '100 GM']],
        ['insecticides', 'FYNAL', 'Chlorantraniliprole 120G/L + Emamectin Benzoate 35G/L SC', ['INS-FYN-020L' => '20 LTR', 'INS-FYN-001L' => '1 LTR', 'INS-FYN-250M' => '250 ML']],
        ['herbicides', 'KUZO', 'Quizalofop-p-ethyl 3% + Bentazone 27% EC', ['HER-KUZ-020L' => '20 LTR', 'HER-KUZ-001L' => '1 LTR']],
        ['herbicides', 'MESONIC', 'Mesotrione 75G/L + Nicosulfuron 30 G/L OD', ['HER-MES-020L' => '20 LTR', 'HER-MES-001L' => '1 LTR']],
        ['insecticides', 'VENUM', 'Emamectin Benzoate 5% SG', ['INS-VEN-100G' => '100 GM']],
        ['herbicides', 'BARN', 'Mesotrione 40G/L + Nicosulfuron 20G/L + Terbuthylazine 200G/L OD', ['HER-BAR-020L' => '20 LTR', 'HER-BAR-001L' => '1 LTR']],
        ['insecticides', 'TURTEL', 'Acetamiprid 10% + Deltamethrin 2.5% SC', ['INS-TUR-020L' => '20 LTR', 'INS-TUR-001L' => '1 LTR', 'INS-TUR-500M' => '500 ML', 'INS-TUR-250M' => '250 ML', 'INS-TUR-100M' => '100 ML']],
        ['herbicides', 'MATRA', 'Glufosinate-ammonium 200G/L SL', ['HER-MAT-020L' => '20 LTR', 'HER-MAT-001L' => '1 LTR', 'HER-MAT-500M' => '500 ML']],
        ['herbicides', 'EAGLE', 'Terbuthylazine 500 g/L SC', ['HER-EAG-020L' => '20 LTR', 'HER-EAG-001L' => '1 LTR']],
        ['fungicides', 'FIGHTER', 'Bixafen 12.5% + Protioconazole 17.5% + Trifloxystrobin 15%', ['FUN-FIG-020L' => '20 LTR']],
        ['fungicides', 'TRIVO', 'Azoxystrobin 200G/L + Difenoconazole 125G/L SC', ['FUN-TRI-020L' => '20 LTR', 'FUN-TRI-001L' => '1 LTR', 'FUN-TRI-500M' => '500 ML', 'FUN-TRI-250M' => '250 ML']],
    ];

    public function run(): void
    {
        DB::transaction(function (): void {
            $categories = [];
            foreach (self::PACKS as [$category, $tradeName, $ingredient, $sizes]) {
                $categories[$category] ??= Category::firstOrCreate(['slug' => $category], ['name' => ucfirst($category)]);
                foreach ($sizes as $sku => $size) {
                    $product = Product::firstOrNew(['sku' => $sku]);
                    if (! $product->exists) {
                        $product->forceFill([
                            'name' => $tradeName.' '.$size,
                            'category_id' => $categories[$category]->id,
                            'unit_of_measure' => 'Pieces',
                            'standard_price' => 0,
                            'selling_price' => 0,
                            'farmer_price' => 0,
                            'is_active' => false,
                            'needs_pricing' => true,
                        ]);
                    }
                    $product->trade_name ??= $tradeName;
                    $product->pack_size ??= $size;
                    $product->active_ingredient ??= $ingredient;
                    $product->save();
                }
            }
        });
    }
}
