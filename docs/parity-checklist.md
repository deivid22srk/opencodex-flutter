# Matriz de paridade com o Codex CLI — OpenCodex Flutter

Data: 30/11/2026. Binário de referência: `codex app-server` `rust-v0.172.0`
(o mesmo fixado no app original). Fonte de verdade: código do repositório de
origem (`codex/`, `features/`, `docs/PARITY.md`) + schema do binário.

Legenda: ✅ implementado · 🟡 parcial (justificado) · ❌ não aplicável (justificado)

## Conversa e agente

| Recurso | Status | Como é feito |
|---|---|---|
| Chat interativo com streaming | ✅ | `turn/start` + `item/agentMessage/delta` → `MessageBubble` com cursor animado. |
| Raciocínio recolhível | ✅ | Itens de tipo desconhecido/reasoning viram `ReasoningBlock` recolhível; em compat, deltas de `reasoning_content`. |
| Linha do tempo de ações | ✅ | Timeline com `CommandCard`, `FileChangeCard`, notices. |
| Exec não interativa (tarefa única) | ✅ | `runOnce()` via transporte OpenAI-compat com tools de host (shell/patch). |
| Resume / listar / renomear / fork / apagar | ✅ | `thread/resume`, `thread/list`, `thread/name/set`, `thread/fork`, `thread/delete` + ações na Home (long-press). |
| Interromper turno | ✅ | `turn/interrupt` (com turnId capturado da resposta, como no original). |
| Mensagens em fila enquanto o agente trabalha | ✅ | `turn/steer` com `expectedTurnId`; fallback: fila drenada no fim do turno. |
| Histórico persistente + busca | ✅ | Histórico real do app-server (`CODEX_HOME` no rootfs); filtro local por título/preview + busca full-text `thread/search` (com snippet) na Home. |
| Arquivar / desarquivar conversa | ✅ | `thread/archive` / `thread/unarchive` (ação na Home + `/archive` no chat); lista de arquivadas no botão de arquivo da Home. |
| Contador de tokens por conversa | ✅ | Notificação `thread/tokenUsage/updated` vira `TokenUsageEvent`; chip "N tok" no composer e detalhes em `/status` (total + janela de contexto). |

## Slash commands e atalhos

| Recurso | Status | Como é feito |
|---|---|---|
| Paleta `/` no composer | ✅ | Hint de comandos filtrável: `/new /model /approvals /diff /review /init /compact /status /fork /clear /theme /env /mcp /help /quit /resume`. |
| `/model` | ✅ | `model/list` + `ModelPickerSheet` com esforços suportados; persiste via `config/batchWrite`. |
| `/approvals` | ✅ | `config/read` + `config/batchWrite` (`approval_policy`, `sandbox_mode`) com avisos de risco. |
| `/init` | ✅ | `fs/writeFile` gerando `AGENTS.md` no workspace (mesmo método do original). |
| `/compact` | ✅ | `thread/compact/start`. |
| `/diff` | ✅ | Diff compilado dos itens `fileChange` do histórico/turno (unificado ou lado a lado). |
| `/status` | ✅ | `config/read` + `account/rateLimits/read` (com "Requer login ChatGPT" quando API key). |
| `/review` | ✅ | `review/start` com `target: uncommittedChanges`. |
| `/mcp` `/env` `/theme` `/help` `/quit` `/clear` | ✅ | Navegação + encerrar runtime + limpar view local. |
| Menção `@` de arquivos | ✅ | `fuzzyFileSearch` com `roots=["/root/workspace"]`; inserção no composer. |
| Anexo de imagens | ✅ | Botão + no composer → `file_picker` → cópia para `/root/workspace/.oc-attachments/` → item `localImage` no `turn/start`/`turn/steer`; chip de prévia no composer e no balão do usuário. |

## Segurança e aprovações

