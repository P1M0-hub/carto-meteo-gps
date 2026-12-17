<?php
/**
 * Réglages du serveur Spot.
 *
 * Copiez ce fichier en « config.php » (dans le même dossier api/) puis
 * remplissez-le. config.php n'est jamais lisible depuis le web : PHP
 * l'exécute au lieu de l'afficher, et le .htaccess en interdit l'accès.
 */
return [
    // Clé de l'API Skitour (https://skitour.fr/api, rubrique « Demander une clé »).
    // Vide : seules les sorties Camptocamp et partenaires s'affichent.
    'skitour_key' => '',

    // Clé de l'API Windy Webcams (https://api.windy.com/keys, produit « Webcams »).
    // Vide : les visiteurs doivent saisir leur propre clé pour voir les webcams.
    'windy_key' => '',

    // Base de données du cache. Vide = SQLite (un fichier dans api/data/),
    // rien à créer. Pour MySQL, mettez par exemple :
    //   'db_dsn' => 'mysql:host=localhost;dbname=spot;charset=utf8mb4',
    'db_dsn' => '',
    'db_user' => '',
    'db_password' => '',

    // Autres sites autorisés à utiliser ce serveur (laisser vide en général).
    // Exemple pour que la version GitHub Pages en profite aussi :
    //   'allowed_origins' => ['https://p1m0-hub.github.io'],
    'allowed_origins' => [],

    // Garde-fou : appels Skitour par jour au plus (Skitour en autorise 1000).
    'skitour_max_per_day' => 900,
];
