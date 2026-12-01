/// App strings (pt-BR and en) — hand-rolled l10n: zero codegen, compile-time
/// safety, testable. Material widget localization still uses
/// flutter_localizations + intl.
library;

import 'package:material_ui/material_ui.dart';

class AppStrings {
  const AppStrings._(this._m);
  final Map<String, String> _m;

  static const AppStrings pt = AppStrings._(_pt);
  static const AppStrings en = AppStrings._(_en);

  static AppStrings of(Locale? locale) {
    if (locale?.languageCode == 'en') return AppStrings.en;
    return AppStrings.pt; // pt-BR is the primary locale
  }

  String get(String key) => _m[key] ?? _en[key] ?? key;

  // Generic
  String get appName => get('appName');
  String get cancel => get('cancel');
  String get confirm => get('confirm');
  String get delete => get('delete');
  String get rename => get('rename');
  String get fork => get('fork');
  String get archive => get('archive');
  String get unarchive => get('unarchive');
  String get archivedThreads => get('archivedThreads');
  String get noArchivedThreads => get('noArchivedThreads');
  String get exportConfig => get('exportConfig');
  String get importConfig => get('importConfig');
  String get shareConversation => get('shareConversation');
  String get save => get('save');
  String get close => get('close');
  String get retry => get('retry');
  String get error => get('error');
  String get loading => get('loading');
  String get send => get('send');
  String get stop => get('stop');
  String get search => get('search');

  // Home
  String get homeTitle => get('homeTitle');
  String get newThread => get('newThread');
  String get recentThreads => get('recentThreads');
  String get emptyThreadsTitle => get('emptyThreadsTitle');
  String get emptyThreadsBody => get('emptyThreadsBody');
  String get oneShotTask => get('oneShotTask');

  // Onboarding
  String get onboardWelcomeTitle => get('onboardWelcomeTitle');
  String get onboardWelcomeBody => get('onboardWelcomeBody');
  String get onboardSetup => get('onboardSetup');
  String get onboardSetupBody => get('onboardSetupBody');
  String get onboardSetupDone => get('onboardSetupDone');
  String get onboardSetupDoneBody => get('onboardSetupDoneBody');
  String get onboardSetupRunningBody => get('onboardSetupRunningBody');
  String get onboardKeyTitle => get('onboardKeyTitle');
  String get onboardKeyBody => get('onboardKeyBody');
  String get apiKeyHint => get('apiKeyHint');
  String get start => get('start');
  String get skip => get('skip');

  // Chat
  String get composerHint => get('composerHint');
  String get queuedMessage => get('queuedMessage');
  String get turnWorking => get('turnWorking');
  String get interrupt => get('interrupt');
  String get thinking => get('thinking');
  String get reasoning => get('reasoning');
  String get command => get('command');
  String get fileChange => get('fileChange');
  String get output => get('output');
  String get exitCode => get('exitCode');
  String get approvals => get('approvals');
  String get approve => get('approve');
  String get approveAlways => get('approveAlways');
  String get decline => get('decline');
  String get diff => get('diff');
  String get review => get('review');
  String get compact => get('compact');
  String get status => get('status');
  String get files => get('files');
  String get terminal => get('terminal');
  String get runtime => get('runtime');
  String get mcp => get('mcp');
  String get settings => get('settings');

