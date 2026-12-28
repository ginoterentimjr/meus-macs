# Meus Macs

Painel para ver e controlar todos os meus Macs (MacBook Air, MacBook Pro e iMac) a partir de qualquer um deles, em casa ou fora.

![Ícone](Resources/AppIcon.png)

## Como funciona

```
 ┌─────────────── Mac onde estou ───────────────┐
 │  Meus Macs (painel)                          │
 │   • acha os outros Macs na rede (Bonjour)    │
 │   • mostra a miniatura da tela de cada um    │
 │   • "Controlar" abre o Compartilhamento      │
 │     de Tela do macOS                         │
 └───────────────┬──────────────────────────────┘
                 │ rede de casa  ou  Tailscale (de qualquer lugar)
     ┌───────────┴───────────┬───────────────────────┐
 MacBook Air            MacBook Pro                iMac
 MeusMacsAgent          MeusMacsAgent              MeusMacsAgent
 + Compartilhamento     + Compartilhamento         + Compartilhamento
   de Tela ligado         de Tela ligado             de Tela ligado
```

- **MeusMacsAgent**: roda em segundo plano em cada Mac (fica em `~/Library/Application Support/MeusMacs`, sem ícone em Aplicativos). Diz ao painel o nome, o modelo, a bateria, se a tela está bloqueada e há quanto tempo o Mac está parado, e manda uma miniatura da tela. Só responde a quem tem o token.
- **Meus Macs**: o painel. Mostra os Macs em cartões, com a tela ao vivo. Um clique em **Controlar** (ou dois cliques na miniatura) abre o controle completo pelo Compartilhamento de Tela do próprio macOS, que é rápido, criptografado e tem modo de alto desempenho nos Macs com Apple Silicon. Fica também na barra de menus, com atalho para cada Mac.
- **Fora de casa**: o Tailscale liga os Macs numa rede privada sem abrir porta no roteador. O painel pergunta ao próprio Tailscale quais Macs da sua rede estão ligados e os encontra sozinho, mesmo que nunca tenham estado na mesma rede local.

## Instalação

Precisa de macOS 14 ou mais novo e das Ferramentas de Linha de Comando (`xcode-select --install`, se ainda não tiver).

### 1. No Mac principal (de onde vou controlar)

```bash
git clone https://github.com/ginoterentimjr/meus-macs.git
cd meus-macs
./scripts/instalar.sh
```

No fim, o script mostra um **token**. Guarde: ele vai nos outros Macs.

### 2. Em cada um dos outros Macs

```bash
git clone https://github.com/ginoterentimjr/meus-macs.git
cd meus-macs
./scripts/instalar.sh --so-agente --token O_TOKEN_DO_PASSO_1
```

Se quiser controlar a partir de qualquer um deles, instale sem `--so-agente` (agente + painel), sempre com o mesmo token.

### 3. Em todos os Macs, uma vez

