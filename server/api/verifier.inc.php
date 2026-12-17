<?php
/**
 * Page de vérification, affichée en ouvrant https://votre-site/…/api/ dans un
 * navigateur. Ne montre jamais les clés, seulement si elles sont présentes.
 * Inclus par index.php ($config, $features, Cache, fetch_url sont définis).
 */

declare(strict_types=1);

if (!isset($config)) {
    http_response_code(404);
    exit;
}

$cache = new Cache($config);
$lines = [];
$ok = function (bool $b, string $label, string $detail = '') use (&$lines): void {
    $lines[] = [$b, $label, $detail];
};

$ok(PHP_VERSION_ID >= 80100, 'Version de PHP', PHP_VERSION . (PHP_VERSION_ID >= 80100 ? '' : ' (8.1 minimum)'));
$ok(function_exists('curl_init') || ini_get('allow_url_fopen'), 'Appels sortants', function_exists('curl_init') ? 'cURL' : (ini_get('allow_url_fopen') ? 'allow_url_fopen' : 'ni cURL ni allow_url_fopen'));
$ok(is_file(__DIR__ . '/config.php'), 'Fichier config.php', is_file(__DIR__ . '/config.php') ? 'présent' : 'absent : copiez config.exemple.php en config.php');
$ok($cache->kind !== 'aucun' && $cache->error === null, 'Cache', $cache->kind . ($cache->error ? ' — ' . $cache->error : ''));
$ok($features['skitour'], 'Clé Skitour', $features['skitour'] ? 'présente : sorties et traces Skitour' : 'absente : sorties Camptocamp seulement');
$ok($features['webcams'], 'Clé Windy', $features['webcams'] ? 'présente : webcams sans clé pour les visiteurs' : 'absente : pas de webcams via le serveur');

$test = isset($_GET['test']);
if ($test) {
    $try = function (string $label, string $url, array $headers = []) use ($ok) {
        $t = microtime(true);
        [$status, $body] = fetch_url($url, $headers);
        $ms = (int) round((microtime(true) - $t) * 1000);
        $j = json_decode($body, true);
        $good = $status === 200 && $j !== null && !(is_array($j) && isset($j['ERROR']));
        $ok($good, $label, $good ? "répond ($ms ms)" : 'erreur ' . ($status ?: 'réseau') . ' ' . mb_substr(strip_tags($body), 0, 120));
    };
    $try('Camptocamp', 'https://api.camptocamp.org/outings?act=skitouring&limit=1');
    $try('SLF stations', 'https://measurement-api.slf.ch/public/api/imis/stations');
    if ($features['skitour']) {
        $cache->count('skitour-' . gmdate('Y-m-d'));
        $try('Skitour', 'https://skitour.fr/api/sorties?j=1&l=1', ['cle: ' . $config['skitour_key']]);
    }
    if ($features['webcams']) {
        $try('Windy', 'https://api.windy.com/webcams/api/v3/webcams?limit=1', ['x-windy-api-key: ' . $config['windy_key']]);
    }
}

header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
?><!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Serveur Spot — vérification</title>
<style>
  body { font: 16px/1.5 system-ui, sans-serif; background: #111; color: #eee; max-width: 640px; margin: 2em auto; padding: 0 1em; }
  h1 { font-size: 1.4em; } h1 span { color: #f5c400; }
  li { list-style: none; margin: .4em 0; } ul { padding: 0; }
  .ok::before { content: "✔"; color: #5c5; margin-right: .5em; }
  .ko::before { content: "✘"; color: #e55; margin-right: .5em; }
  small { color: #aaa; } a { color: #f5c400; }
</style>
</head>
<body>
<h1>Spot<span>.</span> serveur <?= SPOT_SERVER_VERSION ?></h1>
<ul>
<?php foreach ($lines as [$good, $label, $detail]): ?>
  <li class="<?= $good ? 'ok' : 'ko' ?>"><b><?= htmlspecialchars($label) ?></b> <small><?= htmlspecialchars($detail) ?></small></li>
<?php endforeach; ?>
</ul>
<p><?= $test ? '<a href="?">Retour</a>' : '<a href="?test=1">Tester les sources</a> (appelle Camptocamp, SLF, Skitour et Windy une fois)' ?></p>
<p><a href="../">Ouvrir Spot</a></p>
</body>
</html>