  // UI/UX overhaul additions (round 1)
  String get moreOptions => get('moreOptions');
  String get workspaceTooltip => get('workspaceTooltip');
  String get deleteThreadTitle => get('deleteThreadTitle');
  String get deleteThreadBody => get('deleteThreadBody');
  String get remove => get('remove');
  String get uninstallConfirmTitle => get('uninstallConfirmTitle');
  String uninstallConfirmBody(String name) =>
      (get('uninstallConfirmBody')).replaceAll('%s', name);
  String get mcpIntro => get('mcpIntro');
  String get mcpLoadError => get('mcpLoadError');
  String get noMcpServers => get('noMcpServers');
  String get mcpAddHint => get('mcpAddHint');
  String get removeServer => get('removeServer');
  String removeServerBody(String name) =>
      (get('removeServerBody')).replaceAll('%s', name);
  String get probe => get('probe');
  String get runtimeNotInstalled => get('runtimeNotInstalled');
  String get reinstall => get('reinstall');
  String get reload => get('reload');
  String get filesLoadError => get('filesLoadError');
  String get workspaceEmpty => get('workspaceEmpty');
  String get modelLoadError => get('modelLoadError');
  String get featuresTitle => get('featuresTitle');
  String get customizeTitle => get('customizeTitle');
  String get customizeSubtitle => get('customizeSubtitle');
  String get reloadCatalog => get('reloadCatalog');
  String get skeletonLoading => get('skeletonLoading');
  String get semanticsCommand => get('semanticsCommand');
  String get semanticsDiffFiles => get('semanticsDiffFiles');
  String get panelTabModels => get('panelTabModels');
  String get panelTabSecurity => get('panelTabSecurity');
  String get panelTabThreads => get('panelTabThreads');
  String get panelTabFiles => get('panelTabFiles');
  String get panelTabStatus => get('panelTabStatus');
  String get panelSubtitle => get('panelSubtitle');
  String get panelUnavailable => get('panelUnavailable');
  String get panelLoadError => get('panelLoadError');
  String get noModels => get('noModels');
  String get noThreads => get('noThreads');
  String get configWriteFailed => get('configWriteFailed');
  String get showMore => get('showMore');
  String get threadForked => get('threadForked');
  String get deleteThreadQuestion => get('deleteThreadQuestion');
  String get sessionLabel => get('sessionLabel');
  String get approvalLabel => get('approvalLabel');
  String get sandboxLabel => get('sandboxLabel');
  String sandboxWarning(String mode) =>
      (get('sandboxWarning')).replaceAll('%s', mode);
  String get riskOff => get('riskOff');
  String get riskOffFull => get('riskOffFull');
  String get riskFull => get('riskFull');
  String get riskFullFull => get('riskFullFull');
  String get configDefault => get('configDefault');
  String get windowUsage => get('windowUsage');
  String get searchWorkspaceHint => get('searchWorkspaceHint');
  String get saveFailed => get('saveFailed');
  String get approvalOnRequestHint => get('approvalOnRequestHint');
  String get approvalNeverHint => get('approvalNeverHint');
  String get sandboxNoIsolation => get('sandboxNoIsolation');
  String panelDeleteThreadBody(String name) =>
      (get('panelDeleteThreadBody')).replaceAll('%s', '"$name"');
  String get showLess => get('showLess');
  String get apiKeyEmpty => get('apiKeyEmpty');
  String get noFilesFound => get('noFilesFound');
  String stepOf(int current, int total) =>
      (get('setupStepOf'))
          .replaceFirst('%d', '$current')
          .replaceFirst('%d', '$total');
  String get theme => get('theme');
  String get accentColor => get('accentColor');
  String get dark => get('dark');
  String get light => get('light');
  String get amoled => get('amoled');
  String get system => get('system');
  String get language => get('language');
  String get model => get('model');
  String get reasoningEffort => get('reasoningEffort');
  String get sandboxMode => get('sandboxMode');
  String get approvalPolicy => get('approvalPolicy');
  String get notifications => get('notifications');
  String get advanced => get('advanced');
  String get installRuntime => get('installRuntime');
  String get installing => get('installing');
  String get startRuntime => get('startRuntime');
  String get stopRuntime => get('stopRuntime');
  String get runtimeRunning => get('runtimeRunning');
  String get runtimeReady => get('runtimeReady');
  String get addServer => get('addServer');
  String get serverName => get('serverName');
  String get serverUrl => get('serverUrl');
  String get venv => get('venv');
  String get newEnv => get('newEnv');
  String get envActive => get('envActive');
  String get envIdle => get('envIdle');
  String get exportConversation => get('exportConversation');
  String get clearConversation => get('clearConversation');
  String get commandPalette => get('commandPalette');
  String get onboardingNext => get('onboardingNext');
  String get emptyChatTitle => get('emptyChatTitle');
  String get emptyChatBody => get('emptyChatBody');

