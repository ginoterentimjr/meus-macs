// Painel do celular do Meus Macs. Conversa só com o Mac que o serviu.
const $ = (id) => document.getElementById(id);
const instalado = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
// O iPhone Duo informa 466 x 678 nas duas telas, aberto ou fechado: serve para reconhecer o aparelho, nunca para medir a página.
const duo = ios && Math.min(screen.width, screen.height) === 466 && Math.max(screen.width, screen.height) === 678;
// No Duo aberto, a barra de estado opaca encolhe o aplicativo ao voltar do segundo plano. O iOS lê isto ao adicionar à Tela de Início.
if (duo) document.querySelector('meta[name=apple-mobile-web-app-status-bar-style]').content = 'black-translucent';
$('ajuda-duo').hidden = !duo;
let mensagem = '';

async function api(caminho, corpo) {
  const r = await fetch('/api/' + caminho, corpo === undefined ? { cache: 'no-store' }
    : { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(corpo) });
  const dados = await r.json().catch(() => ({}));
  return { ok: r.ok, status: r.status, dados };
}

function mostrar(id) {
  for (const t of ['carregando', 'cadastro', 'pendente', 'lista', 'controle']) $(t).hidden = t !== id;
  $('topo').hidden = id === 'controle';
}

// ---------- Cadastro ----------

const formatar = (t) => { const c = t.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 10); return c.length > 5 ? c.slice(0, 5) + '-' + c.slice(5) : c; };

function prepararCadastro() {
  const codigo = formatar(location.hash.slice(1));
  if (codigo && !$('codigo').value) $('codigo').value = codigo;
  if (!$('nome').value) $('nome').value = duo ? 'iPhone Duo' : ios ? 'iPhone' : /SM-|Samsung/i.test(navigator.userAgent) ? 'Samsung' : /Android/.test(navigator.userAgent) ? 'Celular Android' : 'Navegador';
  // No iPhone, o aplicativo instalado guarda a própria chave: instala-se primeiro, e o código segue junto.
  $('dica-iphone').hidden = !(ios && !instalado);
  if (!$('manifesto')) {
    const l = document.createElement('link');
    l.id = 'manifesto'; l.rel = 'manifest';
    l.href = '/manifest.json' + (ios && codigo ? '?codigo=' + codigo.replace('-', '') : '');
    document.head.append(l);
  }
  mostrar('cadastro');
}

$('codigo').addEventListener('input', (e) => { e.target.value = formatar(e.target.value); });

$('form-cadastro').addEventListener('submit', async (e) => {
  e.preventDefault();
  const botao = e.submitter ?? e.target.querySelector('button'), erro = $('erro-cadastro');
  erro.hidden = true; botao.disabled = true;
  try {
    const r = await api('pedir', { codigo: $('codigo').value, nome: $('nome').value });
    if (!r.ok) throw new Error(r.dados.mensagem || 'Não foi possível solicitar o acesso.');
    history.replaceState(null, '', '/');
    verificar();
  } catch (x) {
    erro.textContent = x instanceof TypeError ? 'Sem conexão com o Mac. Tente novamente.' : x.message;
    erro.hidden = false;
  }
  botao.disabled = false;
});

let relogio;
async function verificar() {
  clearTimeout(relogio);
  let r;
  try { r = await api('eu'); } catch { relogio = setTimeout(verificar, 4000); $('carregando').firstElementChild.textContent = 'O Mac não respondeu. Tentando novamente…'; return; }
  if (r.status === 401) return prepararCadastro();
  if (!r.ok) { relogio = setTimeout(verificar, 4000); return; }
  if (r.dados.estado === 'pendente') {
    $('numero').textContent = r.dados.numero;
    mostrar('pendente');
    relogio = setTimeout(verificar, 2500);
    return;
  }
  $('meu-nome').textContent = r.dados.nome;
  if (!$('manifesto')) { const l = document.createElement('link'); l.id = 'manifesto'; l.rel = 'manifest'; l.href = '/manifest.json'; document.head.append(l); }
  mostrar('lista');
  atualizar();
}

// ---------- Macs ----------

const cartoes = new Map();
const tempo = (s) => { const m = Math.floor(s / 60); return m < 60 ? `${m} min` : m < 1440 ? `${Math.floor(m / 60)} h` : `${Math.floor(m / 1440)} d`; };

