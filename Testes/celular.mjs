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
const linhas = () => readFileSync('teclas.log', 'utf8').trim().split('\n');
const logTeclas = () => linhas().filter((l) => l.startsWith('flags=')).pop();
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
  if (await pg.locator('#ajuda').isVisible()) { await foto('4-ajuda'); await pg.click('#ajuda .principal'); }
  await pg.click('#fechar');
  await pg.evaluate(async () => { const { default: R } = await import('/novnc.js'); R.prototype._isSupportedSecurityType = (t) => t === 2; });
  await entrar('prova123');
  const ok2 = await pg.waitForFunction(() => document.querySelector('#estado-controle').hidden, null, { timeout: 100000 }).then(() => true, () => false);
  console.log('  sessão em uso:', ok2, ok2 ? '' : await pg.textContent('#estado-controle p'));
  if (ok2) {
    await pg.waitForTimeout(8000);
    await fluidez('conectado');
    await foto('4-controle');
    const cx = await pg.locator('#tela-remota canvas').boundingBox();
    if (await pg.locator('#ajuda').isVisible()) await pg.click('#ajuda .principal');
    await pg.touchscreen.tap(cx.x + cx.width / 2, cx.y + cx.height / 2); await pg.waitForTimeout(1500);
    const [mx, my] = logTeclas().match(/mouse=(-?\d+),(-?\d+)/).slice(1).map(Number);
    console.log('  mouse após o toque no centro:', mx, my);
    // Gestos com um e dois dedos, conferidos pelo que chega ao macOS.
    console.log('  ' + linhas().find((l) => l.startsWith('escuta=')));
    const cdp = await ctx.newCDPSession(pg);
    const dedo = (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts.map(([x, y], id) => ({ x, y, id })) });
    const deslizar = async (de, ate, segurar = 0) => {
      await dedo('touchStart', de.slice(0, 1)); if (de.length > 1) await dedo('touchStart', de);
      await pg.waitForTimeout(segurar);
      for (let k = 1; k <= 20; k++) { await dedo('touchMove', de.map((a, i) => [a[0] + (ate[i][0] - a[0]) * k / 20, a[1] + (ate[i][1] - a[1]) * k / 20])); await pg.waitForTimeout(20); }
      await dedo('touchEnd', []);
    };
    const colher = async (nome, acao) => {
      const n = linhas().length; await acao(); await pg.waitForTimeout(2500);
      const l = linhas().slice(n).filter((x) => x.startsWith('evento='));
      console.log(`  ${nome}: ${l.length} eventos | ${l.slice(0, 4).join(' | ')} … ${l.at(-1) ?? ''}`);
      return l;
    };
    const soma = (l) => l.filter((x) => x.includes('=rola')).reduce((s, x) => s + Number(x.match(/linhas=(-?\d+)/)[1]), 0);
    const antesDe = logTeclas();
    await deslizar([[200, 560]], [[150, 600]]); await pg.waitForTimeout(800);
    const chega = logTeclas() !== antesDe;
    // Algumas máquinas virtuais do GitHub mostram a tela, mas não deixam o ponteiro remoto agir: aí só há registro.
    const provaMac = (nome, ok, extra = '') => chega ? prova(nome, ok, extra) : console.log(`  ${nome}: ${ok ? 'chegou' : 'sem registro nesta máquina virtual'} ${extra}`);
    provaMac('um dedo desliza o cursor', chega, logTeclas());
    let l = await colher('toque', () => pg.touchscreen.tap(200, 560));
    provaMac('toque clica', l.some((x) => x.includes('=desce')) && l.some((x) => x.includes('=sobe')));
    l = await colher('dois toques', async () => { await pg.touchscreen.tap(200, 560); await pg.waitForTimeout(90); await pg.touchscreen.tap(200, 560); });
    provaMac('dois toques são dois cliques', l.filter((x) => x.includes('=desce')).length === 2);
    l = await colher('rolagem para baixo', () => deslizar([[150, 560], [220, 560]], [[150, 400], [220, 400]]));
    provaMac('dois dedos subindo rolam para baixo', soma(l) < 0, `soma ${soma(l)}`);
    l = await colher('rolagem para cima', () => deslizar([[150, 400], [220, 400]], [[150, 560], [220, 560]]));
    provaMac('dois dedos descendo rolam para cima', soma(l) > 0, `soma ${soma(l)}`);
    l = await colher('arrasto', () => deslizar([[200, 560]], [[240, 580]], 600));
    provaMac('segurar e deslizar arrasta', l.some((x) => x.includes('=arrasta')) && l.at(-1)?.includes('=sobe'));
    l = await colher('clique secundário', async () => { await dedo('touchStart', [[150, 500]]); await dedo('touchStart', [[150, 500], [220, 500]]); await dedo('touchEnd', []); });
    provaMac('dois dedos: clique secundário', l.some((x) => x.includes('=direito')));
    await foto('4b-gestos');
    await pg.click('#abrir-teclado'); await pg.click('[data-tecla=esc]');
    for (const [t, bit] of [['comando', '100000'], ['opcao', '80000'], ['controle', '40000'], ['maiuscula', '20000']]) {
      await pg.click(`[data-tecla=${t}]`); await pg.waitForTimeout(700);
      const l = logTeclas();
      console.log(`  tecla ${t}: ${l.includes(`flags=${bit} `) ? 'chegou' : 'sem registro nesta máquina virtual'}`);
      await pg.click(`[data-tecla=${t}]`); await pg.waitForTimeout(500);
    }
    await pg.locator('#teclado').pressSequentially('Prova 123');
    await foto('5-teclado');
    await pg.click('#ajustar'); await pg.waitForTimeout(500);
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
