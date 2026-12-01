part of '../feature_panel.dart';

class _FilesTab extends ConsumerStatefulWidget {
  const _FilesTab({required this.ensureClient, this.composerController});
  final Future<CodexClient?> Function() ensureClient;
  final TextEditingController? composerController;

  @override
  ConsumerState<_FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends ConsumerState<_FilesTab> {
  final TextEditingController _query = TextEditingController();
  List<String>? _results;
  Timer? _debounce;
  bool _searching = false;
  bool _searchError = false;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _search(_query.text);
    });
  }

  Future<void> _search(String q) async {
    setState(() => _searching = true);
    try {
      final CodexClient? client = await widget.ensureClient();
      final List<String> results =
          await client?.fuzzyFileSearch(q) ?? const <String>[];
      if (!mounted) return;
      setState(() {
        _results = results.take(12).toList();
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      // Distinguish "no results" from "search failed" (OC-031/CR-18).
      Logger().d('fuzzyFileSearch: $e');
      setState(() {
        _results = const <String>[];
        _searching = false;
        _searchError = true;
      });
    }
  }

  void _pick(String path) {
    final TextEditingController? ctrl = widget.composerController;
    if (ctrl != null) {
      ctrl.text = '${ctrl.text}@${path.trim()} ';
      ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final OcColors c = context.oc;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OcSpace.lg,
            OcSpace.sm,
            OcSpace.lg,
            0,
          ),
          child: TextField(
            controller: _query,
            decoration: InputDecoration(
              hintText: context.s.searchWorkspaceHint,
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: _searching && _results == null
              ? const Center(child: CircularProgressIndicator())
              : _searchError
              ? _PanelError(
                  message: context.s.panelLoadError,
                  onRetry: () => _search(_query.text),
                )
              : (_results?.isEmpty ?? true)
              ? _Empty(context.s.noFilesFound)
              : ListView.builder(
                  padding: const EdgeInsets.all(OcSpace.lg),
                  itemCount: _results!.length,
                  itemBuilder: (BuildContext context, int index) {
                    final String path = _results![index];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.description_outlined,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      title: Text(
                        path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OcType.mono(brightness: c.brightness, size: 13),
                      ),
                      onTap: () => _pick(path),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Status tab (config summary + usage limits)
// ---------------------------------------------------------------------------