| Recurso | Status | Como é feito |
|---|---|---|
| Modos de aprovação | ✅ | `on-request` (Sugerir) / `never` (Totalmente automático) — os nomes reais do schema 0.172 (`untrusted` não é suportado). |
| Modos de sandbox | ✅/🟡 | UI expõe `read-only`, `workspace-write`, `danger-full-access`; sob proot **nenhum** cria isolamento real (aviso na UI) — decisão D5/D8 do original. |
| Sheet de aprovação | ✅ | Bottom sheet com comando/diff, `accept` / `acceptForSession` / `decline` / `cancel` (mapeado para os wire decisions `approved`/`approved_for_session`/`denied`). |
| Política de rede | 🟡 | Não há controle fino de rede por execução; isolamento por sandbox Android + rootfs. |

## Código e arquivos

| Recurso | Status | Como é feito |
|---|---|---|
| Seletor/gerenciador de projetos/workspaces | ✅/🟡 | Workspace raiz `/root/workspace` + subprojetos: seletor na Home lista `fs/readDirectory`, cria `fs/createDirectory` e passa o `cwd` do projeto ao `thread/start`. Troca vale para a próxima conversa. |
| Explorador de arquivos + visualizador | ✅ | Tela Arquivos: `fuzzyFileSearch` (runtime) ou listing local (compat/desktop) + visualizador com syntax highlight e números de linha. |
| Visualizador de diff (unificado/lado a lado) | ✅ | `DiffView` com parse próprio de unified diff, badges novo/apagado, +/- por hunk. |
| Aceitar/rejeitar por arquivo/trecho | 🟡 | No transporte compat, `apply_patch` pede aprovação por patch; no runtime, a aprovação é a do app-server (por ação, não por trecho). |
| Aplicação de patches (`apply`) | ✅ | Aplicador próprio de unified diff (parser + applyHunks) testado; usado no compat e exibido nos cards. |
| Integração Git | 🟡 | Git é instalado no primeiro arranque do runtime com token configurado; `GITHUB_TOKEN` fica no ambiente filho e autentica remotos HTTPS de `github.com`. O token deve ser cadastrado em Settings > GitHub e o runtime reiniciado após alterações. |
| Terminal integrado | ✅ | Aba Terminal com comandos, stdout/stderr, exit code, duração, cópia. |
| Modo de revisão | ✅ | `/review` → `review/start`. Seletor de alvo (paridade CLI): alterações não commitadas, branch base, commit (SHA) ou instruções personalizadas via `ReviewTarget`. |

## Configuração

| Recurso | Status | Como é feito |
|---|---|---|
| Tela de configurações (~ config.toml) | ✅ | Modelo, esforço, aprovação, sandbox, notificações, idioma, tema, acento, provedor externo, GitHub. `config/read` é puxado ao abrir a Home e sincroniza modelo/esforço/aprovação/sandbox; `thread/start` já recebe esses valores. |
| Import/export de config | ✅ | Avançado → Exportar (TOML editável/copiável) e Importar (.toml): `AppSettingsToml` renderiza/parseia model/model_reasoning_effort/approval_policy/sandbox_mode/web_search/model_providers sem segredos. |
| AGENTS.md | ✅ | `/init` gera; conteúdo injetado pelo app-server como instruções do projeto. |
| Provedores e modelos | ✅ | `model/list` nativo + provedor externo OpenAI-compat (`base_url`/`model`/chave via env `OPENCODEX_PROVIDER_KEY`, igual ao original). |
| Autenticação | ✅ | `account/login/start` (apiKey / chatgptDeviceCode com fallback browser), `account/read`, `account/logout`; chave em secure storage. |
| MCP | ✅/🟡 | UI de servidores HTTP (adicionar/listar/toggle/remover/verificar via `initialize`+`tools/list`+`tools/call`); stdio ❌ fora do rootfs; no runtime, MCP segue configurável via `config.toml`. |
| Contador de tokens e custo | ✅/🟡 | `account/rateLimits/read` para uso percentual (ChatGPT); uso de tokens por thread via `thread/tokenUsage/updated` → chip no composer + `/status`. Custo monetário ainda não é reportado pelo 0.172. |
| `/compact` | ✅ | `thread/compact/start`. |
| Pesquisa na web | 🟡 | Toggle em Settings (ferramenta opcional quando o modelo/provedor suporta); não há método dedicado no 0.172. |
| Features experimentais | ✅ | Tela `/features` (`experimentalFeature/list` + `enablement/set`) com descrição/estágio e toggle por feature — paridade com `codex features list`/`--enable`/`--disable`. |