1. **Compartilhamento de Tela ligado**: Ajustes do Sistema › Geral › Compartilhamento › Compartilhamento de Tela. O script abre essa tela se estiver desligado.
2. **Gravação de Tela para o MeusMacsAgent**: o macOS pede na primeira vez. Libere em Ajustes do Sistema › Privacidade e Segurança › Gravação de Tela e Áudio do Sistema. O agente se reinicia sozinho.
3. **Rede Local**: se o macOS perguntar se o MeusMacsAgent (ou o Meus Macs) pode acessar a rede local, permita.
4. **Tailscale** (para acessar fora de casa): instale em [tailscale.com](https://tailscale.com/download/mac) e entre com a mesma conta em todos os Macs.
5. **Acordar pela rede** (opcional): em Ajustes do Sistema › Bateria (ou Energia) › Opções, ligue "Despertar para acesso à rede", para o Mac não sumir do painel quando dorme.

## Uso

- Cartão verde **Ligado**: dá para controlar. **Bloqueado**: o Mac está ligado com a tela bloqueada; ao controlar, o macOS pede a senha do usuário daquele Mac.
- Cartão cinza: desligado, dormindo ou fora de alcance. Fica a última imagem e quando foi visto.
- Para manter a conexão e voltar depois, **minimize** a janela do Mac (botão amarelo ou ⌘M); o botão vermelho encerra a conexão. Ao encerrar, a lista "Todas as Conexões" é recolhida e o painel volta para a frente.
- Cartão verde **Janela aberta**: já existe uma janela do Compartilhamento de Tela para esse Mac (mesmo minimizada). **Trazer de volta** (ou dois cliques na miniatura) a traz para a frente, sem conectar de novo. Pede uma vez a permissão de **Acessibilidade** para o Meus Macs (Ajustes do Sistema › Privacidade e Segurança › Acessibilidade); sem ela, tudo funciona como antes.
- Várias janelas ao mesmo tempo: botão direito no ícone do Meus Macs no Dock (ou o menu na barra) lista as janelas abertas e os outros Macs.
- Botão direito no cartão: copiar endereço, reiniciar o agente, tentar conectar mesmo assim, esquecer o Mac.
- **Ajustes** (⌘,): token, endereços extras (nomes do Tailscale, ex.: `imac`), intervalo de atualização e miniaturas.

## Acesso pelo celular

No Mac que fica ligado por mais tempo, clique no ícone de celular do painel, depois em **Ativar o acesso** e em **Conectar celular**. No celular, aponte a câmera para o QR Code e solicite o acesso; no Mac, confira o número e clique em **Autorizar**. Nada é instalado no celular além do próprio Meus Macs (Adicionar à tela inicial).

- O painel do celular (`Resources/web`) é servido pelo agente na porta 47801, que só atende no próprio Mac; o Tailscale Funnel a publica em `https://nome-do-mac.ts.net`. O servidor dos Macs (47800) nunca é publicado.
- Cada aparelho tem chave própria e só entra depois de autorizado. O código de cadastro vale 10 minutos, uma única vez, e é anulado após 5 erros. Remover um aparelho encerra o acesso na hora. O cadastro fica em `~/Library/Application Support/MeusMacs/celulares.json`, sem as chaves.
- O controle usa o Compartilhamento de Tela do macOS, com o usuário e a senha do Mac.
- Gestos no controle: um dedo desliza o cursor e o toque clica (modo Trackpad, o padrão), ou o clique acontece onde o dedo toca (modo Toque). Dois dedos rolam, a pinça aproxima, o toque com dois dedos é o clique secundário e tocar, segurar e deslizar arrasta. O botão **?** mostra o guia.
- Uma só versão para todos os aparelhos: no iPhone, inclusive o iPhone Duo, a página se reorganiza pelo espaço disponível. Deitado, os botões vão para a lateral; no Duo aberto e em pé, o Mac fica na metade de cima e o trackpad e as teclas na de baixo. No Duo, adicione à Tela de Início só depois desta versão: o iOS lê a barra de estado nesse momento.
- `Resources/web/novnc.js` é o [noVNC](https://github.com/novnc/noVNC) 1.7.0 (MPL-2.0), gerado com `esbuild core/rfb.js --bundle --minify --format=esm --target=es2022`, sem a linha `supportsWebCodecsH264Decode = await …` de `core/util/browser.js`: em alguns celulares esse teste nunca termina e o controle fica em "Conectando".

## Atualizar

O painel se atualiza sozinho: confere o GitHub ao abrir e a cada 30 minutos, e abre sozinho ao iniciar a sessão. **Ajustes › Atualizar todos os Macs** (ou o menu na barra) pede a mesma atualização aos outros Macs ligados.

À mão, em cada Mac:

```bash
cd meus-macs && git pull && ./scripts/instalar.sh --so-agente     # ou sem --so-agente no Mac principal
```

O token é mantido. Cada Mac assina o Meus Macs com um certificado próprio e fixo, criado na primeira instalação (`scripts/assinatura.sh`, num chaveiro só do app em `~/Library/Application Support/MeusMacs`). Com a assinatura sempre igual, a permissão de Gravação de Tela sobrevive às atualizações; o agente só é trocado quando o código dele muda.

## Segurança

- O agente só entrega informações e miniaturas a quem apresenta o token (comparação em tempo constante, com espera após token errado).
- O controle de verdade passa pelo Compartilhamento de Tela da Apple, que pede o usuário e a senha do Mac de destino.
- Pelo Tailscale, todo o tráfego é criptografado. Na rede de casa, as miniaturas trafegam sem criptografia; numa rede em que não confio, prefiro instalar o agente com `--so-tailscale`, que recusa tudo o que não vem pelo Tailscale.
- O token fica em `~/Library/Application Support/MeusMacs/agent.json`, legível só pelo meu usuário.

## Problemas comuns

| Sintoma | O que fazer |
|---|---|
| Mac não aparece em casa | Ver se o agente está rodando: `launchctl print gui/$(id -u)/com.ginoterentim.meusmacs.agent`. Ver o registro: `tail -f ~/Library/Logs/MeusMacsAgent.log`. Conferir a permissão de Rede Local. |
| "recusou o token" | Os Macs estão com tokens diferentes. Reinstale o agente com `--token` igual ao do painel. |
| Cartão sem miniatura, com cadeado | Falta a Gravação de Tela para o MeusMacsAgent naquele Mac. |
| Aviso "Compartilhamento de Tela desligado" | Ligar em Ajustes do Sistema › Geral › Compartilhamento. |
| Fora de casa, nada aparece | Tailscale ligado nos dois Macs? O Mac precisa ter sido visto em casa uma vez, ou estar cadastrado em Ajustes pelo nome do Tailscale. |

## Desinstalar

```bash
./scripts/desinstalar.sh          # remove apps e agente
./scripts/desinstalar.sh --tudo   # também apaga token e ajustes
```

## Estrutura

```
Sources/MeusMacsCore     modelo compartilhado (status, configuração)
Sources/MeusMacsAgent    agente: servidor HTTP + Bonjour, captura da tela (ScreenCaptureKit), bateria, rede
Sources/MeusMacs         painel em SwiftUI: descoberta, cartões, menu na barra, ajustes
scripts/                 compilar, instalar e desinstalar
```

API do agente (porta 47800): `GET /ping`, `GET /status`, `GET /screen.jpg?w=720`, `POST /restart`, `POST /update`; todas, menos `/ping`, com `Authorization: Bearer <token>`.