  // Setup progress & login (feature parity with the original app)
  String get setupStepOf => get('setupStepOf');
  String get loginContinueChatgpt => get('loginContinueChatgpt');
  String get loginUseApiKey => get('loginUseApiKey');
  String get loginWaiting => get('loginWaiting');
  String get loginCopyCode => get('loginCopyCode');
  String get loginOpenBrowser =>
      get('loginBrowser'); // keep: key kept for stored prefs compat
  String get loginAutoAdvance => get('loginAutoAdvance');
  String get loginDone => get('loginDone');
  String get accountSection => get('accountSection');
  String get logout => get('logout');
  String get logoutConfirm => get('logoutConfirm');
  String get featurePanelTitle => get('featurePanelTitle');
  String get usageLimits => get('usageLimits');
  String get requiresChatgpt => get('requiresChatgpt');
  String get importCodex => get('importCodex');
  String get repairEnvironment => get('repairEnvironment');
  String get repairEnvironmentDone => get('repairEnvironmentDone');
  String get importCodexDone => get('importCodexDone');
  String get active => get('active');
  String get defaultModel => get('defaultModel');

  // X11 / Ambiente gráfico
  String get x11Title => get('x11Title');
  String get x11StartServer => get('x11StartServer');
  String get x11StopServer => get('x11StopServer');
  String get x11InstallPackages => get('x11InstallPackages');
  String get x11InstallingPackages => get('x11InstallingPackages');
  String get x11ServerRunning => get('x11ServerRunning');
  String get x11ServerStopped => get('x11ServerStopped');
  String get x11ServerStarting => get('x11ServerStarting');
  String get x11ServerFailed => get('x11ServerFailed');
  String get x11PackagesMissing => get('x11PackagesMissing');
  String get x11Connect => get('x11Connect');
  String get x11Disconnect => get('x11Disconnect');
  String get x11Connecting => get('x11Connecting');
  String get x11Connected => get('x11Connected');
  String get x11Disconnected => get('x11Disconnected');
  String get x11VncFailed => get('x11VncFailed');
  String get x11NoFrame => get('x11NoFrame');
  String get x11Mouse => get('x11Mouse');
  String get x11Left => get('x11Left');
  String get x11Right => get('x11Right');
  String get x11Middle => get('x11Middle');
  String get x11KeyboardHint => get('x11KeyboardHint');
  String get x11KeyboardSend => get('x11KeyboardSend');
  String get x11AgentHint => get('x11AgentHint');
  String get x11Limitations => get('x11Limitations');
  String get x11Logs => get('x11Logs');
  String get x11GpuTitle => get('x11GpuTitle');
  String get x11GpuProbe => get('x11GpuProbe');
  String get x11GpuHint => get('x11GpuHint');