## Ambiente virtual (da branch)

| Recurso | Status | Como é feito |
|---|---|---|
| Criar/selecionar/gerenciar ambientes | ✅ | Tela Ambiente: instalador em 6 passos (rootfs, proot, codex, code-mode-host, resolv.conf, config.toml), status ligado/desligado, pacotes com versões, logs (stderr). |
| Ambientes de execução isolados (venv-like) | ✅/🟡 | `ExecEnvManager`: diretórios isolados por projeto + venv Python real quando `python3` existe (desktop); no Android, o isolamento é o rootfs/proot. |
| Sandbox de apps Android (vm_* da branch) | ❌ | Requer `AccessibilityService`, `MediaProjection`, permissões e serviços nativos Kotlin — fora do escopo Flutter desta versão; arquitetura registrada em docs/audit.md. |

## Qualidade de vida

| Recurso | Status | Como é feito |
|---|---|---|
| Notificações de fim de turno | ✅/🟡 | Toggle + `flutter_local_notifications` (POST_NOTIFICATIONS); sem foreground service — tarefas em segundo plano podem ser mortas pelo sistema. |
| Compartilhar/exportar conversa | ✅ | Botão no AppBar do chat → `exportConversationMarkdown` (transcrição Markdown de usuário/agente/raciocínio/comando/diff) → share sheet via `share_plus`. |
| Atalhos de teclado (tablet/desktop) | ✅ | Composer com `CallbackShortcuts`: Ctrl/Cmd+K foca, Ctrl/Cmd+Enter envia, Esc interrompe o turno. Tabela pura em `ComposerShortcut` (testada) + Enter envia pelo IME. |
| Estados vazio/erro/carregamento | ✅ | `EmptyState`, banners de erro com retry, spinners na timeline e `SkeletonThreadList` (shimmer) na Home enquanto o `thread/list` inicial carrega. |
| Acessibilidade (rótulos/semântica) | ✅/🟡 | Todos os `IconButton` têm `tooltip` (rótulo para leitor de tela); `CommandCard` e `DiffView` expõem `Semantics` com descrição. Alvos de toque ≥ 48dp na maioria dos controles; auditoria de contraste do tema claro fica no backlog. |
| Onboarding | ✅ | 3 passos (boas-vindas → setup do ambiente → chave) + instalação retomável. |

## Rodada de correções (feedback do usuário, 30/11/2026)