function novoCartao(id) {
  const c = document.createElement('article');
  c.className = 'mac';
  c.innerHTML = `<div class="miniatura"><span class="selo"></span><p></p><img alt="" hidden></div>
    <div class="linha"><h3></h3><span></span></div><p class="detalhe"></p>
    <div class="botoes"><button class="principal">Controlar</button>
    <details><summary aria-label="Outras ações">Mais</summary><div><button data-acao="atualizar">Atualizar o Meus Macs</button><button data-acao="reiniciar">Reiniciar o agente</button></div></details></div>`;
  c.querySelector('.principal').onclick = () => pedirSenha(cartoes.get(id).mac);
  c.querySelectorAll('[data-acao]').forEach((b) => {
    b.onclick = async () => {
      c.querySelector('details').open = false;
      const r = await api(`${b.dataset.acao}?mac=${encodeURIComponent(id)}`, {}).catch(() => null);
      avisar(r?.ok ? `${cartoes.get(id).mac.nome}: pedido enviado.` : r?.dados.mensagem || 'Sem conexão com o Mac.', 5000);
    };
  });
  $('macs').append(c);
  const item = { el: c, mac: null, url: null };
  cartoes.set(id, item);
  return item;
}

let avisoAte = 0;
function avisar(texto, ms = 0) {
  if (!ms && Date.now() < avisoAte) return;
  if (ms) avisoAte = Date.now() + ms;
  $('aviso').textContent = texto; $('aviso').hidden = !texto;
}

function desenhar(macs) {
  for (const [id, item] of cartoes) if (!macs.some((m) => m.id === id)) { if (item.url) URL.revokeObjectURL(item.url); item.el.remove(); cartoes.delete(id); }
  for (const m of macs) {
    const item = cartoes.get(m.id) ?? novoCartao(m.id), e = item.el;
    item.mac = m;
    e.classList.toggle('desligado', !m.ligado);
    e.querySelector('h3').textContent = m.nome;
    e.querySelector('.linha span').textContent = m.ligado && m.bateria != null ? `Bateria ${m.bateria}%` : '';
    const selo = e.querySelector('.selo');
    selo.className = 'selo' + (!m.ligado ? ' fora' : m.bloqueado ? ' bloqueado' : '');
    selo.textContent = !m.ligado ? 'Desligado' : m.bloqueado ? 'Bloqueado' : 'Ligado';
    e.querySelector('.detalhe').textContent = !m.ligado ? (m.visto ? `${m.modelo} · visto há ${tempo(Date.now() / 1000 - m.visto)}` : m.modelo)
      : !m.controle ? 'Ative o Compartilhamento de Tela neste Mac para controlá-lo.'
      : `${m.modelo} · ${m.bloqueado ? 'tela bloqueada' : m.ocioso < 60 ? 'em uso agora' : 'sem uso há ' + tempo(m.ocioso)}`;
    e.querySelector('.miniatura p').textContent = !m.ligado ? 'Desligado, em repouso ou fora de alcance' : !m.tela ? 'Miniatura sem permissão neste Mac' : 'Carregando a tela…';
    if (!m.ligado || !m.tela) e.querySelector('img').hidden = true;
    e.querySelector('.principal').disabled = !m.ligado || !m.controle;
    e.querySelector('details').hidden = !m.ligado;
    if ($('macs').children[macs.indexOf(m)] !== e) $('macs').insertBefore(e, $('macs').children[macs.indexOf(m)] ?? null);
  }
}

async function miniatura(item) {
  if (!item.mac.ligado || !item.mac.tela) return;
  try {
    const r = await fetch(`/api/tela?w=640&mac=${encodeURIComponent(item.mac.id)}`, { cache: 'no-store' });
    if (!r.ok) return;
    const url = URL.createObjectURL(await r.blob()), img = item.el.querySelector('img');
    img.src = url; img.hidden = false; img.alt = `Tela de ${item.mac.nome}`;
    if (item.url) URL.revokeObjectURL(item.url);
    item.url = url;
  } catch { /* na próxima rodada */ }
}

async function atualizar() {
  clearTimeout(relogio);
  if (document.hidden || $('lista').hidden) return;
  try {
    const r = await api('macs');
    if (r.status === 401 || r.status === 403) return verificar();
    if (r.ok) { desenhar(r.dados); avisar(''); await Promise.all([...cartoes.values()].map(miniatura)); }
  } catch { avisar('Sem conexão com o Mac. Tentando novamente…'); }
  relogio = setTimeout(atualizar, 5000);
}
document.addEventListener('visibilitychange', () => { if (!document.hidden) { if (!$('lista').hidden) atualizar(); else if ($('controle').hidden && $('cadastro').hidden) verificar(); } });

$('sair').onclick = async () => {
  if ($('sair').dataset.certeza) { await api('sair', {}).catch(() => {}); location.replace('/'); return; }
  $('sair').dataset.certeza = '1'; $('sair').textContent = 'Toque de novo para confirmar';
  setTimeout(() => { delete $('sair').dataset.certeza; $('sair').textContent = 'Remover acesso'; }, 4000);
};

// ---------- Controle ----------

let rfb = null, alvo = null, conectou = false, tentativa = 0;
const registrar = (texto) => { api('registro', { texto }).catch(() => {}); };