  static const Map<String, String> _pt = <String, String>{
    'appName': 'OpenCodex',
    'cancel': 'Cancelar',
    'confirm': 'Confirmar',
    'delete': 'Apagar',
    'rename': 'Renomear',
    'fork': 'Bifurcar',
    'archive': 'Arquivar',
    'unarchive': 'Desarquivar',
    'archivedThreads': 'Conversas arquivadas',
    'noArchivedThreads': 'Nenhuma conversa arquivada.',
    'exportConfig': 'Exportar configuração (TOML)',
    'importConfig': 'Importar configuração (TOML)',
    'shareConversation': 'Exportar/compartilhar conversa',
    'save': 'Salvar',
    'close': 'Fechar',
    'retry': 'Tentar novamente',
    'error': 'Erro',
    'loading': 'Carregando…',
    'send': 'Enviar',
    'stop': 'Parar',
    'search': 'Buscar',
    'homeTitle': 'OpenCodex',
    'newThread': 'Nova conversa',
    'recentThreads': 'Conversas recentes',
    'emptyThreadsTitle': 'Vamos começar',
    'emptyThreadsBody': 'Crie uma conversa e o agente cuida do resto — comandos, edições e diffs aparecem aqui.',
    'oneShotTask': 'Tarefa única (exec)',
    'onboardWelcomeTitle': 'Codex no seu bolso',
    'onboardWelcomeBody': 'O agente Codex oficial roda em um ambiente Debian isolado dentro do app. Sem terminal visível.',
    'onboardSetup': 'Preparar ambiente',
    'onboardSetupBody':
        'Baixa o rootfs (~70 MB) e o binário oficial do Codex. Use Wi-Fi.',
    'onboardSetupDone': 'Ambiente instalado',
    'onboardSetupDoneBody': 'Tudo pronto! Toque em Próximo para entrar com ChatGPT ou com uma chave de API.',
    'onboardSetupRunningBody': 'Tudo pronto — o ambiente está em execução. Toque em Próximo para continuar.',
    'onboardKeyTitle': 'Conectar',
    'onboardKeyBody': 'Entre com a chave da API ou faça login com ChatGPT depois, nas configurações.',
    'apiKeyHint': 'Chave de API (sk-…)',
    'start': 'Começar',
    'skip': 'Pular',
    'composerHint': 'Peça qualquer coisa · / comandos · @ arquivos',
    'queuedMessage': 'Mensagem na fila',
    'turnWorking': 'Trabalhando…',
    'interrupt': 'Interromper',
    'thinking': 'pensando…',
    'reasoning': 'Raciocínio',
    'command': 'Comando',
    'fileChange': 'Alterações de arquivo',
    'output': 'Saída',
    'exitCode': 'código',
    'approvals': 'Aprovações',
    'approve': 'Aprovar uma vez',
    'approveAlways': 'Aprovar nesta sessão',
    'decline': 'Negar',
    'diff': 'Diff',
    'review': 'Revisar',
    'compact': 'Compactar contexto',
    'status': 'Status',
    'files': 'Arquivos',
    'terminal': 'Terminal',
    'runtime': 'Ambiente',
    'mcp': 'Servidores MCP',
    'settings': 'Configurações',
    'moreOptions': 'Mais opções',
    'workspaceTooltip': 'Workspace / projeto',
    'deleteThreadTitle': 'Excluir conversa?',
    'deleteThreadBody':
        'A conversa será removida do app-server. Essa ação não pode ser '
        'desfeita.',
    'remove': 'Remover',
    'uninstallConfirmTitle': 'Remover plugin?',
    'uninstallConfirmBody': 'Remover %s deste ambiente?',
    'mcpIntro':
        'Servidores MCP via HTTP (streamable). Stdio não é suportado dentro '
        'do app — use um túnel HTTP ou rode no provedor.',
    'mcpLoadError': 'Não foi possível carregar os servidores MCP.',
    'noMcpServers': 'Nenhum servidor MCP configurado',
    'mcpAddHint': 'Preencha nome e URL para salvar.',
    'removeServer': 'Remover servidor',
    'removeServerBody':
        'Remover %s? As ferramentas dele deixam de ficar '
        'disponíveis.',
    'probe': 'Verificar',
    'runtimeNotInstalled': 'Não instalado',
    'reinstall': 'Reinstalar',
    'reload': 'Recarregar',
    'filesLoadError': 'Não foi possível listar o workspace.',
    'workspaceEmpty': 'Workspace vazio',
    'modelLoadError': 'Não foi possível carregar os modelos. Tente novamente.',
    'featuresTitle': 'Features experimentais',
    'panelTabModels': 'Modelos',
    'panelTabSecurity': 'Segurança',
    'panelTabThreads': 'Conversas',
    'panelTabFiles': 'Arquivos',
    'panelTabStatus': 'Status',
    'panelSubtitle': 'app-server · config real',
    'panelUnavailable': 'Runtime indisponível',
    'panelLoadError': 'Não foi possível carregar os dados do app-server.',
    'noModels': 'Nenhum modelo anunciado pelo app-server.',
    'noThreads': 'Nenhuma conversa ainda no app-server.',
    'configWriteFailed': 'Modelo aplicado localmente, mas o app-server não confirmou o config.toml.',
    'showMore': 'Ver saída',
    'threadForked': 'Conversa bifurcada',
    'deleteThreadQuestion': 'Apagar conversa?',
    'sessionLabel': 'Sessão',
    'approvalLabel': 'Aprovação (approval_policy)',
    'sandboxLabel': 'Sandbox (sandbox_mode)',
    'sandboxWarning': 'O sandbox "%s" não funciona sob proot/Android — não cria isolamento real.',
    'riskOff': 'Aprovações desativadas: nenhum comando pedirá confirmação.',
    'riskOffFull':
        'Aprovações desativadas + acesso total: o agente executa qualquer comando '
        'sem pedir confirmação.',
    'riskFull': 'Acesso total (recomendado sob proot — a UI aprova tudo)',
    'riskFullFull':
        'Acesso total + aprovações desativadas: execução sem barreiras.',
    'configDefault': 'padrão do config.toml',
    'windowUsage': '% da janela atual',
    'searchWorkspaceHint': 'Buscar arquivo no workspace…',
    'saveFailed': 'Falha ao salvar.',
    'panelDeleteThreadBody': '%s será apagada no app-server.',
    'showLess': 'Recolher',
    'apiKeyEmpty': 'Informe a chave antes de continuar.',
    'noFilesFound': 'Nenhum arquivo encontrado.',
    'customizeTitle': 'Customize',
    'customizeSubtitle': 'Plugins, skills e ferramentas do seu ambiente Codex',
    'reloadCatalog': 'Atualizar catálogo',
    'skeletonLoading': 'Carregando conversas',
    'semanticsCommand': 'Comando',
    'semanticsDiffFiles': 'Diferenças em %d arquivo(s)',
    'theme': 'Tema',
    'accentColor': 'Cor de destaque',
    'dark': 'Escuro',
    'light': 'Claro',
    'amoled': 'AMOLED',
    'system': 'Sistema',
    'language': 'Idioma',
    'model': 'Modelo',
    'reasoningEffort': 'Esforço de raciocínio',
    'sandboxMode': 'Sandbox',
    'approvalPolicy': 'Política de aprovação',
    'notifications': 'Notificações',
    'advanced': 'Avançado',
    'installRuntime': 'Instalar ambiente',
    'installing': 'Instalando…',
    'startRuntime': 'Ligar ambiente',
    'stopRuntime': 'Desligar ambiente',
    'runtimeRunning': 'Ligado',
    'runtimeReady': 'Desligado',
    'addServer': 'Adicionar servidor',
    'serverName': 'Nome',
    'serverUrl': 'URL do servidor',
    'venv': 'Ambientes de execução',
    'newEnv': 'Novo ambiente',
    'envActive': 'Ligado',
    'envIdle': 'Desligado',
    'exportConversation': 'Exportar conversa',
    'clearConversation': 'Limpar conversa',
    'commandPalette': 'Paleta de comandos',
    'onboardingNext': 'Continuar',
    'emptyChatTitle': 'O que vamos construir?',
    'emptyChatBody': 'Peça uma tarefa ao agente. Ele executa comandos, edita arquivos e mostra os diffs aqui.',
    'setupStepOf': 'Etapa %d de %d',
    'loginContinueChatgpt': 'Entrar com ChatGPT',
    'loginUseApiKey': 'Usar chave de API',
    'loginWaiting': 'Aguardando autorização…',
    'loginCopyCode': 'Copiar código',
    'loginBrowser': 'Abrir navegador',
    'loginAutoAdvance': 'Ao autorizar, você entra automaticamente.',
    'loginDone': 'Login concluído — bem-vindo!',
    'accountSection': 'Conta',
    'logout': 'Sair da conta',
    'logoutConfirm': 'Sair da conta ChatGPT neste dispositivo?',
    'featurePanelTitle': 'Recursos do Codex',
    'usageLimits': 'Limites de uso',
    'requiresChatgpt': 'Requer login ChatGPT',
    'importCodex': 'Importar codex .tar.gz do dispositivo',
    'repairEnvironment': 'Reparar ambiente (code-mode host)',
    'repairEnvironmentDone': 'Ambiente reparado.',
    'importCodexDone': 'Binário do Codex importado.',
    'active': 'ativo',
    'defaultModel': 'padrão',
    'x11Title': 'X11 / Ambiente gráfico',
    'x11StartServer': 'Iniciar servidor',
    'x11StopServer': 'Parar servidor',
    'x11InstallPackages': 'Instalar pacotes X11',
    'x11InstallingPackages': 'Instalando pacotes no rootfs…',
    'x11ServerRunning': 'Servidor X11 ligado',
    'x11ServerStopped': 'Servidor X11 desligado',
    'x11ServerStarting': 'Iniciando servidor X11…',
    'x11ServerFailed': 'Falha no servidor X11',
    'x11PackagesMissing': 'Pacotes Xvfb/x11vnc ausentes no rootfs',
    'x11Connect': 'Conectar VNC',
    'x11Disconnect': 'Desconectar',
    'x11Connecting': 'Conectando ao VNC…',
    'x11Connected': 'Conectado',
    'x11Disconnected': 'Desconectado',
    'x11VncFailed': 'Falha na conexão VNC',
    'x11NoFrame': 'Inicie o servidor e conecte para ver a tela',
    'x11Mouse': 'Botão do mouse',
    'x11Left': 'Esquerdo',
    'x11Right': 'Direito',
    'x11Middle': 'Meio',
    'x11KeyboardHint': 'Digite para enviar teclas ao X11',
    'x11KeyboardSend': 'Enviar texto',
    'x11AgentHint':
        'O agente pode usar o mesmo ambiente: peça a ele para rodar apps com '
        'DISPLAY=:99 (xterm, firefox, python com tkinter, etc.).',
    'x11Limitations':
        'Sem aceleração 3D real/Turnip sob proot: renderização é por software '
        '(Mesa/llvmpipe). Apps podem precisar de bibliotecas apt extras. '
        'O VNC escuta apenas em 127.0.0.1:5900 dentro do app.',
    'x11Logs': 'Logs do servidor',
    'x11GpuTitle': 'Aceleração 3D (GPU)',
    'x11GpuProbe': 'Testar GPU',
    'x11GpuHint':
        'Mesmo caminho do Termux: Zink (OpenGL) → Turnip (Vulkan) → Adreno via '
        '/dev/kgsl-3d0. Termux usa bibliotecas bionic; aqui o rootfs Debian é '
        'glibc, então usamos o Mesa do Debian com os mesmos drivers. Sem '
        'aceleração, o Mesa cai para software (llvmpipe).',
  };

