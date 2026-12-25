// Painel do celular do Meus Macs. Conversa só com o Mac que o serviu.
const $ = (id) => document.getElementById(id);
const instalado = matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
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
  if (!$('nome').value) $('nome').value = ios ? 'iPhone' : /SM-|Samsung/i.test(navigator.userAgent) ? 'Samsung' : /Android/.test(navigator.userAgent) ? 'Celular Android' : 'Navegador';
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
  zoom = 1; px = py = 0; aplicar(); definirModo(false);
  mostrar('controle');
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
  soltarModificadoras(); $('teclado').blur();
  mostrar('lista'); atualizar();
}

// Aproximar e mover: a cobertura recebe os gestos; fora desse modo, o toque é o do mouse.
let zoom = 1, px = 0, py = 0, movendo = false;
const palco = $('palco'), cobertura = $('cobertura');

function aplicar() {
  const w = palco.clientWidth, h = palco.clientHeight, t = $('tela-remota');
  px = Math.min(0, Math.max(w - w * zoom, px)); py = Math.min(0, Math.max(h - h * zoom, py));
  t.style.width = zoom * 100 + '%'; t.style.height = zoom * 100 + '%';
  t.style.transform = `translate(${px}px, ${py}px)`;
}
new ResizeObserver(aplicar).observe(palco);

function definirModo(m) {
  movendo = m; cobertura.hidden = !m;
  $('modo').setAttribute('aria-pressed', m);
}
$('modo').onclick = () => { definirModo(!movendo); if (movendo && zoom === 1) ampliar(2.2, palco.clientWidth / 2, palco.clientHeight / 2); };
$('ajustar').onclick = () => { zoom = 1; px = py = 0; aplicar(); definirModo(false); };

function ampliar(novo, x, y) {
  novo = Math.min(6, Math.max(1, novo));
  px = x - (x - px) * novo / zoom; py = y - (y - py) * novo / zoom;
  zoom = novo; aplicar();
}
const dedos = new Map();
cobertura.addEventListener('pointerdown', (e) => { cobertura.setPointerCapture(e.pointerId); dedos.set(e.pointerId, [e.clientX, e.clientY]); });
for (const n of ['pointerup', 'pointercancel']) cobertura.addEventListener(n, (e) => dedos.delete(e.pointerId));
cobertura.addEventListener('pointermove', (e) => {
  const antes = dedos.get(e.pointerId);
  if (!antes) return;
  const agora = [e.clientX, e.clientY], r = palco.getBoundingClientRect();
  if (dedos.size === 1) { px += agora[0] - antes[0]; py += agora[1] - antes[1]; aplicar(); }
  else {
    const outro = [...dedos].find(([id]) => id !== e.pointerId)[1];
    const d = (a) => Math.hypot(a[0] - outro[0], a[1] - outro[1]);
    px += (agora[0] - antes[0]) / 2; py += (agora[1] - antes[1]) / 2;
    ampliar(zoom * d(agora) / Math.max(1, d(antes)), (agora[0] + outro[0]) / 2 - r.left, (agora[1] + outro[1]) / 2 - r.top);
  }
  dedos.set(e.pointerId, agora);
});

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
caixa.addEventListener('focus', () => { limparCaixa(); $('teclas').hidden = false; $('abrir-teclado').setAttribute('aria-pressed', 'true'); });
caixa.addEventListener('blur', () => { $('teclas').hidden = true; $('abrir-teclado').setAttribute('aria-pressed', 'false'); soltarModificadoras(); });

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

verificar();
