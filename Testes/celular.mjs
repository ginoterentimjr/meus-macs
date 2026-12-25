// Prova do acesso pelo celular contra o agente de verdade, em um Mac limpo do GitHub.
import { chromium, devices } from 'playwright';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
const TOKEN = process.env.TOKEN, B = 'http://localhost:47801', A = 'http://127.0.0.1:47800';
let falhas = 0;
const prova = (nome, ok, extra = '') => { console.log(`${ok ? '✓' : '✗ FALHOU'} ${nome} ${extra}`); if (!ok) falhas++; };
const adm = async (a, m = 'POST') => (await fetch(`${A}/celular/${a}`, { method: m, headers: { Authorization: `Bearer ${TOKEN}` } })).json();
const st = async (u, o) => (await fetch(u, o)).status;
mkdirSync('fotos', { recursive: true });

const foto = (nome) => pg.screenshot({ path: `fotos/${nome}.png`, timeout: 15000 }).catch(() => console.log(`  (foto ${nome} não saiu)`));
const fluidez = async (onde) => {
  const r = await pg.evaluate(() => new Promise((ok) => {
    let n = 0, pior = 0, antes = performance.now(); const fim = antes + 4000;
    const passo = () => { const a = performance.now(); pior = Math.max(pior, a - antes); antes = a; n++; a < fim ? setTimeout(passo, 0) : ok({ passos: n, pior: Math.round(pior) }); };
    passo();
  }));
  const q = await pg.evaluate(() => { const c = document.querySelector('#tela-remota canvas'); return c && { w: c.width, h: c.height, css: c.style.width, img: c.toDataURL('image/jpeg', 0.6) }; });
  console.log(`  ${onde}: fluidez`, JSON.stringify(r), q && `${q.w}x${q.h} css ${q.css}`);
  if (q) writeFileSync(`fotos/tela-${onde}.jpg`, Buffer.from(q.img.split(',')[1], 'base64'));
};

// Quem não é cadastrado não vê nada
for (const p of ['macs', 'tela?mac=x', 'eu', 'controle?mac=x']) prova(`sem chave: ${p}`, await st(`${B}/api/${p}`) === 401);
prova('o token dos Macs não vale no celular', await st(`${B}/api/macs`, { headers: { Authorization: `Bearer ${TOKEN}` } }) === 401);
for (const p of ['/status', '/screen.jpg', '/celular/estado', '/../agent.json', '/web/../../Info.plist']) prova(`não existe no endereço público: ${p}`, await st(B + p, { headers: { Authorization: `Bearer ${TOKEN}` } }) === 404);
prova('administração exige o token', await st(`${A}/celular/estado`) === 401);
prova('pedido de outra página é recusado', await st(`${B}/api/pedir`, { method: 'POST', headers: { Origin: 'https://outro.example' }, body: '{}' }) === 403);
const pedir = (codigo) => st(`${B}/api/pedir`, { method: 'POST', headers: { Origin: B }, body: JSON.stringify({ codigo, nome: 'x' }) });
prova('sem convite aberto, nenhum código serve', await pedir('AAAAAAAAAA') === 403);
let e = await adm('convite');
for (let i = 0; i < 5; i++) await pedir('AAAAAAAAAA');
prova('cinco erros anulam o código', await pedir(e.codigo) === 403 && !(await adm('estado', 'GET')).codigo);

// Cadastro pela página
const nav = await chromium.launch();
const ctx = await nav.newContext({ ...devices['Galaxy S9+'], viewport: { width: 390, height: 780 } });
const pg = await ctx.newPage();
const erros = [];
pg.on('pageerror', (x) => erros.push(x.message));
pg.on('console', (m) => { if (m.type() === 'error' && !/401|403|Security negotiation failed|connecting/.test(m.text())) erros.push(m.text()); });
e = await adm('convite');
await pg.goto(`${B}/entrar#${e.codigo}`);
await pg.waitForSelector('#cadastro:not([hidden])');
await pg.fill('#nome', 'Samsung de teste');
await pg.screenshot({ path: 'fotos/1-cadastro.png' });
await pg.click('#form-cadastro button');
await pg.waitForSelector('#pendente:not([hidden])');
e = await adm('estado', 'GET');
const ap = e.aparelhos[0];
prova('entra como pendente, com o mesmo número', !ap.autorizado && await pg.textContent('#numero') === ap.numero);
await pg.screenshot({ path: 'fotos/2-pendente.png' });
const cookie = (await ctx.cookies(B)).map((c) => `${c.name}=${c.value}`).join('; ');
prova('pendente ainda não vê os Macs', await st(`${B}/api/macs`, { headers: { Cookie: cookie } }) === 403);
prova('o código não serve duas vezes', await pedir(e.codigo ?? 'BBBBBBBBBB') === 403);
prova('a chave do celular não fica gravada no Mac', !readFileSync(process.env.HOME + '/Library/Application Support/MeusMacs/celulares.json', 'utf8').includes(cookie.split('.').pop()));
await adm(`autorizar?id=${ap.id}`);
await pg.waitForSelector('.mac', { timeout: 20000 });
await pg.waitForTimeout(6000);
await pg.screenshot({ path: 'fotos/3-macs.png' });
prova('depois de autorizado, vê os Macs', await pg.locator('.mac').count() >= 1);
console.log('  miniatura visível:', await pg.locator('.mac img').isVisible());

