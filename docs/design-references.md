# Referências visuais — inventário e decisões de design

Fonte: `ocal.zip` (Release `Image` do repo original), extraído em
`references/extracted/`. **Nenhum asset, logo ou marca foi copiado** — as
imagens serviram de referência de layout, densidade e clima visual.

## 1. Inventário das imagens

| Arquivo | Dimensões | O que mostra | Leitura de design |
|---|---|---|---|
| `01-painel-e-tarefas-openai.webp` | 3840×2160 | Painel de threads/automations em tema claro com acentos azuis | Sidebar com seções + lista agrupada; densidade baixa; ações no topo |
| `02-nova-thread-dark-verdent.png` | 1200×675 | Codex Desktop dark: sidebar escura, canvas vazio, composer flutuante | bg ≈ `#212121`, sidebar ≈ `#181818`; estado vazio centralizado ("Let's build"); composer arredondado com `+` e botão circular de enviar |
| `03-nova-thread-light-flavio.webp` | 2000×1338 | Variante clara | bg branco, texto quase-preto, chips de contexto no composer |
| `04-seletor-de-projeto-flavio.webp` | 2000×1338 | Seletor de projetos (popover) | Lista com ícones de pasta, item selecionado com check, "New project" |
| `05-thread-ativa-openai.jpg` | 2289×1638 | Thread ativa: mensagens, inline code, lista de outputs | Burble do usuário à direita; texto do agente largo; links/chips mono; composer "Ask for follow-up changes" com modelo+voz |
| `06-thread-com-browser-ars.jpg` | 3839×2160 | Thread com painel de browser | 3 painéis: sidebar · conversa · ferramenta |
| `Screenshot_20261130-122046.png` etc. | 1080×2400 | Prints mobile do app original | bg ≈ `#161616`, cards ≈ `#222222` — densidade mobile |
| `anthropic-...claude-code-desktop...png` | 1056×546 | Claude Code Desktop | bg ≈ `#272725` com dot-grid sutil; acento terracota; composer central largo com dois selects; cards de sugestão abaixo |
| `images (5).jpeg` | 696×441 | Paleta quente | creme `#E3DACB` sobre carvão `#262624` |

## 2. Paleta extraída (dominantes)

- Escuro: `#212121`, `#181818`, `#161616`, `#222222` (Codex/Claude dark)
- Claro: `#FFFFFF`, `#F7F7F5`, cinza claro `#D9D9D9`
- Acento terracota (Claude): ≈ `#D97757` / tons de barro
- Creme quente: `#E3DACB`

## 3. Decisões aplicadas (identidade própria)

A mistura "Codex Desktop × Claude Code Desktop" virou o sistema de tokens em
`lib/design_system/`:

- **Modo Escuro (padrão) "carvão quente"**: bg `#171412`, superfícies
  `#1E1B18 → #2C2824`, bordas quentes `#2E2925`, texto `#EFE9E3` (nada de
  cinza frio: tudo com temperatura quente).
- **Modo Claro "papel"**: bg `#F7F4EF` (creme), superfícies `#FEFCFA`, texto
  `#221F1B`, acento mais escuro para contraste AA.
- **AMOLED**: preto puro `#000000` + superfícies `#0B0A09`.
- **Acento "Ember"** `#E07856` (default) + 6 alternativas (Terracota,
  Verdigris, Indigo, Rose, Amber, Moss) — configurável em Settings.
- **Tipografia**: Inter (UI, escala própria com tracking negativo em títulos)
  + JetBrains Mono (código, diffs, terminal, chips de path).
- **Composer flutuante** com raio 24, sombra suave, `+`, chips de modelo e
  botão circular de enviar — leitura direta das referências 02/05.
- **Estado vazio centralizado** com dot-grid sutil (`DotGridBackground`) e
  headline grande ("O que vamos construir?") — referência 02/04.
- **Cards de ação** (comando/patch) com header + corpo mono — referência 05.
- **Motion**: 140/220/380 ms com `easeOutCubic`; cursor de streaming piscando
  (fade), transições de sheet com curva enfatizada.
- **Acessibilidade**: alvos ≥ 44–48 dp, contraste AA nas três paletas,
  `Semantics` via Material, suporte a escala de fonte do sistema.
