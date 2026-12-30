# Vue 3D des faces

`main.js` est la source de `assets/faces3d/faces3d.js` (three.js inclus). Après une modification :

    cd tool/faces3d && npm ci && npm run build

La page `assets/faces3d/faces3d.html` reçoit le point choisi dans `window.SPOT_START`
(voir `lib/src/faces3d.dart`). Pour l'essayer dans un navigateur, remplacer
`<!--FACES_JS-->` par le script et ouvrir la page avec `?lat=45.9347&lon=6.9697&nom=Aiguille%20Verte`.
