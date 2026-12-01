# Rodada 03

## Criador

**Problemas corrigidos (IDs):** CR-10, CR-11, CR-13, CR-14, CR-15 (todos da crítica R2) + OC-031, OC-032 (parcial→painel amigável), OC-040 (parcial→validação de API key), OC-043/CR-12 (painel 100% l10n), OC-054 (chevron), OC-036 (parcial: `_ContextTabsRow` extraída).

**Detalhes:**
- **CR-10** — `after-composer-320.png` e `after-feature-panel-411.png` copiados para `docs/ui-ux/screens/` (12 after-* no total).
- **CR-11** — `FakeRuntimeController.start()` falha rápido e atualiza o estado para `RuntimeError` → a captura feature-panel-411 agora mostra o **estado de erro real** (ícone + mensagem + "Tentar novamente"), não mais spinner puro.
- **CR-13** — parâmetro morto `allowOverflow` removido do harness; guard estrito é incondicional ("Strict layout guard: ANY remaining exception fails the capture").
- **CR-14** — `ocAppVersion` único em `oc_dimens.dart`, usado no footer do shell e no Settings ("v0.1.0" e "v0.1.0 · UI em Flutter" eliminados).
- **CR-15** — tabela `how-to-verify.md` com os nomes canônicos dos 12 goldens.
- **OC-031** — `configBatchWrite` com falha não é mais silencioso: snackbar (`s.configWriteFailed`) + log.
- **OC-032** — `model/list · config/read: $e` cru → `s.panelLoadError` amigável; detalhe cru vai para `Logger().d`.
- **OC-043/CR-12** — feature panel migrado para `AppStrings`: abas (Modelos/Segurança/Conversas/Arquivos/Status), subtítulo, Fechar, Tentar novamente, estados vazios, ações de thread (renomear/bifurcar/arquivar/apagar), `Runtime indisponível` → `s.panelUnavailable`. Strings de `StateError` capturadas antes de async gaps via `_strings` (`didChangeDependencies`) — zero `use_build_context_synchronously`.
- **OC-040** — API key vazia: botão desabilitado + hint `s.apiKeyEmpty` (contador do composer e fallback de URL ficam para R4, declarado).
- **OC-054** — saída de comando com chevron + "Ver saída/Recolher" (`Semantics(toggled:)`).
- **OC-036 (parcial)** — `_ContextTabsRow` extraída do build do chat.

**Como foi verificado:** `flutter analyze` → **No issues found** · `flutter test` → **141 passando** · 12 goldens estritos regenerados · CI **verde** (run 46673619095 @ cc029df).

**Pendências conhecidas (R4, todas Médias/Baixas):** contador do composer, fallback de URL do onboarding, OC-036 split total do chat build, virtualização total do diff, varredura fina OC-043/OC-046/047/048, OC-054 refinamentos.

## Crítico

*(a preencher pelo subagente CRÍTICO)*