function pedirSenha(mac) {
  alvo = mac;
  $('acesso-mac').textContent = mac.nome;
  $('senha').value = '';
  try { $('usuario').value = localStorage.getItem('usuario:' + mac.id) ?? ''; } catch { /* sem armazenamento */ }
  $('acesso').showModal();
  ($('usuario').value ? $('senha') : $('usuario')).focus();
}
$('cancelar-acesso').onclick = () => $('acesso').close();
$('form-acesso').addEventListener('submit', (e) => {
  e.preventDefault();
  const usuario = $('usuario').value.trim(), senha = $('senha').value;
  if (!usuario || !senha) return ($(usuario ? 'senha' : 'usuario')).focus();
  $('senha').value = '';
  $('acesso').close();
  controlar(alvo, usuario, senha);
});

function estado(texto, voltar) {
  const e = $('estado-controle');
  e.hidden = !texto;
  e.firstElementChild.textContent = texto || '';
  e.lastElementChild.hidden = !voltar;
}
$('estado-controle').lastElementChild.onclick = encerrar;
$('fechar').onclick = encerrar;

async function controlar(mac, username, password) {
  clearTimeout(relogio);
  conectou = false; mensagem = '';
  reiniciarGestos();
  mostrar('controle'); arranjar();
  estado(`Conectando a ${mac.nome}…`, true);
  const vez = ++tentativa;
  let RFB;
  try {
    ({ default: RFB } = await Promise.race([import('/novnc.js'), new Promise((_, nao) => setTimeout(() => nao(new Error('tempo esgotado')), 20000))]));
  } catch (x) {
    registrar('não carregou o controle: ' + x.message);
    if (vez === tentativa) estado('Não foi possível carregar o controle. Tente novamente.', true);
    return;
  }
  if (vez !== tentativa || $('controle').hidden) return;
  const sessao = new RFB($('tela-remota'), `${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/api/controle?mac=${encodeURIComponent(mac.id)}`,
    { shared: true, credentials: { username, password } });
  rfb = sessao;
  // Uma sessão nova no macOS pode demorar; além disso, encerra e explica.
  const limite = setTimeout(() => {
    if (rfb !== sessao || conectou) return;
    registrar('sem resposta do Compartilhamento de Tela em 40 s');
    mensagem = 'O Mac não respondeu a tempo. Confira se ele está acordado, com a sessão do seu usuário aberta, e tente novamente.';
    sessao.disconnect();
  }, 40000);
  sessao.scaleViewport = true;
  sessao.focusOnClick = false;
  sessao.background = '#1B1512';
  sessao.qualityLevel = 6; sessao.compressionLevel = 4;
  sessao.addEventListener('connect', () => {
    conectou = true; clearTimeout(limite); estado('');
    registrar('conectado');
    cursor.x = sessao._fbWidth / 2; cursor.y = sessao._fbHeight / 2;
    observarQuadro.observe(sessao._canvas); arranjar(); aplicar();
    let vista = false;
    try { vista = localStorage.getItem('ajuda-vista') === '1'; localStorage.setItem('ajuda-vista', '1'); } catch { /* sem armazenamento */ }
    if (!vista && matchMedia('(pointer: coarse)').matches) $('ajuda').showModal();
    try { localStorage.setItem('usuario:' + mac.id, username); } catch { /* sem armazenamento */ }
  });
  sessao.addEventListener('credentialsrequired', () => { mensagem = 'Este Mac pediu outro tipo de acesso. Confira o Compartilhamento de Tela em Ajustes do Sistema.'; sessao.disconnect(); });
  sessao.addEventListener('securityfailure', () => { mensagem = 'Usuário ou senha não aceitos pelo Mac. Confira e tente novamente.'; });
  sessao.addEventListener('disconnect', () => {
    clearTimeout(limite);
    if (rfb !== sessao) return;
    registrar('encerrado: ' + (mensagem || (conectou ? 'após conectar' : 'antes de conectar')));
    rfb = null; $('teclado').blur();
    estado(mensagem || (conectou ? 'A conexão foi encerrada.' : 'O Mac não aceitou a conexão. Confira o usuário, a senha e o Compartilhamento de Tela.'), true);
  });
}

function encerrar() {
  const s = rfb; rfb = null; tentativa++;
  try { s?.disconnect(); } catch { /* já encerrada */ }
  soltarModificadoras(); $('teclado').blur(); reiniciarGestos();
  mostrar('lista'); atualizar();
}

// ---------- Gestos ----------
// Trackpad (padrão): um dedo desliza o cursor, como no trackpad do Mac, e o toque clica onde o cursor está.
// Toque: o clique acontece onde o dedo toca; com zoom, um dedo desloca a imagem.
// Nos dois modos: dois dedos rolam, a pinça aproxima, o toque com dois dedos é o clique secundário
// e tocar, segurar e deslizar arrasta. Os eventos seguem direto ao Mac, nas coordenadas da tela dele.

