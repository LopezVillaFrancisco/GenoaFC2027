// Arma dist/index.html con los datos de Supabase.
// Usa SUPABASE_URL y SUPABASE_KEY si están cargadas; si no, estos valores, que son públicos.
const URL_PUBLICA = 'https://rbbatscprelqcvmctanx.supabase.co';
const CLAVE_PUBLICA = 'sb_publishable_omuGfCGJJrXkdsd68B6b8w_eA69poYA';

const fs = require('fs');
const url = (process.env.SUPABASE_URL || URL_PUBLICA).trim().replace(/\/+$/, '').replace(/\/rest\/v1$/, '');
const key = (process.env.SUPABASE_KEY || CLAVE_PUBLICA).trim();

const cortar = m => { console.error('\nERROR: ' + m + '\n'); process.exit(1); };
if (!/^https:\/\/[a-z0-9.-]+$/.test(url)) cortar('SUPABASE_URL falta o está mal. Ejemplo: https://abcdefgh.supabase.co');

// La clave queda a la vista en la página: solo se acepta una pública.
let publica = /^sb_publishable_[\w-]+$/.test(key);
if (/^eyJ[\w-]*\.[\w-]+\.[\w-]+$/.test(key)) {
  try { publica = JSON.parse(Buffer.from(key.split('.')[1], 'base64url')).role === 'anon'; } catch {}
}
if (!publica) cortar('SUPABASE_KEY tiene que ser la clave pública: sb_publishable_... o la "anon". Nunca la secreta.');

const html = fs.readFileSync('index.html', 'utf8').replace('%SUPABASE_URL%', url).replace('%SUPABASE_KEY%', key);
fs.mkdirSync('dist', { recursive: true });
fs.writeFileSync('dist/index.html', html);
for (const f of ['icono.png', 'icono-celular.png']) fs.copyFileSync(f, 'dist/' + f);
console.log('Listo: dist/index.html');
