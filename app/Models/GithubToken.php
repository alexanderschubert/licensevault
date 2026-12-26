<?php

namespace App\Models;

use App\Enums\GithubTokenType;
use App\Support\SecretVault;
use Illuminate\Database\Eloquent\Casts\Attribute;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Collection;

class GithubToken extends Model
{
    use HasFactory;

    protected $fillable = ['name', 'account', 'type', 'token', 'expires_at', 'scopes', 'notes'];

    /** Der Ciphertext verlässt das Modell nie. */
    protected $hidden = ['token_ciphertext'];

    protected function casts(): array
    {
        return ['type' => GithubTokenType::class, 'expires_at' => 'date'];
    }

    /** Klartext nur bei ausdrücklichem Zugriff – wird verschlüsselt gespeichert. */
    protected function token(): Attribute
    {
        return Attribute::make(
            get: fn ($v, array $a) => ($a['token_ciphertext'] ?? null) ? SecretVault::decrypt($a['token_ciphertext']) : null,
            set: fn ($v) => ['token_ciphertext' => ($v === null || $v === '') ? null : SecretVault::encrypt($v)],
        );
    }

    public function hasToken(): bool
    {
        return ! empty($this->attributes['token_ciphertext']);
    }

    public function reminders(): HasMany
    {
        return $this->hasMany(Reminder::class);
    }

    /** @return array{label: string, class: string} */
    public function expiryStatus(): array
    {
        if (! $this->expires_at) {
            return ['label' => 'ohne Ablauf', 'class' => ''];
        }
        $days = (int) today()->diffInDays($this->expires_at, false);

        return match (true) {
            $days < 0 => ['label' => 'abgelaufen', 'class' => 'pill-er'],
            $days === 0 => ['label' => 'läuft heute ab', 'class' => 'pill-er'],
            $days <= License::SOON_DAYS => ['label' => 'in '.$days.' '.($days === 1 ? 'Tag' : 'Tagen'), 'class' => $days <= 7 ? 'pill-wa' : 'pill-ac'],
            default => ['label' => 'gültig', 'class' => 'pill-ok'],
        };
    }

    /**
     * Ablaufende Tokens im selben Fenster wie License::dueItems().
     *
     * @return Collection<int, array<string, mixed>>
     */
    public static function dueItems(): Collection
    {
        $from = today()->subDays((int) config('licensevault.reminder_overdue_days'));
        $to = today()->addDays(License::SOON_DAYS);

        return static::query()
            ->whereDate('expires_at', '>=', $from)->whereDate('expires_at', '<=', $to)
            ->get()
            ->map(fn (GithubToken $t) => ['token' => $t, 'kind' => 'token', 'date' => $t->expires_at, 'days' => (int) today()->diffInDays($t->expires_at, false)]);
    }
}
