<?php

namespace Tests\Feature;

use App\Models\GithubToken;
use App\Models\Reminder;
use App\Models\User;
use App\Services\ReminderGenerator;
use App\Support\SecretVault;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\TestCase;

class GithubTokenTest extends TestCase
{
    use RefreshDatabase;

    private function payload(array $o = []): array
    {
        return array_merge([
            'name' => 'Unraid Pull', 'account' => 'octocat', 'type' => 'fine_grained',
            'token' => 'github_pat_SECRET123', 'expires_at' => today()->addDays(5)->format('Y-m-d'),
        ], $o);
    }

    public function test_guests_cannot_access_tokens(): void
    {
        $t = GithubToken::factory()->create();
        $this->get('/tokens')->assertRedirect('/login');
        $this->post('/tokens', $this->payload())->assertRedirect('/login');
        $this->post("/tokens/{$t->id}/anzeigen")->assertRedirect('/login');
        $this->delete("/tokens/{$t->id}")->assertRedirect('/login');
    }

    public function test_token_is_stored_encrypted_and_only_revealed_on_request(): void
    {
        $u = User::factory()->create();
        $this->actingAs($u)->post('/tokens', $this->payload())->assertRedirect('/tokens');
        $t = GithubToken::firstOrFail();

        $raw = DB::table('github_tokens')->value('token_ciphertext');
        $this->assertStringNotContainsString('SECRET123', $raw);
        $this->assertSame('github_pat_SECRET123', SecretVault::decrypt($raw));
        $this->assertArrayNotHasKey('token_ciphertext', $t->toArray());

        foreach (['/tokens', "/tokens/{$t->id}/edit", '/'] as $uri) {
            $this->actingAs($u)->get($uri)->assertOk()->assertSee('Unraid Pull')->assertDontSee('SECRET123');
        }
        $this->actingAs($u)->post("/tokens/{$t->id}/anzeigen")->assertOk()
            ->assertJson(['secret' => 'github_pat_SECRET123'])
            ->assertHeader('Cache-Control', 'max-age=0, no-store, private');
    }

    public function test_token_is_not_flashed_after_validation_error(): void
    {
        $this->actingAs(User::factory()->create())->post('/tokens', $this->payload(['name' => '']))->assertSessionHasErrors('name');
        $this->assertNull(session()->getOldInput('token'));
    }

    public function test_update_keeps_and_clears_token_and_delete_works(): void
    {
        $u = User::factory()->create();
        $t = GithubToken::factory()->create(['token' => 'KEEP-ME']);

        $this->actingAs($u)->put("/tokens/{$t->id}", $this->payload(['token' => '', 'name' => 'Neu']))->assertRedirect();
        $this->assertSame('KEEP-ME', $t->fresh()->token);
        $this->actingAs($u)->put("/tokens/{$t->id}", $this->payload(['token' => '', 'clear_token' => '1']))->assertRedirect();
        $this->assertFalse($t->fresh()->hasToken());
        $this->actingAs($u)->delete("/tokens/{$t->id}")->assertRedirect();
        $this->assertDatabaseCount('github_tokens', 0);
    }

    public function test_expiring_token_creates_reminder_and_shows_on_dashboard(): void
    {
        $u = User::factory()->create();
        $t = GithubToken::factory()->create(['name' => 'CI-Token', 'expires_at' => today()->addDays(5)]);
        GithubToken::factory()->create(['name' => 'Ewig', 'expires_at' => null]);

        $generator = app(ReminderGenerator::class);
        $this->assertSame(1, $generator->run());
        $this->assertSame(0, $generator->run());
        $r = Reminder::firstOrFail();
        $this->assertSame('CI-Token', $r->subject()->name);
        $this->assertSame('Token läuft ab in 5 Tagen', $r->message());
        $this->assertSame("/tokens/{$t->id}/edit", $r->path());
        $this->actingAs($u)->get('/erinnerungen')->assertOk()->assertSee('CI-Token');
        $this->actingAs($u)->get('/')->assertOk()->assertSee('CI-Token')->assertSee('läuft ab in 5 Tagen');

        // Neues Ablaufdatum: alte Erinnerung verschwindet.
        $t->update(['expires_at' => today()->addYear()]);
        $generator->run();
        $this->assertDatabaseCount('reminders', 0);
    }
}
