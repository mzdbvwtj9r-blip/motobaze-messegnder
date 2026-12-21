import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import 'format.dart';

/// One conversation with another phone number.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.session, required this.peer});
  final Session session;
  final String peer;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  // Newest last; shown in a reversed list so the newest sits at the bottom.
  final _messages = <int, Message>{};
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _subs = <StreamSubscription<void>>[];
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = true;
  bool _sending = false;
  bool _blocked = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLatest();
    widget.session.api
        .isBlocked(widget.peer)
        .then((b) {
          if (mounted) setState(() => _blocked = b);
        })
        .catchError((Object _) {});
    _subs.add(
      widget.session.messages.listen((m) {
        if (_isOurs(m)) setState(() => _messages[m.id] = m);
      }),
    );
    _subs.add(widget.session.reconnected.listen((_) => _loadLatest()));
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _loadOlder();
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _isOurs(Message m) =>
      (m.from == widget.peer && m.to == widget.session.phone) ||
      (m.to == widget.peer && m.from == widget.session.phone);

  Future<void> _loadLatest() async {
    try {
      final list = await widget.session.api.messages(widget.peer);
      if (!mounted) return;
      setState(() {
        for (final m in list) {
          _messages[m.id] = m;
        }
        if (list.length < 50 && _messages.length == list.length) _hasOlder = false;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || _messages.isEmpty) return;
    _loadingOlder = true;
    try {
      final oldest = _messages.keys.reduce((a, b) => a < b ? a : b);
      final list = await widget.session.api.messages(widget.peer, before: oldest);
      if (!mounted) return;
      setState(() {
        for (final m in list) {
          _messages[m.id] = m;
        }
        if (list.length < 50) _hasOlder = false;
      });
    } catch (_) {
      // Scrolling up again will retry.
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final m = await widget.session.api.send(widget.peer, text);
      _text.clear();
      if (mounted) setState(() => _messages[m.id] = m);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
      _focus.requestFocus();
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _toggleBlock() async {
    try {
      if (_blocked) {
        await widget.session.api.unblock(widget.peer);
      } else {
        await widget.session.api.block(widget.peer);
      }
      if (!mounted) return;
      setState(() => _blocked = !_blocked);
      _toast(_blocked ? '${widget.peer} is blocked' : '${widget.peer} is unblocked');
    } catch (e) {
      if (mounted) _toast(e.toString());
    }
  }

  Future<void> _report() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Report ${widget.peer}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('We\'ll review this conversation and block this person for you.'),
            const SizedBox(height: 16),
            TextField(
              controller: reason,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'What happened? (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Report and block')),
        ],
      ),
    );
    final text = reason.text;
    reason.dispose();
    if (ok != true) return;
    try {
      await widget.session.api.report(widget.peer, text);
      if (!mounted) return;
      setState(() => _blocked = true);
      _toast('Thanks. ${widget.peer} is reported and blocked');
    } catch (e) {
      if (mounted) _toast(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted = _messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    Widget list;
    if (_loading) {
      list = const Center(child: CircularProgressIndicator());
    } else if (_error != null && sorted.isEmpty) {
      list = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    } else if (sorted.isEmpty) {
      list = Center(child: Text('Say hi to ${widget.peer} 👋', style: theme.textTheme.bodyLarge));
    } else {
      list = ListView.builder(
        controller: _scroll,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: sorted.length,
        itemBuilder: (_, i) => _Bubble(message: sorted[i], mine: sorted[i].from == widget.session.phone),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.peer),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'block' ? _toggleBlock() : _report(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'block',
                child: ListTile(leading: const Icon(Icons.block), title: Text(_blocked ? 'Unblock' : 'Block')),
              ),
              const PopupMenuItem(
                value: 'report',
                child: ListTile(leading: Icon(Icons.flag), title: Text('Report')),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: list),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: CallbackShortcuts(
                      // On computers, Enter sends and Shift+Enter makes a new line.
                      bindings: {const SingleActivator(LogicalKeyboardKey.enter): _send},
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        autofocus: true,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 4000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Message',
                          counterText: '',
                          filled: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});
  final Message message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = mine ? scheme.primary : scheme.surfaceContainerHighest;
    final fg = mine ? scheme.onPrimary : scheme.onSurface;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.75),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(mine ? 18 : 4),
              bottomRight: Radius.circular(mine ? 4 : 18),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(message.text, style: TextStyle(color: fg, fontSize: 15)),
              const SizedBox(height: 2),
              Text(shortTime(message.createdAt), style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}
