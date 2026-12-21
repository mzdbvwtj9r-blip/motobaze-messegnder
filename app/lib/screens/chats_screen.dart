import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../session.dart';
import 'chat_screen.dart';
import 'format.dart';

/// The list of conversations, newest first.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.session});
  final Session session;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  List<ChatSummary>? _chats;
  String? _error;
  final _subs = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    _load();
    _subs.add(widget.session.messages.listen((_) => _load()));
    _subs.add(widget.session.reconnected.listen((_) => _load()));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final chats = await widget.session.api.chats();
      if (mounted) {
        setState(() {
          _chats = chats;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _open(String phone) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(session: widget.session, peer: phone),
      ),
    );
  }

  Future<void> _newChat() async {
    final phone = await showDialog<String>(
      context: context,
      builder: (_) => _NewChatDialog(api: widget.session.api),
    );
    if (phone != null && mounted) _open(phone);
  }

  Future<void> _confirmLogOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: Text('You are logged in as ${widget.session.phone}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok == true) await widget.session.logOut();
  }

  Future<void> _deleteAccount() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _DeleteAccountDialog(session: widget.session),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = widget.session.phone;
    Widget body;
    if (_chats == null && _error != null) {
      body = _Message(
        icon: Icons.cloud_off,
        text: _error!,
        action: TextButton(onPressed: _load, child: const Text('Try again')),
      );
    } else if (_chats == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_chats!.isEmpty) {
      body = const _Message(
        icon: Icons.chat_bubble_outline,
        text: 'No chats yet.\nTap the button below to message someone by their phone number.',
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
          itemCount: _chats!.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
          itemBuilder: (_, i) {
            final c = _chats![i];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(Icons.person, color: theme.colorScheme.onPrimaryContainer),
              ),
              title: Text(c.phone, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '${c.lastFrom == me ? 'You: ' : ''}${c.lastText}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(shortTime(c.lastAt), style: theme.textTheme.bodySmall),
              onTap: () => _open(c.phone),
            );
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Motobaze'),
            ListenableBuilder(
              listenable: widget.session,
              builder: (_, _) =>
                  Text(widget.session.online ? me ?? '' : 'Connecting…', style: theme.textTheme.bodySmall),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Account',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: (v) => v == 'logout' ? _confirmLogOut() : _deleteAccount(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'logout',
                child: ListTile(leading: Icon(Icons.logout), title: Text('Log out')),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(leading: Icon(Icons.delete_forever), title: Text('Delete account')),
              ),
            ],
          ),
        ],
      ),
      body: body,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newChat,
        icon: const Icon(Icons.edit),
        label: const Text('New chat'),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    ),
  );
}

class _NewChatDialog extends StatefulWidget {
  const _NewChatDialog({required this.api});
  final Api api;

  @override
  State<_NewChatDialog> createState() => _NewChatDialogState();
}

class _NewChatDialogState extends State<_NewChatDialog> {
  final _phone = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final phone = await widget.api.findUser(_phone.text);
      if (mounted) Navigator.pop(context, phone);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New chat'),
    content: TextField(
      controller: _phone,
      autofocus: true,
      keyboardType: TextInputType.phone,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-() ]'))],
      decoration: InputDecoration(labelText: 'Their phone number', errorText: _error, errorMaxLines: 3),
      onSubmitted: (_) => _go(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _busy ? null : _go, child: const Text('Start chat')),
    ],
  );
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.session});
  final Session session;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.deleteAccount(_password.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: const Text('Delete account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Your account and all your messages will be deleted for good. This can\'t be undone.'),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Enter your password to confirm', errorText: _error),
            onSubmitted: (_) => _delete(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: error),
          onPressed: _busy ? null : _delete,
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
