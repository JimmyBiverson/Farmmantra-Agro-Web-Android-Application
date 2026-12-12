<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Validation\ValidationException;

class Product extends Model
{
    use HasFactory;

    protected $fillable = [
        'batch_number', 'manufactured_at', 'expires_at', 'active_ingredient',
        'name', 'trade_name', 'pack_size', 'sku', 'category_id', 'unit_of_measure',
        'packaging_details', 'description', 'selling_price', 'farmer_price',
        'standard_price', 'image', 'is_active',
        'tax_enabled', 'tax_type', 'tax_rate', 'tax_amount', 'base_price', 'final_price',
    ];

    protected $casts = [
        'selling_price' => 'decimal:2',
        'farmer_price' => 'decimal:2',
        'standard_price' => 'decimal:2',
        'tax_enabled' => 'boolean',
        'tax_rate' => 'decimal:2',
        'tax_amount' => 'decimal:2',
        'base_price' => 'decimal:2',
        'final_price' => 'decimal:2',
        'is_active' => 'boolean',
        'needs_pricing' => 'boolean',
    ];

    protected $appends = ['image_url', 'all_images', 'effective_price', 'franchise_price', 'retail_price', 'farmer_unit_price'];

    protected static function booted(): void
    {
        static::saving(function (Product $product): void {
            if ($product->is_active && $product->needs_pricing) {
                if (min((float) $product->standard_price, (float) $product->selling_price, (float) $product->farmer_price) <= 0) {
                    throw ValidationException::withMessages([
                        'standard_price' => 'Set the franchise, retailer and farmer prices before activating this SKU.',
                    ]);
                }
                $product->needs_pricing = false;
            }
        });

        static::updating(function (Product $product) {
            if ($product->isDirty(['standard_price', 'selling_price', 'farmer_price'])) {
                $product->price_changed_at = now();
            }
        });
    }

    public function category()
    {
        return $this->belongsTo(Category::class);
    }

    /** @return array{sku: string, trade_name: string, pack_size: string} */
    public function catalogueLabel(): array
    {
        return [
            'sku' => (string) $this->sku,
            'trade_name' => $this->trade_name ?: (string) $this->name,
            'pack_size' => $this->pack_size ?: ($this->packaging_details ?: (string) $this->unit_of_measure),
        ];
    }

    public function scopeSearchCatalogue($query, string $search)
    {
        return $query->where(function ($products) use ($search) {
            $products->where('name', 'like', "%{$search}%")
                ->orWhere('trade_name', 'like', "%{$search}%")
                ->orWhere('sku', 'like', "%{$search}%")
                ->orWhere('pack_size', 'like', "%{$search}%");
        });
    }

    public function images()
    {
        return $this->hasMany(ProductImage::class)->orderBy('sort_order');
    }

    public function priceSlabs()
    {
        return $this->hasMany(PriceSlab::class);
    }

    public function warehouseInventory()
    {
        return $this->hasOne(WarehouseInventory::class);
    }

    public function franchiseInventories()
    {
        return $this->hasMany(FranchiseInventory::class);
    }

    public function getBestPrice(float $quantity): float
    {
        $slab = $this->priceSlabs()
            ->where('is_active', true)
            ->where('min_quantity', '<=', $quantity)
            ->where(function ($q) use ($quantity) {
                $q->whereNull('max_quantity')
                    ->orWhere('max_quantity', '>=', $quantity);
            })
            ->orderByDesc('min_quantity')
            ->first();

        return $slab ? (float) $slab->slab_price : (float) $this->standard_price;
    }

    /** Franchise (base) price — what a franchise pays Farmmantra. */
    public function getFranchisePriceAttribute(): float
    {
        return (float) $this->standard_price;
    }

    /** Retail selling price (franchise → retailer customers). */
    public function getRetailPriceAttribute(): float
    {
        return (float) ($this->selling_price ?: $this->standard_price);
    }

    /** Farmer selling price (franchise → farmer customers). */
    public function getFarmerUnitPriceAttribute(): float
    {
        return (float) ($this->farmer_price ?: $this->getRetailPriceAttribute());
    }

    /**
     * Admin-fixed selling price for a customer type. Franchises cannot type a
     * price: they can only choose one of the listed tiers.
     */
    public function priceForTier(string $tier): float
    {
        return $tier === 'retailer' ? $this->retail_price : $this->farmer_unit_price;
    }

    public function getImageUrlAttribute(): ?string
    {
        if (empty($this->image)) {
            return $this->images->first()?->image_url;
        }

        if (filter_var($this->image, FILTER_VALIDATE_URL)) {
            return $this->image;
        }

        $cleanPath = ltrim($this->image, '/');
        if (str_starts_with($cleanPath, 'storage/')) {
            $cleanPath = substr($cleanPath, 8);
        }

        return str_starts_with($cleanPath, 'products/')
            ? route('product.asset', ['path' => $cleanPath])
            : url('storage/'.$cleanPath);
    }

    public function getAllImagesAttribute(): array
    {
        $urls = [];
        if ($this->image_url) {
            $urls[] = $this->image_url;
        }

        if ($this->relationLoaded('images')) {
            foreach ($this->images as $img) {
                if ($img->image_url && ! in_array($img->image_url, $urls)) {
                    $urls[] = $img->image_url;
                }
            }
        }

        return $urls;
    }

    public function getEffectivePriceAttribute(): float
    {
        if ($this->tax_enabled && $this->final_price > 0) {
            return (float) $this->final_price;
        }

        return (float) $this->standard_price;
    }

    public function calculateTaxPrice(?float $basePrice = null): array
    {
        $base = $basePrice ?? (float) $this->standard_price;
        if (! $this->tax_enabled) {
            return [
                'base_price' => $base,
                'tax_enabled' => false,
                'tax_type' => 'percentage',
                'tax_rate' => 0.00,
                'tax_amount' => 0.00,
                'final_price' => $base,
            ];
        }

        $taxAmount = 0.00;
        if ($this->tax_type === 'percentage') {
            $taxAmount = round(($base * ((float) $this->tax_rate / 100)), 2);
        } else {
            $taxAmount = (float) $this->tax_rate;
        }
        $finalPrice = round($base + $taxAmount, 2);

        return [
            'base_price' => $base,
            'tax_enabled' => true,
            'tax_type' => $this->tax_type,
            'tax_rate' => (float) $this->tax_rate,
            'tax_amount' => $taxAmount,
            'final_price' => $finalPrice,
        ];
    }
}