  static const Map<String, String> _en = <String, String>{
    'appName': 'OpenCodex',
    'cancel': 'Cancel',
    'confirm': 'Confirm',
    'delete': 'Delete',
    'rename': 'Rename',
    'fork': 'Fork',
    'archive': 'Archive',
    'unarchive': 'Unarchive',
    'archivedThreads': 'Archived threads',
    'noArchivedThreads': 'No archived threads.',
    'exportConfig': 'Export config (TOML)',
    'importConfig': 'Import config (TOML)',
    'shareConversation': 'Export/share conversation',
    'save': 'Save',
    'close': 'Close',
    'retry': 'Retry',
    'error': 'Error',
    'loading': 'Loading…',
    'send': 'Send',
    'stop': 'Stop',
    'search': 'Search',
    'homeTitle': 'OpenCodex',
    'newThread': 'New thread',
    'recentThreads': 'Recent threads',
    'emptyThreadsTitle': 'Let’s build',
    'emptyThreadsBody': 'Start a thread and the agent does the rest — commands, edits and diffs show up here.',
    'oneShotTask': 'One-shot task (exec)',
    'onboardWelcomeTitle': 'Codex in your pocket',
    'onboardWelcomeBody': 'The official Codex agent runs inside an isolated Debian environment in the app. No visible terminal.',
    'onboardSetup': 'Set up runtime',
    'onboardSetupBody': 'Downloads the rootfs (~70 MB) and the official Codex binary. Use Wi-Fi.',
    'onboardSetupDone': 'Runtime installed',
    'onboardSetupDoneBody':
        'All set! Tap Next to sign in with ChatGPT or an API key.',
    'onboardSetupRunningBody':
        'All set — the runtime is already running. Tap Next to continue.',
    'onboardKeyTitle': 'Connect',
    'onboardKeyBody':
        'Enter an API key or log in with ChatGPT later in Settings.',
    'apiKeyHint': 'API key (sk-…)',
    'start': 'Get started',
    'skip': 'Skip',
    'composerHint': 'Ask anything · / commands · @ files',
    'queuedMessage': 'Message queued',
    'turnWorking': 'Working…',
    'interrupt': 'Interrupt',
    'thinking': 'thinking…',
    'reasoning': 'Reasoning',
    'command': 'Command',
    'fileChange': 'File change',
    'output': 'Output',
    'exitCode': 'code',
    'approvals': 'Approvals',
    'approve': 'Approve once',
    'approveAlways': 'Approve for session',
    'decline': 'Decline',
    'diff': 'Diff',
    'review': 'Review',
    'compact': 'Compact context',
    'status': 'Status',
    'files': 'Files',
    'terminal': 'Terminal',
    'runtime': 'Runtime',
    'mcp': 'MCP servers',
    'settings': 'Settings',
    'moreOptions': 'More options',
    'workspaceTooltip': 'Workspace / project',
    'deleteThreadTitle': 'Delete thread?',
    'deleteThreadBody':
        'The thread will be removed from the app-server. This cannot be '
        'undone.',
    'remove': 'Remove',
    'uninstallConfirmTitle': 'Remove plugin?',
    'uninstallConfirmBody': 'Remove %s from this environment?',
    'mcpIntro':
        'MCP servers over HTTP (streamable). Stdio is not supported inside '
        'the app — use an HTTP tunnel or run it at the provider.',
    'mcpLoadError': 'Could not load MCP servers.',
    'noMcpServers': 'No MCP servers configured',
    'mcpAddHint': 'Fill in name and URL to save.',
    'removeServer': 'Remove server',
    'removeServerBody': 'Remove %s? Its tools will no longer be available.',
    'probe': 'Probe',
    'runtimeNotInstalled': 'Not installed',
    'reinstall': 'Reinstall',
    'reload': 'Reload',
    'filesLoadError': 'Could not list the workspace.',
    'workspaceEmpty': 'Empty workspace',
    'modelLoadError': 'Could not load models. Try again.',
    'featuresTitle': 'Experimental features',
    'panelTabModels': 'Models',
    'panelTabSecurity': 'Security',
    'panelTabThreads': 'Threads',
    'panelTabFiles': 'Files',
    'panelTabStatus': 'Status',
    'panelSubtitle': 'app-server · live config',
    'panelUnavailable': 'Runtime unavailable',
    'panelLoadError': 'Could not load app-server data.',
    'noModels': 'No models advertised by the app-server.',
    'noThreads': 'No threads in the app-server yet.',
    'configWriteFailed': 'Model applied locally, but the app-server did not confirm config.toml.',
    'showMore': 'Show output',
    'threadForked': 'Thread forked',
    'deleteThreadQuestion': 'Delete thread?',
    'sessionLabel': 'Session',
    'approvalLabel': 'Approvals (approval_policy)',
    'sandboxLabel': 'Sandbox (sandbox_mode)',
    'sandboxWarning':
        'Sandbox "%s" has no effect under proot/Android — it provides no '
        'real isolation. The real barrier is UI approval.',
    'approvalOnRequestHint': 'Ask before commands and changes',
    'approvalNeverHint': 'Never ask (risky)',
    'sandboxNoIsolation': 'No real isolation on Android',
    'riskOff': 'Approvals off: no command will ask for confirmation.',
    'riskOffFull':
        'Approvals off + full access: the agent runs any command without '
        'asking.',
    'riskFull': 'Full access (recommended under proot — the UI approves all)',
    'riskFullFull':
        'Full access + approvals off: execution without guardrails.',
    'configDefault': 'config.toml default',
    'windowUsage': '% of current window',
    'searchWorkspaceHint': 'Search a workspace file…',
    'saveFailed': 'Failed to save.',
    'panelDeleteThreadBody': '%s will be deleted from the app-server.',
    'showLess': 'Collapse',
    'apiKeyEmpty': 'Enter the key before continuing.',
    'noFilesFound': 'No files found.',
    'customizeTitle': 'Customize',
    'customizeSubtitle': 'Plugins, skills and tools of your Codex environment',
    'reloadCatalog': 'Refresh catalog',
    'skeletonLoading': 'Loading threads',
    'semanticsCommand': 'Command',
    'semanticsDiffFiles': 'Diffs in %d file(s)',
    'theme': 'Theme',
    'accentColor': 'Accent color',
    'dark': 'Dark',
    'light': 'Light',
    'amoled': 'AMOLED',
    'system': 'System',
    'language': 'Language',
    'model': 'Model',
    'reasoningEffort': 'Reasoning effort',
    'sandboxMode': 'Sandbox',
    'approvalPolicy': 'Approval policy',
    'notifications': 'Notifications',
    'advanced': 'Advanced',
    'installRuntime': 'Install runtime',
    'installing': 'Installing…',
    'startRuntime': 'Start runtime',
    'stopRuntime': 'Stop runtime',
    'runtimeRunning': 'Running',
    'runtimeReady': 'Stopped',
    'addServer': 'Add server',
    'serverName': 'Name',
    'serverUrl': 'Server URL',
    'venv': 'Execution environments',
    'newEnv': 'New environment',
    'envActive': 'On',
    'envIdle': 'Off',
    'exportConversation': 'Export conversation',
    'clearConversation': 'Clear conversation',
    'commandPalette': 'Command palette',
    'onboardingNext': 'Continue',
    'emptyChatTitle': 'What should we build?',
    'emptyChatBody': 'Give the agent a task. It runs commands, edits files and shows the diffs here.',
    'setupStepOf': 'Step %d of %d',
    'loginContinueChatgpt': 'Continue with ChatGPT',
    'loginUseApiKey': 'Use API key',
    'loginWaiting': 'Waiting for authorization…',
    'loginCopyCode': 'Copy code',
    'loginBrowser': 'Open browser',
    'loginAutoAdvance': 'Once authorized, you are signed in automatically.',
    'loginDone': 'Login complete — welcome!',
    'accountSection': 'Account',
    'logout': 'Sign out',
    'logoutConfirm': 'Sign out of your ChatGPT account on this device?',
    'featurePanelTitle': 'Codex features',
    'usageLimits': 'Usage limits',
    'requiresChatgpt': 'Requires ChatGPT login',
    'importCodex': 'Import codex .tar.gz from device',
    'repairEnvironment': 'Repair environment (code-mode host)',
    'repairEnvironmentDone': 'Environment repaired.',
    'importCodexDone': 'Codex binary imported.',
    'active': 'active',
    'defaultModel': 'default',
    'x11Title': 'X11 / Graphical environment',
    'x11StartServer': 'Start server',
    'x11StopServer': 'Stop server',
    'x11InstallPackages': 'Install X11 packages',
    'x11InstallingPackages': 'Installing packages in the rootfs…',
    'x11ServerRunning': 'X11 server running',
    'x11ServerStopped': 'X11 server stopped',
    'x11ServerStarting': 'Starting X11 server…',
    'x11ServerFailed': 'X11 server failed',
    'x11PackagesMissing': 'Xvfb/x11vnc packages missing in the rootfs',
    'x11Connect': 'Connect VNC',
    'x11Disconnect': 'Disconnect',
    'x11Connecting': 'Connecting to VNC…',
    'x11Connected': 'Connected',
    'x11Disconnected': 'Disconnected',
    'x11VncFailed': 'VNC connection failed',
    'x11NoFrame': 'Start the server and connect to see the screen',
    'x11Mouse': 'Mouse button',
    'x11Left': 'Left',
    'x11Right': 'Right',
    'x11Middle': 'Middle',
    'x11KeyboardHint': 'Type to send keys to X11',
    'x11KeyboardSend': 'Send text',
    'x11AgentHint':
        'The agent shares this environment: ask it to run GUI apps with '
        'DISPLAY=:99 (xterm, firefox, python tkinter, etc.).',
    'x11Limitations':
        'No real 3D acceleration/Turnip under proot: rendering is software '
        '(Mesa/llvmpipe). Apps may need extra apt libraries. VNC only listens '
        'on 127.0.0.1:5900 inside the app.',
    'x11Logs': 'Server logs',
    'x11GpuTitle': '3D acceleration (GPU)',
    'x11GpuProbe': 'Test GPU',
    'x11GpuHint':
        'Same path as Termux: Zink (OpenGL) → Turnip (Vulkan) → Adreno through '
        '/dev/kgsl-3d0. Termux ships bionic libraries; this Debian rootfs is '
        'glibc, so we install Debian Mesa with the same drivers. Without '
        'acceleration Mesa falls back to software (llvmpipe).',
  };
}

extension AppStringsContext on BuildContext {
  AppStrings get s => AppStrings.of(Localizations.maybeLocaleOf(this));
}
