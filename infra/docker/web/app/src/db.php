<?php
declare(strict_types=1);

function db(): PDO
{
    static $pdo = null;
    if ($pdo instanceof PDO) {
        return $pdo;
    }

    $file = getenv('DB_PASSWORD_FILE') ?: '/run/secrets/db_password';
    $password = trim((string)file_get_contents($file));
    $dsn = sprintf(
        'pgsql:host=%s;dbname=%s',
        getenv('DB_HOST') ?: 'db',
        getenv('DB_NAME') ?: 'agenda'
    );

    $pdo = new PDO($dsn, getenv('DB_USER') ?: 'agenda', $password, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_EMULATE_PREPARES => false,
    ]);
    return $pdo;
}
