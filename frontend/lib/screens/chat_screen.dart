import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../models/chat_message.dart';
import '../models/participant.dart';
import '../models/ws_connection_state.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/brand_mark.dart';
import '../widgets/status_badge.dart';
import '../widgets/theme_switcher.dart';

/// Real-time private two-participant chat screen for MineXus.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.themeProvider,
    required this.authProvider,
    required this.chatProvider,
    required this.onDisconnect,
  });

  final ThemeProvider themeProvider;
  final AuthProvider authProvider;
  final ChatProvider chatProvider;
  final VoidCallback onDisconnect;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _composerController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    widget.chatProvider.addListener(_onChatChanged);
  }

  @override
  void dispose() {
    widget.chatProvider.removeListener(_onChatChanged);
    _composerController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onChatChanged() {
    final currentCount = widget.chatProvider.messages.length;
    if (currentCount > _lastMessageCount) {
      _lastMessageCount = currentCount;
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    } else {
      _lastMessageCount = currentCount;
    }
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  Future<void> _sendCurrentText() async {
    final text = _composerController.text;
    if (text.trim().isEmpty) return;
    _composerController.clear();
    await widget.chatProvider.sendMessage(text);
  }

  String _senderName(String senderId) {
    for (final p in widget.authProvider.participants) {
      if (p.id == senderId) return p.displayName;
    }
    return 'Participant';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 780;
            final isCompact = constraints.maxWidth < 560;

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isWide ? 24 : 12,
                    vertical: isWide ? 18 : 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ChatHeader(
                        themeProvider: widget.themeProvider,
                        authProvider: widget.authProvider,
                        chatProvider: widget.chatProvider,
                        compact: isCompact,
                        onDisconnect: widget.onDisconnect,
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: Card(
                          child: Column(
                            children: [
                              _ErrorBanner(chatProvider: widget.chatProvider),
                              Expanded(
                                child: ListenableBuilder(
                                  listenable: Listenable.merge(<Listenable>[
                                    widget.chatProvider,
                                    widget.authProvider,
                                  ]),
                                  builder: (context, _) {
                                    return _buildMessageArea(context);
                                  },
                                ),
                              ),
                              const Divider(),
                              _MessageComposer(
                                controller: _composerController,
                                onSend: _sendCurrentText,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMessageArea(BuildContext context) {
    final chat = widget.chatProvider;
    final meId = widget.authProvider.currentParticipant?.id;

    if (chat.isLoadingHistory && chat.messages.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Loading conversation history…'),
          ],
        ),
      );
    }

    if (chat.messages.isEmpty) {
      final partnerName =
          widget.authProvider.partnerParticipant?.displayName ?? 'your partner';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 36,
                color: context.palette.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                'No messages yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Send the first message to $partnerName.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    final items = chat.messages;
    final showLoadOlder = chat.hasMore;

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      itemCount: items.length + (showLoadOlder ? 1 : 0),
      itemBuilder: (context, index) {
        if (showLoadOlder && index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Center(
              child: OutlinedButton.icon(
                key: const Key('load_older_messages_button'),
                onPressed: chat.isLoadingOlder ? null : chat.loadOlderMessages,
                icon: chat.isLoadingOlder
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.history_rounded, size: 16),
                label: Text(
                  chat.isLoadingOlder
                      ? 'Loading older…'
                      : 'Load older messages',
                ),
              ),
            ),
          );
        }

        final msgIndex = showLoadOlder ? index - 1 : index;
        final message = items[msgIndex];
        final isMine = message.senderId == meId;

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _MessageBubble(
            message: message,
            senderName: _senderName(message.senderId),
            isMine: isMine,
            onDelete: isMine && !message.isDeleted && !message.isPending
                ? () => chat.deleteMessage(message.id)
                : null,
            onRetry: message.hasFailed
                ? () => chat.retryFailedMessage(message)
                : null,
          ),
        );
      },
    );
  }
}

class _ChatHeader extends StatelessWidget {
  const _ChatHeader({
    required this.themeProvider,
    required this.authProvider,
    required this.chatProvider,
    required this.compact,
    required this.onDisconnect,
  });

  final ThemeProvider themeProvider;
  final AuthProvider authProvider;
  final ChatProvider chatProvider;
  final bool compact;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[authProvider, chatProvider]),
      builder: (context, _) {
        final Participant? me = authProvider.currentParticipant;
        final Participant? partner = authProvider.partnerParticipant;
        final isPartnerOnline = chatProvider.isParticipantOnline(partner?.id);
        final wsState = chatProvider.connectionState;
        final textTheme = Theme.of(context).textTheme;

        final (String wsLabel, StatusTone wsTone, bool spinning) =
            switch (wsState) {
          WsConnectionState.connected =>
            ('Connected', StatusTone.success, false),
          WsConnectionState.connecting ||
          WsConnectionState.authenticating =>
            ('Connecting', StatusTone.warning, true),
          WsConnectionState.reconnecting =>
            ('Reconnecting', StatusTone.warning, true),
          WsConnectionState.authFailed =>
            ('Auth Failed', StatusTone.error, false),
          WsConnectionState.error => ('Error', StatusTone.error, false),
          WsConnectionState.standby ||
          WsConnectionState.disconnected =>
            ('Disconnected', StatusTone.neutral, false),
        };

        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrandMark(compact: true),
                        const SizedBox(width: 14),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              authProvider.roomName ?? 'MineXus Private Room',
                              style: textTheme.titleMedium,
                            ),
                            Text(
                              me != null
                                  ? 'Signed in as ${me.displayName}'
                                  : 'Authenticated session',
                              style: textTheme.labelMedium,
                            ),
                          ],
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ThemeSwitcher(
                          themeProvider: themeProvider,
                          compact: compact,
                        ),
                        OutlinedButton.icon(
                          key: const Key('disconnect_button'),
                          onPressed: onDisconnect,
                          icon: const Icon(Icons.logout_rounded, size: 16),
                          label: const Text('Disconnect'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (partner != null)
                      StatusBadge(
                        key: const Key('partner_presence_badge'),
                        label:
                            '${partner.displayName}: ${isPartnerOnline ? 'Online' : 'Offline'}',
                        tone: isPartnerOnline
                            ? StatusTone.success
                            : StatusTone.neutral,
                      ),
                    StatusBadge(
                      key: const Key('ws_status_badge'),
                      label: wsLabel,
                      tone: wsTone,
                      isSpinning: spinning,
                    ),
                    if (wsState == WsConnectionState.error ||
                        wsState == WsConnectionState.disconnected)
                      TextButton.icon(
                        key: const Key('reconnect_ws_button'),
                        onPressed: chatProvider.reconnectWebSocket,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('Reconnect'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.chatProvider});

  final ChatProvider chatProvider;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: chatProvider,
      builder: (context, _) {
        final message = chatProvider.errorMessage;
        if (message == null) return const SizedBox.shrink();

        final palette = context.palette;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: palette.statusErrorContainer,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: palette.statusError,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.statusError,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                onPressed: chatProvider.clearError,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: palette.statusError,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.senderName,
    required this.isMine,
    this.onDelete,
    this.onRetry,
  });

  final ChatMessage message;
  final String senderName;
  final bool isMine;
  final VoidCallback? onDelete;
  final VoidCallback? onRetry;

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final palette = context.palette;
    final textTheme = Theme.of(context).textTheme;

    final bubbleBg = isMine
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest;
    final bubbleFg = isMine
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
          decoration: BoxDecoration(
            color: bubbleBg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isMine ? 18 : 6),
              bottomRight: Radius.circular(isMine ? 6 : 18),
            ),
            border: Border.all(color: palette.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isMine ? 'You' : senderName,
                    style: textTheme.labelMedium?.copyWith(
                      color: bubbleFg.withValues(alpha: 0.78),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatTime(message.createdAt),
                    style: textTheme.labelMedium?.copyWith(
                      color: bubbleFg.withValues(alpha: 0.65),
                    ),
                  ),
                  if (onDelete != null) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      key: Key('delete_message_${message.id}'),
                      onTap: onDelete,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 15,
                          color: bubbleFg.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              if (message.isDeleted)
                Text(
                  'This message was deleted',
                  style: textTheme.bodyMedium?.copyWith(
                    color: bubbleFg.withValues(alpha: 0.68),
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                Text(
                  message.content ?? '',
                  style: textTheme.bodyLarge?.copyWith(
                    color: bubbleFg,
                    fontSize: 15,
                  ),
                ),
              if (message.isPending) ...[
                const SizedBox(height: 4),
                Text(
                  'Sending…',
                  style: textTheme.labelMedium?.copyWith(
                    color: bubbleFg.withValues(alpha: 0.68),
                  ),
                ),
              ] else if (message.hasFailed) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 14,
                      color: palette.statusError,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Not delivered',
                      style: textTheme.labelMedium?.copyWith(
                        color: palette.statusError,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: onRetry,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageComposer extends StatelessWidget {
  const _MessageComposer({
    required this.controller,
    required this.onSend,
  });

  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.enter): onSend,
              },
              child: TextField(
                key: const Key('message_input_field'),
                controller: controller,
                minLines: 1,
                maxLines: 4,
                maxLength: ChatProvider.maxMessageLength,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: 'Write a private message…',
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            key: const Key('send_message_button'),
            onPressed: onSend,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: const Text('Send'),
          ),
        ],
      ),
    );
  }
}
