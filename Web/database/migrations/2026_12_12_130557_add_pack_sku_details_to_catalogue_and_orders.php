<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::table('products', function (Blueprint $table) {
            $table->string('trade_name', 255)->nullable();
            $table->string('pack_size', 50)->nullable();
            $table->boolean('needs_pricing')->default(false);
        });
        Schema::table('order_items', function (Blueprint $table) {
            $table->json('catalogue_snapshot')->nullable();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('order_items', function (Blueprint $table) {
            $table->dropColumn('catalogue_snapshot');
        });
        Schema::table('products', function (Blueprint $table) {
            $table->dropColumn(['trade_name', 'pack_size', 'needs_pricing']);
        });
    }
};
