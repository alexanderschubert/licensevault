<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('github_tokens', function (Blueprint $t) {
            $t->id();
            $t->string('name', 150);
            $t->string('account', 100)->nullable();
            $t->string('type', 20); // fine_grained | classic
            $t->text('token_ciphertext')->nullable();
            $t->date('expires_at')->nullable()->index();
            $t->text('scopes')->nullable();
            $t->text('notes')->nullable();
            $t->timestamps();
        });

        // Erinnerungen gehören jetzt entweder zu einer Lizenz oder zu einem Token.
        Schema::table('reminders', function (Blueprint $t) {
            $t->unsignedBigInteger('license_id')->nullable()->change();
            $t->foreignId('github_token_id')->nullable()->constrained()->cascadeOnDelete();
            $t->unique(['github_token_id', 'kind', 'due_on', 'lead_days']);
        });
    }

    public function down(): void
    {
        Schema::table('reminders', function (Blueprint $t) {
            $t->dropUnique(['github_token_id', 'kind', 'due_on', 'lead_days']);
            $t->dropConstrainedForeignId('github_token_id');
        });
        Schema::dropIfExists('github_tokens');
    }
};