const palco = $('palco'), cobertura = $('cobertura'), seta = $('cursor');
const BOTAO = { esquerdo: 1, direito: 4, acima: 8, abaixo: 16, esquerda: 32, direita: 64 };
const PASSO = 14;      // deslize, em pixels do celular, de cada passo de rolagem
const SEGURAR = 450;   // tempo parado, em ms, que inicia o arrasto
const FOLGA = 10;      // movimento, em pixels, que ainda conta como toque
let zoom = 1, px = 0, py = 0, modo = 'trackpad', modoAtual = modo;
try { if (localStorage.getItem('modo') === 'toque') modo = 'toque'; } catch { /* sem armazenamento */ }
const cursor = { x: 0, y: 0 };
let botoes = 0, envio = 0;

const limitar = (v, a, b) => Math.min(b, Math.max(a, v));
const conectada = () => rfb && rfb._rfbConnectionState === 'connected' && rfb._fbWidth > 0;
const quadro = () => rfb._canvas.getBoundingClientRect();

function enviar() {
  cancelAnimationFrame(envio); envio = 0;
  if (!conectada()) return;
  rfb.constructor.messages.pointerEvent(rfb._sock, Math.round(cursor.x), Math.round(cursor.y), botoes);
}
const enviarNoQuadro = () => { if (!envio) envio = requestAnimationFrame(enviar); };
function clicar(mascara) { enviar(); botoes |= mascara; enviar(); botoes &= ~mascara; enviar(); }

// Leva o cursor ao ponto tocado (modo Toque).
function apontar(cx, cy) {
  if (!conectada()) return;
  const r = quadro();
  if (!r.width) return;
  cursor.x = limitar((cx - r.left) / r.width * rfb._fbWidth, 0, rfb._fbWidth - 1);
  cursor.y = limitar((cy - r.top) / r.height * rfb._fbHeight, 0, rfb._fbHeight - 1);
  desenharCursor();
}

// Desliza o cursor (modo Trackpad): devagar é preciso, rápido atravessa a tela.
function deslizar(dx, dy, velocidade) {
  if (!conectada()) return;
  const r = quadro(), ganho = limitar(0.75 + velocidade * 1.1, 0.75, 3);
  if (!r.width) return;
  cursor.x = limitar(cursor.x + dx * ganho * rfb._fbWidth / r.width, 0, rfb._fbWidth - 1);
  cursor.y = limitar(cursor.y + dy * ganho * rfb._fbHeight / r.height, 0, rfb._fbHeight - 1);
  desenharCursor(); seguirCursor();
}

function noPalco() {
  const r = quadro(), p = palco.getBoundingClientRect();
  return [r.left - p.left + cursor.x / rfb._fbWidth * r.width, r.top - p.top + cursor.y / rfb._fbHeight * r.height];
}
const mostrarCursor = (sim) => { seta.toggleAttribute('hidden', !sim); };   // SVG não tem a propriedade hidden
function desenharCursor() {
  if (!conectada()) return mostrarCursor(false);
  const [x, y] = noPalco();
  seta.style.transform = `translate(${x}px, ${y}px)`;
  mostrarCursor(true);
}
const observarQuadro = new ResizeObserver(() => desenharCursor());

// Com zoom, a imagem acompanha o cursor quando ele chega perto da borda.
function seguirCursor() {
  if (zoom <= 1 || modoAtual !== 'trackpad') return;
  const [x, y] = noPalco(), m = 56, w = palco.clientWidth, h = palco.clientHeight;
  const ax = x < m ? m - x : x > w - m ? w - m - x : 0, ay = y < m ? m - y : y > h - m ? h - m - y : 0;
  if (ax || ay) { px += ax; py += ay; aplicar(); }
}

function imagem() {
  const w = palco.clientWidth, h = palco.clientHeight;
  if (!conectada()) return [w * zoom, h * zoom];
  const e = Math.min(w / rfb._fbWidth, h / rfb._fbHeight) * zoom;
  return [rfb._fbWidth * e, rfb._fbHeight * e];
}
function aplicar() {
  const w = palco.clientWidth, h = palco.clientHeight, t = $('tela-remota');
  // A imagem ocupa a largura ou a altura do palco: o limite é a borda dela, sem deixar faixa vazia além do necessário.
  const [iw, ih] = imagem(), ox = (w * zoom - iw) / 2, oy = (h * zoom - ih) / 2;
  px = iw <= w ? (w - iw) / 2 - ox : limitar(px, w - iw - ox, -ox);
  // Com espaço de sobra, a tela do Mac sobe e o restante serve de trackpad: a mão não cobre a imagem.
  const sobra = h - ih, livre = ios && conectada() && sobra >= 120;
  py = livre ? -oy : ih <= h ? sobra / 2 - oy : limitar(py, h - ih - oy, -oy);
  $('superficie').hidden = !livre;
  if (livre) $('superficie').style.top = ih + 10 + 'px';
  t.style.width = zoom * 100 + '%'; t.style.height = zoom * 100 + '%';
  t.style.transform = `translate(${px}px, ${py}px)`;
  $('ajustar').textContent = zoom > 1.01 ? 'Ajustar' : 'Ampliar';
  $('ajustar').setAttribute('aria-label', zoom > 1.01 ? 'Mostrar a tela inteira' : 'Ampliar em torno do cursor');
  desenharCursor();
}
new ResizeObserver(aplicar).observe(palco);