// Controle, com o Compartilhamento de Tela do macOS
const logTeclas = () => readFileSync('teclas.log', 'utf8').trim().split('\n').pop();
const entrar = async (senha) => {
  await pg.click('.mac .principal');
  await pg.fill('#usuario', process.env.USUARIO); await pg.fill('#senha', senha);
  await pg.click('#form-acesso [type=submit]');
};
if (await pg.locator('.mac .principal').isEnabled()) {
  await entrar('senha-errada');
  await pg.waitForFunction(() => /não aceit/.test(document.querySelector('#estado-controle p').textContent), null, { timeout: 40000 }).catch(() => {});
  console.log('  senha errada:', await pg.textContent('#estado-controle p'));
  prova('senha errada é recusada', await pg.locator('#estado-controle').isVisible());
  await pg.click('#estado-controle button');
  await entrar(process.env.SENHA);
  const ok = await pg.waitForFunction(() => document.querySelector('#estado-controle').hidden, null, { timeout: 40000 }).then(() => true, () => false);
  prova('controla o Mac com usuário e senha', ok, ok ? '' : await pg.textContent('#estado-controle p'));
  // Agora a sessão aberta no Mac, com a senha própria do Compartilhamento de Tela.
  await pg.click('#fechar');
  await pg.evaluate(async () => { const { default: R } = await import('/novnc.js'); R.prototype._isSupportedSecurityType = (t) => t === 2; });
  await entrar('prova123');
  const ok2 = await pg.waitForFunction(() => document.querySelector('#estado-controle').hidden, null, { timeout: 40000 }).then(() => true, () => false);
  console.log('  sessão em uso:', ok2, ok2 ? '' : await pg.textContent('#estado-controle p'));
  if (ok2) {
    await pg.waitForTimeout(8000);
    await fluidez('conectado');
    await foto('4-controle');
    const cx = await pg.locator('#tela-remota canvas').boundingBox();
    await pg.touchscreen.tap(cx.x + cx.width / 2, cx.y + cx.height / 2); await pg.waitForTimeout(1500);
    const [mx, my] = logTeclas().match(/mouse=(-?\d+),(-?\d+)/).slice(1).map(Number);
    console.log('  mouse após o toque no centro:', mx, my);
    await pg.click('#abrir-teclado');
    for (const [t, bit] of [['comando', '100000'], ['opcao', '80000'], ['controle', '40000'], ['maiuscula', '20000']]) {
      await pg.click(`[data-tecla=${t}]`); await pg.waitForTimeout(700);
      const l = logTeclas();
      console.log(`  tecla ${t}: ${l.includes(`flags=${bit} `) ? 'chegou' : 'sem registro nesta máquina virtual'}`);
      await pg.click(`[data-tecla=${t}]`); await pg.waitForTimeout(500);
    }
    await pg.locator('#teclado').pressSequentially('Prova 123');
    await foto('5-teclado');
    await pg.click('#modo'); await pg.waitForTimeout(500);
    await foto('6-aproximado');
    await fluidez('aproximado');
    await adm(`remover?id=${ap.id}`);
    await pg.waitForTimeout(2500);
    prova('remover o aparelho derruba o controle aberto', await pg.locator('#estado-controle').isVisible());
  }
} else prova('Compartilhamento de Tela disponível para o teste', false);
await adm(`remover?id=${ap.id}`);
prova('removido, perde o acesso', await st(`${B}/api/macs`, { headers: { Cookie: cookie } }) === 401);
prova('sem erros na página', erros.length === 0, erros.join(' | '));
await nav.close();
console.log(falhas ? `${falhas} prova(s) falharam` : 'Todas as provas passaram');
process.exit(falhas ? 1 : 0);
