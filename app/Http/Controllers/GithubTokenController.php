<?php

namespace App\Http\Controllers;

use App\Enums\GithubTokenType;
use App\Http\Requests\GithubTokenRequest;
use App\Models\GithubToken;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;

class GithubTokenController extends Controller
{
    public function index()
    {
        return view('tokens.index', [
            'tokens' => GithubToken::orderByRaw('expires_at is null, expires_at asc')->orderBy('name')->get(),
        ]);
    }

    public function create()
    {
        return $this->form(new GithubToken(['type' => GithubTokenType::FineGrained]));
    }

    public function store(GithubTokenRequest $request): RedirectResponse
    {
        $this->fill(new GithubToken, $request);

        return redirect()->route('tokens.index')->with('status', 'Token wurde gespeichert.');
    }

    public function edit(GithubToken $token)
    {
        return $this->form($token);
    }

    public function update(GithubTokenRequest $request, GithubToken $token): RedirectResponse
    {
        $this->fill($token, $request);

        return redirect()->route('tokens.index')->with('status', 'Änderungen gespeichert.');
    }

    public function destroy(GithubToken $token): RedirectResponse
    {
        $token->delete();

        return redirect()->route('tokens.index')->with('status', 'Token wurde gelöscht.');
    }

    /** Gibt den entschlüsselten Token nur auf ausdrückliche Anfrage aus. */
    public function reveal(GithubToken $token): JsonResponse
    {
        abort_unless($token->hasToken(), 404);

        return response()->json(['secret' => $token->token]);
    }

    private function fill(GithubToken $token, GithubTokenRequest $request): void
    {
        $token->fill($request->safe()->except(['token', 'clear_token']));

        if ($request->boolean('clear_token')) {
            $token->token = null;
        } elseif (filled($request->input('token'))) {
            $token->token = trim($request->input('token'));
        }

        $token->save();
    }

    private function form(GithubToken $token)
    {
        return view('tokens.form', ['token' => $token, 'types' => GithubTokenType::cases()]);
    }
}