function ampliar(novo, x, y) {
  novo = limitar(novo, 1, 5);
  px = x - (x - px) * novo / zoom; py = y - (y - py) * novo / zoom;
  zoom = novo; aplicar();
}
// Um toque amplia em torno do cursor até preencher a tela do celular; outro volta à tela inteira.
$('ajustar').onclick = () => {
  if (!conectada()) return;
  if (zoom > 1.01) { zoom = 1; px = py = 0; return aplicar(); }
  const w = palco.clientWidth, h = palco.clientHeight, [iw, ih] = imagem(), [x, y] = noPalco();
  zoom = limitar(Math.max(w / iw, h / ih), 2, 3.2);
  px = w / 2 - x * zoom; py = h / 2 - y * zoom;
  aplicar();
};

let avisoGesto = 0;
function dica(texto) {
  const d = $('dica-gesto');
  d.textContent = texto; d.hidden = false;
  clearTimeout(avisoGesto); avisoGesto = setTimeout(() => { d.hidden = true; }, 2800);
}
function definirModo(m, avisar) {
  modo = modoAtual = m;
  try { localStorage.setItem('modo', m); } catch { /* sem armazenamento */ }
  $('modo').textContent = m === 'trackpad' ? 'Trackpad' : 'Toque';
  $('modo').setAttribute('aria-label', `Modo de uso: ${$('modo').textContent}`);
  if (avisar) dica(m === 'trackpad' ? 'Trackpad: deslize para mover o cursor e toque para clicar.' : 'Toque: o clique acontece onde o dedo toca.');
}
definirModo(modo, false);
$('modo').onclick = () => definirModo(modo === 'trackpad' ? 'toque' : 'trackpad', true);
$('abrir-ajuda').onclick = () => { $('teclado').blur(); $('ajuda').showModal(); };

const toques = new Map();
let gesto = null, primeiro = null, moveu = false, longo = 0, dois = null, ultimoToque = null, inercia = 0;

function reiniciarGestos() {
  clearTimeout(longo); pararInercia(); observarQuadro.disconnect();
  if (botoes) { botoes = 0; enviar(); }
  toques.clear(); gesto = null; dois = null;
  ampliouSozinho = false; zoom = 1; px = py = 0; aplicar();
  mostrarCursor(false); seta.classList.remove('preso');
}

function centro() {
  const [a, b] = [...toques.values()];
  return [(a.x + b.x) / 2, (a.y + b.y) / 2, Math.hypot(a.x - b.x, a.y - b.y)];
}

function comecarArrasto() {
  if (gesto !== 'um' || moveu) return;
  const t = toques.get(primeiro);
  if (!t) return;
  if (modoAtual === 'toque') apontar(t.x, t.y);
  gesto = 'arrasto'; botoes = BOTAO.esquerdo; enviar();
  seta.classList.add('preso');
  navigator.vibrate?.(12);
}

function tocar(t, quando) {
  if (modoAtual === 'toque') {
    // O segundo toque de um clique duplo repete o ponto do primeiro, como pede o macOS.
    const repete = ultimoToque && quando - ultimoToque.t < 450 && Math.hypot(t.x - ultimoToque.x, t.y - ultimoToque.y) < 28;
    if (!repete) apontar(t.x, t.y);
    ultimoToque = { t: quando, x: t.x, y: t.y };
  }
  clicar(BOTAO.esquerdo);
  seta.classList.add('clique'); setTimeout(() => seta.classList.remove('clique'), 140);
}

// Dedos que descem mostram o que está acima, como em qualquer página no celular.
function emitirRolagem(r) {
  for (let n = 0; r.ay >= PASSO && n < 12; n++) { clicar(BOTAO.acima); r.ay -= PASSO; }
  for (let n = 0; r.ay <= -PASSO && n < 12; n++) { clicar(BOTAO.abaixo); r.ay += PASSO; }
  for (let n = 0; r.ax >= PASSO && n < 12; n++) { clicar(BOTAO.esquerda); r.ax -= PASSO; }
  for (let n = 0; r.ax <= -PASSO && n < 12; n++) { clicar(BOTAO.direita); r.ax += PASSO; }
}

