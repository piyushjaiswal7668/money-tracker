import 'package:cupertino_ui/cupertino_ui.dart';

import '../data/repository.dart';
import '../state/app_state.dart';

/// Loads data from the repository and reloads whenever anything is saved.
/// Keeps showing the previous data while reloading, so nothing flickers.
class DataBuilder<T> extends StatefulWidget {
  const DataBuilder({
    super.key,
    required this.load,
    required this.builder,
    this.deps = const [],
  });
  final Future<T> Function(Repository repo) load;
  final Widget Function(BuildContext context, T data) builder;

  /// Extra values that trigger a reload when they change (e.g. the month).
  final List<Object?> deps;

  @override
  State<DataBuilder<T>> createState() => _DataBuilderState<T>();
}

class _DataBuilderState<T> extends State<DataBuilder<T>> {
  T? _data;
  int _version = -1;
  List<Object?> _deps = const [];
  int _req = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeLoad();
  }

  @override
  void didUpdateWidget(covariant DataBuilder<T> old) {
    super.didUpdateWidget(old);
    _maybeLoad();
  }

  bool _sameDeps() {
    if (_deps.length != widget.deps.length) return false;
    for (var i = 0; i < _deps.length; i++) {
      if (_deps[i] != widget.deps[i]) return false;
    }
    return true;
  }

  void _maybeLoad() {
    final app = context.app;
    if (app.dataVersion == _version && _sameDeps() && _data != null) return;
    _version = app.dataVersion;
    _deps = List.of(widget.deps);
    final id = ++_req;
    widget.load(app.repo).then((d) {
      if (mounted && id == _req) setState(() => _data = d);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: CupertinoActivityIndicator(),
      );
    }
    return widget.builder(context, d);
  }
}
