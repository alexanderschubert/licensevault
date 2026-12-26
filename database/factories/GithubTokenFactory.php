<?php

namespace Database\Factories;

use App\Enums\GithubTokenType;
use Illuminate\Database\Eloquent\Factories\Factory;

class GithubTokenFactory extends Factory
{
    public function definition(): array
    {
        return [
            'name' => fake()->words(2, true),
            'account' => 'octocat',
            'type' => GithubTokenType::FineGrained,
            'token' => 'github_pat_TEST0000000000',
            'expires_at' => today()->addMonths(3),
        ];
    }
}