function iniciarInercia(quando) {
  // Velocidade média dos últimos 100 ms: parar os dedos antes de soltar encerra a rolagem ali.
  const r = dois, rastro = r.rastro.filter(([t]) => t > quando - 100);
  if (rastro.length < 3) return;
  const [t1, p1] = rastro[0], [t2, p2] = rastro.at(-1);
  let v = limitar((p2 - p1) / Math.max(16, t2 - t1), -3, 3), antes = performance.now();
  if (Math.abs(v) < 0.35) return;
  const passo = (agora) => {
    const dt = Math.min(48, agora - antes); antes = agora;
    if (r.eixo === 'y') r.ay += v * dt; else r.ax += v * dt;
    emitirRolagem(r);
    v *= Math.pow(0.95, dt / 16);
    inercia = Math.abs(v) > 0.05 && conectada() ? requestAnimationFrame(passo) : 0;
  };
  inercia = requestAnimationFrame(passo);
}
function pararInercia() { cancelAnimationFrame(inercia); inercia = 0; }

cobertura.addEventListener('contextmenu', (e) => e.preventDefault());
// Tocar na tela do Mac não fecha o teclado do celular: ele fecha pelo botão Teclado.
for (const n of ['touchstart', 'mousedown']) cobertura.addEventListener(n, (e) => e.preventDefault(), { passive: false });
cobertura.addEventListener('pointerdown', (e) => {
  if (!conectada()) return;
  try { cobertura.setPointerCapture(e.pointerId); } catch { /* ponteiro já encerrado */ }
  pararInercia();
  toques.set(e.pointerId, { x0: e.clientX, y0: e.clientY, x: e.clientX, y: e.clientY, t: e.timeStamp, inicio: e.timeStamp });
  if (toques.size === 1) {
    gesto = 'um'; primeiro = e.pointerId; moveu = false;
    modoAtual = !$('superficie').hidden && e.clientY > $('superficie').getBoundingClientRect().top ? 'trackpad' : modo;
    clearTimeout(longo); longo = setTimeout(comecarArrasto, SEGURAR);
  } else if (toques.size === 2 && gesto === 'um') {
    clearTimeout(longo);
    const [cx, cy, d] = centro();
    gesto = 'dois';
    dois = { d0: d, d, cx0: cx, cy0: cy, cx, cy, ax: 0, ay: 0, eixo: 'y', t0: e.timeStamp, rastro: [] };
  } else if (gesto !== 'arrasto') gesto = 'fim';
});

cobertura.addEventListener('pointermove', (e) => {
  const t = toques.get(e.pointerId);
  if (!t || !conectada()) return;
  let dx = e.clientX - t.x, dy = e.clientY - t.y;
  const dt = Math.max(1, e.timeStamp - t.t);
  t.x = e.clientX; t.y = e.clientY; t.t = e.timeStamp;

  if (gesto === 'um' || gesto === 'arrasto') {
    if (e.pointerId !== primeiro) return;
    if (!moveu) {
      if (Math.hypot(t.x - t.x0, t.y - t.y0) <= FOLGA) return;
      moveu = true; clearTimeout(longo);
      dx = t.x - t.x0; dy = t.y - t.y0;
    }
    if (modoAtual === 'trackpad') { deslizar(dx, dy, Math.hypot(dx, dy) / dt); enviarNoQuadro(); }
    else if (gesto === 'arrasto' || zoom <= 1) { apontar(t.x, t.y); enviarNoQuadro(); }
    else { px += dx; py += dy; aplicar(); }
    return;
  }

  if (toques.size < 2 || !dois || !['dois', 'rolar', 'pinca'].includes(gesto)) return;
  const [cx, cy, d] = centro(), mx = cx - dois.cx, my = cy - dois.cy;
  if (gesto === 'dois') {
    if (Math.abs(d - dois.d0) > 28 && Math.abs(d / dois.d0 - 1) > 0.15) gesto = 'pinca';
    else if (Math.hypot(cx - dois.cx0, cy - dois.cy0) > FOLGA) {
      gesto = 'rolar';
      dois.eixo = Math.abs(cx - dois.cx0) > 1.5 * Math.abs(cy - dois.cy0) ? 'x' : 'y';
      if (modoAtual === 'toque') { apontar(cx, cy); enviar(); }
    }
  }
  if (gesto === 'rolar') {
    if (dois.eixo === 'y') dois.ay += my; else dois.ax += mx;
    dois.rastro.push([e.timeStamp, dois.eixo === 'y' ? cy : cx]);
    while (dois.rastro[0][0] < e.timeStamp - 100) dois.rastro.shift();
    emitirRolagem(dois);
  } else if (gesto === 'pinca') {
    const r = palco.getBoundingClientRect();
    px += mx; py += my;
    ampliar(zoom * d / Math.max(1, dois.d), cx - r.left, cy - r.top);
  }
  dois.cx = cx; dois.cy = cy; dois.d = d;
});

