// Logos des types de neige : écrit assets/neige/*.png (200 px, fond transparent).
//
//     node tool/logos_neige.js
//
// Demande Playwright. Chaque logo est dessiné dans un carré de 48 ; la couleur
// K (contours) devient transparente.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const Y = '#FFD400', O = '#FF8A00', W = '#FFFFFF', S = '#EAF4FF', B = '#6FA8F5', K = '#1C1C1E', N = '#0B2545';
const st = (d, c = W, w = 2.4) => `<path d="${d}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;
const fl = (x, y, r, w = 2.4) => [0, 60, 120].map(a => { const k = (a + 90) * Math.PI / 180, X = Math.cos(k) * r, Z = Math.sin(k) * r; return st(`M${x - X} ${y - Z}L${x + X} ${y + Z}`, B, w); }).join('');
const layer = (h, c = S) => { const t = 44 - h; return `<path d="M4 ${t + 3}Q11 ${t - 2} 18 ${t + 1}T32 ${t + 1}T44 ${t + 1}V41Q44 44 41 44H7Q4 44 4 41Z" fill="${c}"/>`; };
// Trace de virages blanche, plus large dans les courbes : du haut du logo
// jusqu'en bas de la neige. Contour fin pour la détacher de la neige.
const track = (() => {
  const C = [[[20, 3], [27, 6], [31, 10], [27.5, 15.5]], [[27.5, 15.5], [24, 21], [15.5, 22], [18.5, 28.5]], [[18.5, 28.5], [21.5, 35], [31, 34], [27, 43.5]]];
  const P = [];
  for (const [a, b, c, d] of C) for (let i = P.length ? 1 : 0; i <= 24; i++) { const t = i / 24, u = 1 - t; P.push([0, 1].map(k => u * u * u * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t * t * t * d[k])); }
  const n = P.length, T = P.map((_, i) => { const a = P[Math.max(0, i - 1)], b = P[Math.min(n - 1, i + 1)]; return Math.atan2(b[1] - a[1], b[0] - a[0]); });
  // Courbure, puis lissage pour un élargissement progressif.
  let k = T.map((_, i) => { const a = Math.max(0, i - 2), b = Math.min(n - 1, i + 2); let d = 0; for (let q = a; q < b; q++) d += Math.hypot(P[q + 1][0] - P[q][0], P[q + 1][1] - P[q][1]); return Math.abs(T[b] - T[a]) / d; });
  for (let z = 0; z < 6; z++) k = k.map((_, i) => { let s = 0, m = 0; for (let q = Math.max(0, i - 3); q <= Math.min(n - 1, i + 3); q++) { s += k[q]; m++; } return s / m; });
  const lo = Math.min(...k), hi = Math.max(...k);
  const w = k.map(v => 1.15 + 1.5 * (v - lo) / (hi - lo));
  const side = s => P.map(([x, y], i) => `${(x - s * Math.sin(T[i]) * w[i]).toFixed(2)} ${(y + s * Math.cos(T[i]) * w[i]).toFixed(2)}`);
  const d = `M${side(1).join('L')}L${side(-1).reverse().join('L')}Z`;
  return `<path d="${d}" fill="${K}" stroke="${K}" stroke-width="2.6" stroke-linejoin="round"/><path d="${d}" fill="${W}" stroke="${W}" stroke-width=".5" stroke-linejoin="round"/>`;
})();
const eyes = (x, y, d, r) => `<circle cx="${x - d}" cy="${y}" r="${r}" fill="${N}"/><circle cx="${x + d}" cy="${y}" r="${r}" fill="${N}"/>`;
const sad = (x, y, k) => eyes(x, y, 5 * k, 1.9 * k) + st(`M${x - 7 * k} ${y + 9 * k}Q${x} ${y + 1.5 * k} ${x + 7 * k} ${y + 9 * k}`, N, 2.5 * k);
const happy = (x, y, k) => eyes(x, y, 3.6 * k, 1.5 * k) + st(`M${x - 5 * k} ${y + 3.6 * k}Q${x} ${y + 9 * k} ${x + 5 * k} ${y + 3.6 * k}`, N, 2.1 * k);
const leaf = (x, y, k) => `<path transform="translate(${x} ${y}) scale(${k})" d="M0-12L2.6-7.2 6-9 4.9-2.6 8.4-6 9.4-3.6 13.2-4.2 11.6 0 13.4 1.6 6.6 6.4 7.4 9 1 8.2 1.2 13H-1.2L-1 8.2-7.4 9-6.6 6.4-13.4 1.6-11.6 0-13.2-4.2-9.4-3.6-8.4-6-4.9-2.6-6-9-2.6-7.2Z" fill="#E53935"/>`;
const sun = (x, y, r) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${Y}"/>` + Array.from({ length: 8 }, (_, i) => { const a = i * Math.PI / 4 + Math.PI / 8, c = Math.cos(a), s = Math.sin(a); return st(`M${x + c * (r + 2.4)} ${y + s * (r + 2.4)}L${x + c * (r + 4.6)} ${y + s * (r + 4.6)}`, O, 2.2); }).join('');
// Point d'exclamation rouge, de (x, y) sur une hauteur h.
const bang = (x, y, h, k = 1) => { const d = `M${x} ${y}V${y + h - 11 * k}`; return st(d, K, 10 * k) + `<circle cx="${x}" cy="${y + h - 3.5 * k}" r="${5.7 * k}" fill="${K}"/>` + st(d, '#E53935', 5.8 * k) + `<circle cx="${x}" cy="${y + h - 3.5 * k}" r="${3.5 * k}" fill="#E53935"/>`; };
const icons = [
  ['Petite poudre', layer(8, '#9CC3F2') + fl(8.5, 18, 5.8) + track],
  ['Poudreuse', layer(14, '#9CC3F2') + fl(10, 14, 6.5) + fl(38.5, 17, 6.5) + track],
  ['Super powder', layer(21, '#9CC3F2') + fl(10, 13, 6) + fl(38, 6, 4.4, 2.2) + fl(39.5, 16.5, 4.4, 2.2) + track],
  ['Super canadian powder', layer(21, '#9CC3F2') + leaf(10.5, 11.5, .74) + fl(39, 12, 6) + track],
  ['Vieille neige froide', layer(10) + `<path d="M12 6a4 4 0 0 1 8 0V19.5a6 6 0 1 1-8 0Z" fill="none" stroke="${W}" stroke-width="2.4"/><circle cx="16" cy="24" r="3" fill="#4FA3FF"/>` + st('M16 22V18', '#4FA3FF', 2.6) + fl(34, 17, 7.5)],
  ['Tassée', st('M15 5V18M10 13.500L15 18.5 20 13.500M33 5V18M28 13.500L33 18.5 38 13.5', B, 2.8) + [[24, S], [31.5, '#BFD9F5'], [39, '#8DB6E8']].map(([y, c]) => `<rect x="4" y="${y}" width="40" height="5" rx="2.5" fill="${c}"/>`).join('')],
  ['Travaillée par le vent', '<g transform="translate(-1.7 5.7) scale(.87)">' + st('M4 9H27a3.4 3.4 0 1 0-3.4-3.400M4 15H37a4 4 0 1 1-4 4', B, 2.8) + `<path d="M3 44Q6 22 24 21 19 25 24 28 31 24 38 27.5 34 30 37 33 41 33 45 37V44Z" fill="${S}"/>` + sad(20.5, 32, .95) + '</g>' + bang(43, 6, 38, .9)],
  ['Croûte', `<path d="M4 9H18L21.5 17H4ZM25 9H44V17H28.500Z" fill="${B}"/><rect x="4" y="20" width="40" height="24" rx="3" fill="${S}"/>` + sad(24, 28, 1.15)],
  ['Béton', [[4, 10, 18], [24.5, 10, 19.5], [4, 21.5, 9], [15.5, 21.5, 18], [36, 21.5, 8], [4, 33, 18], [24.5, 33, 19.5]].map(([x, y, w], i) => `<rect x="${x}" y="${y}" width="${w}" height="9" rx="1.8" fill="${['#A9D2FF', '#7FB4F2', '#A9D2FF', '#5C93DC', '#5C93DC', '#A9D2FF'][i]}"/>`).join('') + bang(35, 6, 37.5)],
  ['Moquette', sun(24, 15, 9.6) + happy(24, 13, 1.05) + `<rect x="4" y="37" width="40" height="7" rx="2.5" fill="#A9D2FF"/>` + [6.5, 12.3, 18.1, 23.9, 29.7, 35.5, 41.3].map(x => st(`M${x} 40V33.5`, W, 3)).join('')],
  ['Soupe', '<g transform="translate(-3 5.7) scale(.87)">' + st('M16 5Q12.5 9 16 12.500T16 20M24 5Q20.5 9 24 12.500T24 20M32 5Q28.5 9 32 12.500T32 20', B, 2.6) + `<path d="M4 25H44Q43 41 29 44H19Q5 41 4 25Z" fill="${S}"/><path d="M8 25H40Q38 31 34 29.5 31 27.5 28 30.500T20 30 13 30.5 8 25Z" fill="#5C93DC"/>` + '</g>' + bang(43, 6, 38, .9)],
  ['Damé', `<path d="M17 8H31L45 44H3Z" fill="${S}"/>` + [0, 1, 2, 3, 4].map(i => st(`M${18 + i * 3} 10L${7 + i * 8.5} 42`, B)).join('')],
  ['Trafolée', `<rect x="4" y="5" width="40" height="39" rx="6" fill="${S}"/>` + st('M12 9Q28 15 15 24T17 40', '#2F6FE0', 2.5) + st('M17 9Q33 15 20 24T22 40', '#2F6FE0', 2.5) + st('M37 9Q18 18 32 27T31 40', B, 2.5)],
];
const slug = n => n.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/ /g, '-');
(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 240, height: 240 } });
  for (const [n, g] of icons) { const px = [];
    // Rendu sur fond noir puis blanc : le contour, couleur du fond, devient transparent.
    for (const bg of ['#000000', '#FFFFFF']) { const s = `<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="-1 -1 50 50"><rect x="-1" y="-1" width="50" height="50" fill="${bg}"/>${g.replaceAll(K, bg)}</svg>`; px.push('data:image/svg+xml;base64,' + Buffer.from(s).toString('base64')); }
    const url = await p.evaluate(async px => { const d = []; for (const u of px) { const i = new Image(); i.src = u; await i.decode(); const c = document.createElement('canvas'); c.width = c.height = 200; const x = c.getContext('2d'); x.drawImage(i, 0, 0); d.push(x.getImageData(0, 0, 200, 200)); }
      const [k, w] = d, o = new ImageData(200, 200); for (let i = 0; i < k.data.length; i += 4) { const a = 255 - Math.max(0, Math.min(...[0, 1, 2].map(j => w.data[i + j] - k.data[i + j]))); o.data[i + 3] = a; for (let j = 0; j < 3; j++) o.data[i + j] = a ? Math.min(255, k.data[i + j] * 255 / a) : 0; }
      const c = document.createElement('canvas'); c.width = c.height = 200; c.getContext('2d').putImageData(o, 0, 0); return c.toDataURL('image/png'); }, px);
    fs.writeFileSync(path.join(__dirname, '../assets/neige', slug(n) + '.png'), Buffer.from(url.split(',')[1], 'base64')); }
  await b.close(); })();
