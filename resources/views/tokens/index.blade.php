@extends('layouts.app')
@section('title', 'GitHub-Tokens')
@section('content')
<div class="flex flex-wrap items-end justify-between gap-4">
    <div><h1 class="text-2xl font-bold tracking-tight">GitHub-Tokens</h1>
        <p class="mt-1 text-ink2">Personal Access Tokens verschlüsselt aufbewahren – mit Erinnerung vor dem Ablauf.</p></div>
    <a href="{{ route('tokens.create') }}" class="btn">+ Neuer Token</a>
</div>
<div class="mt-5"><x-flash /></div>

@if($tokens->isEmpty())
    <div class="card grid place-items-center p-16 text-center text-ink2">Noch keine Tokens. Lege deinen ersten an.</div>
@else
<div class="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
    @foreach($tokens as $t)
        @php $st = $t->expiryStatus(); @endphp
        <div class="card flex flex-col gap-3 p-5">
            <div class="flex items-start justify-between gap-3">
                <div class="min-w-0">
                    <div class="truncate font-semibold">{{ $t->name }}</div>
                    <span class="block truncate text-xs text-ink3">{{ $t->account }}{{ $t->account ? ' · ' : '' }}{{ $t->type->label() }}</span>
                </div>
                <a href="{{ route('tokens.edit', $t) }}" class="rounded-lg border border-line p-1.5 text-ink3 hover:bg-panel2 hover:text-ac" aria-label="{{ $t->name }} bearbeiten" title="Bearbeiten"><x-icon name="edit" class="size-4" /></a>
            </div>
            <div class="flex flex-wrap items-center gap-1.5">
                <span class="pill {{ $st['class'] }}">{{ $st['label'] }}</span>
                @if($t->expires_at)<span class="text-xs text-ink3">Ablauf {{ $t->expires_at->format('d.m.Y') }}</span>@endif
            </div>
            @if($t->scopes)<p class="whitespace-pre-line break-words text-sm text-ink2">{{ $t->scopes }}</p>@endif
            @if($t->notes)<p class="whitespace-pre-line break-words text-xs text-ink3">{{ $t->notes }}</p>@endif
            <div class="mt-auto border-t border-line pt-3">
                @if($t->hasToken())
                    <div x-data="secretBox('{{ route('tokens.reveal', $t) }}')">
                        <code class="block break-all rounded-xl bg-panel2 px-3.5 py-3 font-mono text-sm" x-text="value ?? '••••••••••••••••'"></code>
                        <p x-show="error" x-cloak x-text="error" class="mt-2 text-sm text-er"></p>
                        <div class="mt-3 flex gap-2">
                            <button type="button" class="btn btn-ghost !py-2" @click="value ? hide() : show()"><x-icon name="eye" /><span x-text="value ? 'Verbergen' : 'Anzeigen (30 s)'"></span></button>
                            <button type="button" class="btn btn-ghost !py-2" x-show="value" x-cloak @click="copy()"><x-icon name="copy" /><span x-text="copied ? 'Kopiert' : 'Kopieren'"></span></button>
                        </div>
                    </div>
                @else
                    <p class="text-sm text-ink2">Kein Token-Wert hinterlegt.</p>
                @endif
            </div>
        </div>
    @endforeach
</div>
@endif
@endsection