function soltar(e) {
  const t = toques.get(e.pointerId);
  if (!t) return;
  const valeu = e.type === 'pointerup';
  if ((gesto === 'um' || gesto === 'arrasto') && e.pointerId === primeiro) {
    clearTimeout(longo);
    if (gesto === 'um' && !moveu && valeu && e.timeStamp - t.inicio < SEGURAR) tocar(t, e.timeStamp);
    if (gesto === 'arrasto') { botoes = 0; enviar(); seta.classList.remove('preso'); }
    gesto = 'fim';
  } else if (gesto === 'dois') {
    if (valeu && e.timeStamp - dois.t0 < 400) {
      if (modoAtual === 'toque') apontar(dois.cx, dois.cy);
      clicar(BOTAO.direito);
      navigator.vibrate?.(8);
    }
    gesto = 'fim';
  } else if (gesto === 'rolar') { gesto = 'fim'; iniciarInercia(e.timeStamp); }
  else if (gesto === 'pinca') gesto = 'fim';
  toques.delete(e.pointerId);
  if (!toques.size) gesto = null;
}
cobertura.addEventListener('pointerup', soltar);
cobertura.addEventListener('pointercancel', soltar);

// ---------- Arranjo ----------
// Um só aplicativo para todos os aparelhos. No iPhone, inclusive o Duo, a página se reorganiza pelo espaço que tem:
// deitado, os botões vão para a lateral quando isso deixa a tela do Mac maior; no Duo aberto e em pé,
// o Mac ocupa a metade de cima e a de baixo tem o trackpad e as teclas (dobrado ao meio, parece um notebook).
const LATERAL = 92, BARRA = 61;
function arranjar() {
  const c = $('controle');
  if (c.hidden) return;
  const digitando = document.activeElement === $('teclado'), vv = window.visualViewport;
  // No iPhone, o teclado cobre a página em vez de encolhê-la. Alturas absurdas, relatadas no Duo, são ignoradas.
  const coberta = ios && digitando && vv && vv.height > 120 && vv.height < innerHeight - 80;
  c.style.height = coberta ? vv.height + 'px' : ''; c.style.bottom = coberta ? 'auto' : '';
  c.style.top = coberta ? Math.max(0, vv.offsetTop) + 'px' : '';
  c.classList.toggle('coberta', !!coberta);
  if (!ios) { $('teclas').hidden = !digitando; return; }
  const e = getComputedStyle(c), n = (v) => parseFloat(v) || 0;
  const w = c.clientWidth - n(e.paddingLeft) - n(e.paddingRight), h = c.clientHeight - n(e.paddingTop);
  const base = coberta ? 0 : n(getComputedStyle($('medida')).paddingBottom);
  const razao = conectada() ? rfb._fbWidth / rfb._fbHeight : 1.6;
  const lateral = !digitando && w > h && Math.min(w - LATERAL, h * razao) > Math.min(w, (h - BARRA - base) * razao);
  const mesa = !lateral && !coberta && w >= 600 && h >= 740;
  c.classList.toggle('lateral', lateral);
  c.classList.toggle('mesa', mesa);
  c.classList.toggle('baixa', !!digitando && h < 460);
  $('teclas').hidden = !(digitando || mesa);
  // Com o teclado aberto e pouca altura, a imagem ficaria miúda: amplia em torno do cursor e desfaz ao fechar o teclado.
  const aperto = !!coberta && conectada() && palco.clientHeight * razao < w * 0.7;
  if (aperto && !ampliouSozinho && zoom <= 1.01) { ampliouSozinho = true; aplicar(); $('ajustar').click(); }
  else if (!digitando && ampliouSozinho) { ampliouSozinho = false; zoom = 1; px = py = 0; aplicar(); }
}
let ampliouSozinho = false;
// Ao abrir ou fechar o Duo, o iOS avisa antes de a página ter o tamanho novo: confere de novo logo depois.
let conferencias = [];
function rearranjar() {
  conferencias.forEach(clearTimeout);
  arranjar(); conferencias = [60, 200, 500, 1000].map((t) => setTimeout(arranjar, t));
}
addEventListener('resize', rearranjar);
addEventListener('orientationchange', rearranjar);
window.visualViewport?.addEventListener('resize', rearranjar);
window.visualViewport?.addEventListener('scroll', arranjar);
document.addEventListener('visibilitychange', () => { if (!document.hidden) rearranjar(); });
new ResizeObserver(arranjar).observe($('medida'));

// ---------- Teclado ----------

