import 'package:flutter/material.dart';
import 'package:talk2u/src/rust/api/data_models.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/widgets/chat_empty_state.dart';
import 'package:talk2u/src/widgets/chat_transcript_widgets.dart';
import 'package:talk2u/src/widgets/message_bubble.dart';

/// Transcript: completed messages, the streaming reply and the empty state.
///
/// Owns no scroll policy; the page keeps the [ScrollController] so auto-follow
/// and the jump-to-bottom FAB stay in one place.
class ChatMessageArea extends StatefulWidget {
  const ChatMessageArea({
    super.key,
    required this.chatState,
    required this.scrollController,
    required this.onChooseCharacter,
    this.readOnly = false,
  });

  final ChatState chatState;
  final ScrollController scrollController;
  final VoidCallback onChooseCharacter;
  final bool readOnly;

  @override
  State<ChatMessageArea> createState() => _ChatMessageAreaState();
}

class _ChatMessageAreaState extends State<ChatMessageArea> {
  String? _conversation;
  ChatState? _lastChat;
  List<Message> _previousMessages = const [];
  Message? _enteringMessage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.chatState,
    builder: (context, _) => _buildTranscript(),
  );

  Widget _buildTranscript() {
    final chatState = widget.chatState;
    final visibleMessages = chatState.displayMessages;
    if (!identical(_previousMessages, visibleMessages) ||
        !identical(_lastChat, chatState) ||
        _conversation != chatState.currentConversationId) {
      _enteringMessage =
          identical(_lastChat, chatState) &&
              _conversation == chatState.currentConversationId &&
              visibleMessages.length > _previousMessages.length
          ? visibleMessages.last
          : null;
      _previousMessages = visibleMessages;
      _conversation = chatState.currentConversationId;
      _lastChat = chatState;
    }
    if (visibleMessages.isEmpty && !chatState.isStreaming) {
      return ChatEmptyState(onChooseCharacter: widget.onChooseCharacter);
    }
    final streaming = chatState.isStreaming;
    final itemCount = visibleMessages.length + (streaming ? 1 : 0);
    // Child zero stays at the bottom even as a variable-height reply grows.
    return ListView.builder(
      controller: widget.scrollController,
      reverse: true,
      padding: EdgeInsets.symmetric(
        vertical: MediaQuery.viewInsetsOf(context).bottom > 0 ? 4 : 16,
      ),
      itemCount: itemCount,
      findChildIndexCallback: (key) {
        if (key is! _MessageKey) return null;
        var index = key.index;
        if (index >= visibleMessages.length ||
            _rowId(visibleMessages[index], index) != key.value) {
          index = visibleMessages.indexWhere((m) => m.id == key.value);
        }
        return index < 0 ? null : itemCount - 1 - index;
      },
      itemBuilder: (context, index) {
        if (streaming && index == 0) {
          return _StreamingBubble(chatState: chatState);
        }
        final chronologicalIndex = itemCount - 1 - index;
        final message = visibleMessages[chronologicalIndex];
        final animate = identical(_enteringMessage, message);
        if (animate) _enteringMessage = null;
        return AnimatedMessageItem(
          key: _MessageKey(
            _rowId(message, chronologicalIndex),
            chronologicalIndex,
          ),
          animateOnMount: animate,
          child: _MessageBubbleFor(
            message: message,
            chatState: chatState,
            readOnly: widget.readOnly,
          ),
        );
      },
    );
  }

  static String _rowId(Message message, int index) =>
      message.id.isEmpty ? 'msg-$index' : message.id;
}

// Appending newer messages changes reverse-list positions but preserves each
// row's chronological index. Deleting an earlier row falls back to its ID.
class _MessageKey extends ValueKey<String> {
  const _MessageKey(super.value, this.index);
  final int index;
}

class _MessageBubbleFor extends StatelessWidget {
  const _MessageBubbleFor({
    required this.message,
    required this.chatState,
    required this.readOnly,
  });

  final Message message;
  final bool readOnly;
  final ChatState chatState;

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == MessageRole.user;
    // A recovery bubble may only exist in memory when the saved conversation
    // could not be read. Keep copy available, but do not send its local ID to
    // storage-backed edit/delete/regenerate operations.
    final canModify =
        !readOnly &&
        message.id.isNotEmpty &&
        !message.id.startsWith('local-stream-');
    return MessageBubble(
      content: message.content,
      thinkingContent: message.thinkingContent,
      isUser: isUser,
      model: message.model,
      timestamp: message.timestamp.toInt(),
      messageId: message.id,
      onDelete: canModify ? () => chatState.deleteMessage(message.id) : null,
      onRegenerate: !isUser && canModify && !isCompanionOpening(message)
          ? () => chatState.regenerateResponse(message.id)
          : null,
      onEdit: isUser && canModify
          ? (content) => chatState.editAndResend(message.id, content)
          : null,
      onRollback: isUser && canModify
          ? () => chatState.rollbackToMessage(message.id)
          : null,
    );
  }
}

class _StreamingBubble extends StatelessWidget {
  const _StreamingBubble({required this.chatState});

  final ChatState chatState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: chatState.streamUpdates,
      builder: _buildReply,
    );
  }

  Widget _buildReply(BuildContext context, Widget? child) {
    final content = chatState.currentStreamingContent;
    if (content.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [TypingDots()]),
      );
    }
    final thinking = chatState.currentThinkingContent;
    return MessageBubble(
      content: content,
      thinkingContent: thinking.isEmpty ? null : thinking,
      isUser: false,
      model: chatState.responseModel,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      isStreaming: true,
    );
  }
}
