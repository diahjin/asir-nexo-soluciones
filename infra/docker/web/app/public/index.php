<?php
declare(strict_types=1);
require __DIR__ . '/../src/db.php';

$pdo = db();
$incidencias = $pdo->query(
    'SELECT id, titulo, estado, creada_en FROM incidencias ORDER BY creada_en DESC LIMIT 20'
)->fetchAll();
?>
<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Agenda de incidencias</title>
  <style>
    body{font-family:system-ui,sans-serif;margin:2rem;background:#f6f7f9}
    table{border-collapse:collapse;width:100%;background:#fff}
    th,td{padding:.6rem .8rem;border-bottom:1px solid #e5e7eb;text-align:left}
    .ok{color:#166534}.ko{color:#b91c1c}
  </style>
</head>
<body>
  <h1>Agenda de incidencias</h1>
  <p>Servicio interno de Nexo Soluciones. Datos en PostgreSQL.</p>
  <table>
    <thead><tr><th>#</th><th>Título</th><th>Estado</th><th>Creada</th></tr></thead>
    <tbody>
    <?php foreach ($incidencias as $i): ?>
      <tr>
        <td><?= htmlspecialchars((string)$i['id']) ?></td>
        <td><?= htmlspecialchars($i['titulo']) ?></td>
        <td class="<?= $i['estado'] === 'abierta' ? 'ko' : 'ok' ?>">
          <?= htmlspecialchars($i['estado']) ?>
        </td>
        <td><?= htmlspecialchars($i['creada_en']) ?></td>
      </tr>
    <?php endforeach; ?>
    </tbody>
  </table>
</body>
</html>