const TECLAS = { esc: 0xff1b, tab: 0xff09, enter: 0xff0d, apagar: 0xff08, cima: 0xff52, baixo: 0xff54, esquerda: 0xff51, direita: 0xff53 };
const MODIFICADORAS = { comando: [0xffeb, '⌘'], opcao: [0xffe9, '⌥'], controle: [0xffe3, '⌃'], maiuscula: [0xffe1, '⇧'] };
const presas = new Set();
const caixa = $('teclado'), BASE = '                    ';
const simbolo = (c) => { const p = c.codePointAt(0); return p === 10 ? TECLAS.enter : p < 0x100 ? p : 0x01000000 + p; };

function tecla(k) { rfb?.sendKey(k, null); soltarModificadoras(); }
function soltarModificadoras() {
  for (const m of presas) rfb?.sendKey(MODIFICADORAS[m][0], null, false);
  presas.clear();
  document.querySelectorAll('#teclas [aria-pressed]').forEach((b) => b.setAttribute('aria-pressed', 'false'));
}
function limparCaixa() { caixa.value = BASE; caixa.setSelectionRange(BASE.length, BASE.length); anterior = BASE; }
let anterior = BASE;

// Compara o texto antes e depois: funciona com o corretor do Samsung, que reescreve a palavra inteira.
caixa.addEventListener('input', (e) => {
  const novo = caixa.value;
  let i = 0;
  while (i < novo.length && i < anterior.length && novo[i] === anterior[i]) i++;
  for (let n = [...anterior.slice(i)].length; n > 0; n--) tecla(TECLAS.apagar);
  for (const c of novo.slice(i)) tecla(simbolo(presas.size ? c.toLowerCase() : c));
  anterior = novo;
  if (!e.isComposing && (novo.length < 8 || novo.length > 200 || novo.endsWith('\n'))) limparCaixa();
});
caixa.addEventListener('compositionend', () => setTimeout(limparCaixa, 0));
caixa.addEventListener('keydown', (e) => {
  const k = { Escape: 'esc', Tab: 'tab', ArrowUp: 'cima', ArrowDown: 'baixo', ArrowLeft: 'esquerda', ArrowRight: 'direita' }[e.key];
  if (k) { e.preventDefault(); tecla(TECLAS[k]); }
});
caixa.addEventListener('focus', () => { limparCaixa(); rearranjar(); $('abrir-teclado').setAttribute('aria-pressed', 'true'); });
caixa.addEventListener('blur', () => { setTimeout(rearranjar, 0); $('abrir-teclado').setAttribute('aria-pressed', 'false'); soltarModificadoras(); });

// Os botões não tiram o foco da caixa: assim o teclado do celular continua aberto.
for (const n of ['pointerdown', 'mousedown']) $('barra').addEventListener(n, (e) => { if (e.target.closest('button')) e.preventDefault(); });
$('abrir-teclado').onclick = () => (document.activeElement === caixa ? caixa.blur() : caixa.focus());

for (const [id, rotulo] of [['esc', 'Esc'], ['tab', 'Tab'], ['comando'], ['opcao'], ['controle'], ['maiuscula'], ['esquerda', '←'], ['direita', '→'], ['cima', '↑'], ['baixo', '↓'], ['apagar', '⌫'], ['enter', '↩']]) {
  const b = document.createElement('button');
  b.type = 'button'; b.dataset.tecla = id; b.setAttribute('aria-label', { comando: 'Command', opcao: 'Option', controle: 'Control', maiuscula: 'Shift' }[id] ?? id);
  if (MODIFICADORAS[id]) {
    b.textContent = MODIFICADORAS[id][1]; b.setAttribute('aria-pressed', 'false');
    b.onclick = () => {
      const presa = presas.has(id);
      presas[presa ? 'delete' : 'add'](id);
      rfb?.sendKey(MODIFICADORAS[id][0], null, !presa);
      b.setAttribute('aria-pressed', String(!presa));
    };
  } else { b.textContent = rotulo; b.onclick = () => tecla(TECLAS[id]); }
  $('teclas').append(b);
}
// Atalhos do Mac, sempre com ⌘.
for (const [rotulo, k] of [['Copiar', 0x63], ['Colar', 0x76], ['Desfazer', 0x7a], ['Spotlight', 0x20], ['⌘Tab', 0xff09]]) {
  const b = document.createElement('button');
  b.type = 'button'; b.className = 'atalho'; b.dataset.atalho = rotulo; b.textContent = rotulo;
  b.onclick = () => {
    soltarModificadoras();
    rfb?.sendKey(MODIFICADORAS.comando[0], null, true); rfb?.sendKey(k, null); rfb?.sendKey(MODIFICADORAS.comando[0], null, false);
  };
  $('teclas').append(b);
}

verificar();
