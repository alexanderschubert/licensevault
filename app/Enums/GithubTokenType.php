<?php

namespace App\Enums;

enum GithubTokenType: string
{
    case FineGrained = 'fine_grained';
    case Classic = 'classic';

    public function label(): string
    {
        return match ($this) {
            self::FineGrained => 'Fine-grained',
            self::Classic => 'Classic',
        };
    }
}
