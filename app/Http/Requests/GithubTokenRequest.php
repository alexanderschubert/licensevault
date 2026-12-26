<?php

namespace App\Http\Requests;

use App\Enums\GithubTokenType;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class GithubTokenRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'name' => ['required', 'string', 'max:150'],
            'account' => ['nullable', 'string', 'max:100'],
            'type' => ['required', Rule::enum(GithubTokenType::class)],
            'token' => ['nullable', 'string', 'max:500'],
            'clear_token' => ['nullable', 'boolean'],
            'expires_at' => ['nullable', 'date'],
            'scopes' => ['nullable', 'string', 'max:2000'],
            'notes' => ['nullable', 'string', 'max:5000'],
        ];
    }

    public function messages(): array
    {
        return [
            'required' => 'Dieses Feld ist erforderlich.',
            'max' => 'Der Wert ist zu lang.',
            'date' => 'Bitte ein gültiges Datum angeben.',
            'enum' => 'Ungültige Auswahl.',
        ];
    }
}
