<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('notifications', function (Blueprint $table) {
            $table->timestamp('remind_after')->nullable()->index();
            $table->timestamp('reminder_sent_at')->nullable();
        });

        Schema::create('web_push_tokens', function (Blueprint $table) {
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->char('token_hash', 64)->primary();
            $table->text('token');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('web_push_tokens');

        Schema::table('notifications', function (Blueprint $table) {
            $table->dropIndex(['remind_after']);
            $table->dropColumn(['remind_after', 'reminder_sent_at']);
        });
    }
};