| Problema reportado | Status | Correção |
|---|---|---|
| Setup não mostrava progresso de download | ✅ | `_SetupPage` escuta `runtimeProvider` (fracao global ponderada por fase, "Etapa i/6 — label · MB / MB", % e log); tela Ambiente também. `RootfsInstaller.install` emite progresso monotônico com pesos (`0.40/0.06/0.24/0.20/0.02/0.08`). |
| Sem serviço foreground | ✅ | `RuntimeService.kt` (porta do original): notification channel `opencodex_runtime`, partial WakeLock 10 min, START_STICKY; MethodChannel `opencodex/runtime_service`; permissões `FOREGROUND_SERVICE` + `WAKE_LOCK`; iniciado na instalação e enquanto o runtime roda; parado ao encerrar. |
| "SHA-256 não confere" | ✅ | `Downloader` valida `Content-Range` no 206 (CDN respondendo do byte 0 reinicia do zero — bug exato corrigido no original), trata HTTP 416 (arquivo completo → verifica hash), checa leitura incompleta (`read != total` → remove parcial), apaga arquivo corrompido com mensagem com esperado/recebido. 5 testes de regressão (`test/downloader_test.dart`) simulando CDN mentirosa via servidor HTTP local. |
| Sem login ChatGPT | ✅ | Onboarding página 3: "Entrar com ChatGPT" → `account/login/start {type: chatgptDeviceCode}` com fallback browser (`{type: chatgpt, useHostedLoginSuccessPage, appBrand}`); card de device code (código + URL + copiar + abrir navegador + cancelar); auto-avança no `account/login/completed`; Ajustes → Conta (conta via `account/read` + logout com confirmação). |
| Integração completa com o app-server | ✅ | Painel "Recursos do Codex" (5 abas: Modelos via `model/list`, Segurança via `config/read`+`config/batchWrite` com avisos de risco proot, Conversas com renomear/bifurcar/arquivar/apagar, Arquivos via `fuzzyFileSearch` inserindo `@menção` no composer, Status com limites via `account/rateLimits/read`); `config/batchWrite` corrigido para o schema real (`edits[{keyPath,value,mergeStrategy}]` + `reloadUserConfig`); `thread/start` aceita `model`/`approvalPolicy`/`sandbox`; notificações de fim de turno e aprovação (`FeatureNotifications.kt` port); importar `codex .tar.gz` do dispositivo; "Reparar ambiente" (code-mode host); runtime não instala silenciosamente ao ligar (erro claro no lugar). |

## Rodada de correções 2 (feedback do usuário, 30/11/2026 — build 0.1.3+4)

| Problema reportado | Causa raiz | Correção |
|---|---|---|
| "Login falhou: Bad state: runtime exited" | `PROOT_TMP_DIR` apontava para `files/runtime/proot-tmp`, que **nunca era criado** (o app original Kotlin faz `mkdirs()` antes de cada start). Sem o diretório, o proot ignora a variável, testa `/data/local/tmp` e o SELinux nega o probe (`tests`) → proot morre no arranque e o `initialize` falha. | `ProotTransport.start()` cria `proot-tmp` antes do spawn (e `RootfsInstaller.install` também). |
| Falha opaca "runtime exited" sem diagnóstico | `CodexClient.reset()` completava chamadas pendentes com mensagem fixa. | `ProotTransport` guarda a cauda do stderr (~1200 chars) e expõe `exitSummary` (código + stderr); `reset()` inclui o resumo e a tela Ambiente mostra a causa real + botão "Reinstalar". |
| "Quando baixa tudo aparece para instalar novamente" | `_SetupPage` do onboarding não tinha estado de sucesso: após a instalação concluída voltava a exibir o botão "Instalar ambiente". | Estado `RuntimeReady`/`RuntimeRunning` mostra "Ambiente instalado ✓" com dica de prosseguir para o login. |
| Cadeia de certificados vazia no rootfs (quebraria login/chat/apt/git mesmo com o proot rodando) | `extractFileToDisk(allowAbsoluteSymlinks: false)` descartava silenciosamente as ~190 ligações absolutas do rootfs (`/etc/ssl/certs/*.pem → /usr/share/ca-certificates/...`, `usr/lib/ssl/certs → /etc/ssl/certs`, `/var/run → /run`, alternatives). O TarExtractor.kt original preserva todas. | Extração com `allowAbsoluteSymlinks: true` (digest do arquivo é verificado antes) + `healDroppedSymlinks()` idempotente no arranque/instalação que recria as ligações (certs gerados a partir da store mozilla) **sem re-download** para instalações antigas. |
| `usr/bin/perl` vazio | package:archive grava hardlinks (typeflag '1') como arquivos de 0 bytes; rootfs-v1 tem 2 (`perl`, `perlbug`). | `_repairHardlinks()` copia os alvos reais; roda no heal e após extração nova. |
| Hashes revalidados | — | rootfs `ec7140bc…`, proot sidecar `61afea35…`, codex `0b99526c…` e code-mode-host `b6637eba…` conferidos contra os assets reais em 30/11/2026. |
