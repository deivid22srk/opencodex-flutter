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
| Histórico persistente + busca | ✅ | Histórico real do app-server (`CODEX_HOME` no rootfs); busca na Home por título/preview. |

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
| Anexo de imagens | 🟡 | `turn/start` aceita `input` multimodal no protocolo, mas o seletor/picker não está plugado na v0.1.0 (UI pronta: `onAttachImage` no composer). |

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
| Seletor/gerenciador de projetos/workspaces | 🟡 | Workspace único `/root/workspace` (igual ao original); múltiplos projetos ficam para v0.2 (o app-server é iniciado com um cwd). |
| Explorador de arquivos + visualizador | ✅ | Tela Arquivos: `fuzzyFileSearch` (runtime) ou listing local (compat/desktop) + visualizador com syntax highlight e números de linha. |
| Visualizador de diff (unificado/lado a lado) | ✅ | `DiffView` com parse próprio de unified diff, badges novo/apagado, +/- por hunk. |
| Aceitar/rejeitar por arquivo/trecho | 🟡 | No transporte compat, `apply_patch` pede aprovação por patch; no runtime, a aprovação é a do app-server (por ação, não por trecho). |
| Aplicação de patches (`apply`) | ✅ | Aplicador próprio de unified diff (parser + applyHunks) testado; usado no compat e exibido nos cards. |
| Integração Git | 🟡 | Sem binário git no rootfs-mínimo para a UI; `/review` cobre revisão de mudanças; device flow GitHub + `GITHUB_TOKEN` no env do runtime (login/repos em Settings). Undo local do agente fica para v0.2. |
| Terminal integrado | ✅ | Aba Terminal com comandos, stdout/stderr, exit code, duração, cópia. |
| Modo de revisão | ✅ | `/review` → `review/start`. |

## Configuração

| Recurso | Status | Como é feito |
|---|---|---|
| Tela de configurações (~ config.toml) | ✅ | Modelo, esforço, aprovação, sandbox, notificações, idioma, tema, acento, provedor externo, GitHub. |
| Import/export de config | 🟡 | Settings persistidos em JSON (SharedPreferences); export/import de arquivo na v0.2. |
| AGENTS.md | ✅ | `/init` gera; conteúdo injetado pelo app-server como instruções do projeto. |
| Provedores e modelos | ✅ | `model/list` nativo + provedor externo OpenAI-compat (`base_url`/`model`/chave via env `OPENCODEX_PROVIDER_KEY`, igual ao original). |
| Autenticação | ✅ | `account/login/start` (apiKey / chatgptDeviceCode com fallback browser), `account/read`, `account/logout`; chave em secure storage. |
| MCP | ✅/🟡 | UI de servidores HTTP (adicionar/listar/toggle/remover/verificar via `initialize`+`tools/list`+`tools/call`); stdio ❌ fora do rootfs; no runtime, MCP segue configurável via `config.toml`. |
| Contador de tokens e custo | 🟡 | `account/rateLimits/read` para uso percentual (ChatGPT); token usage por thread (`thread/tokenUsage/updated`) existe no schema mas não é repassado pelo cliente — pendência honesta (igual ao original). |
| `/compact` | ✅ | `thread/compact/start`. |
| Pesquisa na web | 🟡 | Toggle em Settings (ferramenta opcional quando o modelo/provedor suporta); não há método dedicado no 0.172. |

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
| Compartilhar/exportar conversa | 🟡 | Estrutura pronta (`share_plus` no pubspec); botão de export em v0.2. |
| Atalhos de teclado (tablet/desktop) | 🟡 | Composer com IME actions e Enter envia; atalhos globais (Ctrl+K etc.) na v0.2. |
| Estados vazio/erro/carregamento | ✅ | `EmptyState`, banners de erro com retry, spinners/skeleton na timeline. |
| Onboarding | ✅ | 3 passos (boas-vindas → setup do ambiente → chave) + instalação retomável. |

## Rodada de correções (feedback do usuário, 30/11/2026)

| Problema reportado | Status | Correção |
|---|---|---|
| Setup não mostrava progresso de download | ✅ | `_SetupPage` escuta `runtimeProvider` (fracao global ponderada por fase, "Etapa i/6 — label · MB / MB", % e log); tela Ambiente também. `RootfsInstaller.install` emite progresso monotônico com pesos (`0.40/0.06/0.24/0.20/0.02/0.08`). |
| Sem serviço foreground | ✅ | `RuntimeService.kt` (porta do original): notification channel `opencodex_runtime`, partial WakeLock 10 min, START_STICKY; MethodChannel `opencodex/runtime_service`; permissões `FOREGROUND_SERVICE` + `WAKE_LOCK`; iniciado na instalação e enquanto o runtime roda; parado ao encerrar. |
| "SHA-256 não confere" | ✅ | `Downloader` valida `Content-Range` no 206 (CDN respondendo do byte 0 reinicia do zero — bug exato corrigido no original), trata HTTP 416 (arquivo completo → verifica hash), checa leitura incompleta (`read != total` → remove parcial), apaga arquivo corrompido com mensagem com esperado/recebido. 5 testes de regressão (`test/downloader_test.dart`) simulando CDN mentirosa via servidor HTTP local. |
| Sem login ChatGPT | ✅ | Onboarding página 3: "Entrar com ChatGPT" → `account/login/start {type: chatgptDeviceCode}` com fallback browser (`{type: chatgpt, useHostedLoginSuccessPage, appBrand}`); card de device code (código + URL + copiar + abrir navegador + cancelar); auto-avança no `account/login/completed`; Ajustes → Conta (conta via `account/read` + logout com confirmação). |
| Integração completa com o app-server | ✅ | Painel "Recursos do Codex" (5 abas: Modelos via `model/list`, Segurança via `config/read`+`config/batchWrite` com avisos de risco proot, Conversas com renomear/bifurcar/arquivar/apagar, Arquivos via `fuzzyFileSearch` inserindo `@menção` no composer, Status com limites via `account/rateLimits/read`); `config/batchWrite` corrigido para o schema real (`edits[{keyPath,value,mergeStrategy}]` + `reloadUserConfig`); `thread/start` aceita `model`/`approvalPolicy`/`sandbox`; notificações de fim de turno e aprovação (`FeatureNotifications.kt` port); importar `codex .tar.gz` do dispositivo; "Reparar ambiente" (code-mode host); runtime não instala silenciosamente ao ligar (erro claro no lugar). |
