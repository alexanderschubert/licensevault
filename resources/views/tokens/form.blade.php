@extends('layouts.app')
@php $edit = $token->exists; @endphp
@section('title', $edit ? 'Token bearbeiten' : 'Neuer Token')
@section('content')
<a href="{{ route('tokens.index') }}" class="text-sm text-ink2 hover:text-ac">← Zurück</a>
<h1 class="mt-3 text-2xl font-bold tracking-tight">{{ $edit ? 'Token bearbeiten' : 'Neuer GitHub-Token' }}</h1>

<form method="POST" autocomplete="off" class="card mt-5 max-w-3xl p-6" action="{{ $edit ? route('tokens.update', $token) : route('tokens.store') }}">
    @csrf @if($edit) @method('PUT') @endif
    <div class="grid gap-4 sm:grid-cols-2">
        <div class="sm:col-span-2"><x-field name="name" label="Name *" :value="$token->name" required maxlength="150" placeholder="z. B. Unraid – Image-Pull" /></div>
        <x-field name="account" label="GitHub-Konto" :value="$token->account" maxlength="100" />
        <div>
            <label for="type" class="mb-1.5 block text-sm font-medium">Art *</label>
            <select id="type" name="type" class="field">@foreach($types as $ty)<option value="{{ $ty->value }}" @selected(old('type', $token->type?->value) === $ty->value)>{{ $ty->label() }}</option>@endforeach</select>
            @error('type')<p class="mt-1.5 text-sm text-er">{{ $message }}</p>@enderror
        </div>
        <div class="sm:col-span-2">
            <label for="token" class="mb-1.5 block text-sm font-medium">Token <span class="font-normal text-ink3">(verschlüsselt{{ $edit && $token->hasToken() ? ', leer lassen = unverändert' : '' }})</span></label>
            <input id="token" name="token" type="text" maxlength="500" autocomplete="off" spellcheck="false" class="field font-mono" placeholder="{{ $edit && $token->hasToken() ? '••••••••••••' : 'github_pat_… oder ghp_…' }}">
            @error('token')<p class="mt-1.5 text-sm text-er">{{ $message }}</p>@enderror
            @if($edit && $token->hasToken())<label class="mt-2 flex items-center gap-2 text-sm text-ink2"><input type="checkbox" name="clear_token" value="1" class="size-4 accent-[var(--ac)]"> Gespeicherten Token entfernen</label>@endif
        </div>
        <div>
            <x-field name="expires_at" label="Ablaufdatum" type="date" :value="$token->expires_at?->format('Y-m-d')" />
            <p class="mt-1 text-xs text-ink3">Leer lassen, wenn der Token nicht abläuft.</p>
        </div>
        <div class="sm:col-span-2">
            <label for="scopes" class="mb-1.5 block text-sm font-medium">Berechtigungen / Repositories</label>
            <textarea id="scopes" name="scopes" rows="3" maxlength="2000" class="field">{{ old('scopes', $token->scopes) }}</textarea>
        </div>
        <div class="sm:col-span-2">
            <label for="notes" class="mb-1.5 block text-sm font-medium">Notizen <span class="font-normal text-ink3">(z. B. wo der Token eingetragen ist)</span></label>
            <textarea id="notes" name="notes" rows="3" maxlength="5000" class="field">{{ old('notes', $token->notes) }}</textarea>
        </div>
    </div>
    <div class="mt-6 flex justify-end gap-2">
        <a href="{{ route('tokens.index') }}" class="btn btn-ghost">Abbrechen</a>
        <button class="btn">{{ $edit ? 'Speichern' : 'Token anlegen' }}</button>
    </div>
</form>
@if($edit)
<form method="POST" action="{{ route('tokens.destroy', $token) }}" class="mt-4 max-w-3xl text-right" onsubmit="return confirm('Token wirklich löschen?')">
    @csrf @method('DELETE')
    <button class="text-sm text-er hover:underline">Token löschen</button>
</form>
@endif
@endsection
