<?php
declare(strict_types=1);

header('Content-Type: application/json');
try {
    require __DIR__ . '/../src/db.php';
    db()->query('SELECT 1');
    echo json_encode(['status' => 'ok', 'db' => 'ok']);
} catch (Throwable $e) {
    http_response_code(503);
    echo json_encode(['status' => 'error', 'db' => 'ko']);
}
