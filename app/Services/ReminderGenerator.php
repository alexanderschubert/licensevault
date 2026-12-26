<?php

namespace App\Services;

use App\Models\GithubToken;
use App\Models\License;
use App\Models\Reminder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Collection;

/**
 * Erzeugt Erinnerungen für Ablauf- und Verlängerungsdaten von Lizenzen und GitHub-Tokens.
 * Pro Stichtag und überschrittener Vorlaufzeit entsteht genau eine Erinnerung
 * (idempotent, Unique-Index); veraltete offene Erinnerungen werden entfernt.
 */
class ReminderGenerator
{
    /** @var list<Reminder> */
    private array $created = [];

    /** Art der Erinnerung => [Modell, Datumsspalte, Fremdschlüssel in reminders] */
    private const KINDS = [
        'expires' => [License::class, 'expires_at', 'license_id'],
        'renewal' => [License::class, 'renewal_date', 'license_id'],
        'token' => [GithubToken::class, 'expires_at', 'github_token_id'],
    ];

    /** @return int Anzahl neu angelegter Erinnerungen */
    public function run(): int
    {
        $leads = collect(config('licensevault.reminder_days'))->sort()->values();
        $overdue = (int) config('licensevault.reminder_overdue_days');
        $today = today();
        $created = 0;
        $this->created = [];

        if ($leads->isEmpty()) {
            return 0;
        }

        foreach (self::KINDS as $kind => [$model, $column, $foreignKey]) {
            $model::query()
                ->whereDate($column, '>=', $today->copy()->subDays($overdue))
                ->whereDate($column, '<=', $today->copy()->addDays($leads->max()))
                ->get()
                ->each(function (Model $subject) use ($kind, $column, $foreignKey, $leads, $today, &$created) {
                    $due = $subject->{$column};
                    $days = (int) $today->diffInDays($due, false);
                    $lead = $days <= 0 ? 0 : $leads->first(fn ($l) => $days <= $l);

                    if ($lead === null) {
                        return;
                    }

                    $exists = Reminder::where($foreignKey, $subject->id)->where('kind', $kind)
                        ->where('lead_days', $lead)->whereDate('due_on', $due->toDateString())->exists();
                    if (! $exists) {
                        $this->created[] = Reminder::create([$foreignKey => $subject->id, 'kind' => $kind, 'due_on' => $due->toDateString(), 'lead_days' => $lead]);
                        $created++;
                    }
                });
        }

        $this->removeStale();

        return $created;
    }

    /** @return Collection<int, Reminder> Beim letzten Lauf neu angelegte Erinnerungen */
    public function created(): Collection
    {
        return collect($this->created);
    }

    private function removeStale(): void
    {
        Reminder::open()->with(['license', 'githubToken'])->get()->each(function (Reminder $r) {
            $current = $r->subject()?->{self::KINDS[$r->kind][1]}?->toDateString();
            if ($current !== $r->due_on->toDateString()) {
                $r->delete();
            }
        });
    }
}
