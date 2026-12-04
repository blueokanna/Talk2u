import 'package:flutter/material.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/rendering/motion_policy.dart';
import 'package:talk2u/src/theme/app_motion.dart';
import 'package:talk2u/src/theme/app_shapes.dart';

/// The composer at the bottom of the chat.
///
/// A single Material 3 surface groups voice, text and send actions. The outline
/// follows focus without rebuilding the text field, and the composer stays at a
/// readable width on desktop while retaining comfortable mobile tap targets.
class ChatInput extends StatefulWidget {
  final bool isStreaming;
  final ValueChanged<String> onSend;
  final VoidCallback? onStop;
  final VoidCallback? onVoiceInput;
  final bool isListening;
  final bool voiceEnabled;
  final String? voiceTooltip;
  final bool allowVoiceDuringStreaming;
  final String dictatedText;
  final int maxLines;

  const ChatInput({
    super.key,
    required this.isStreaming,
    required this.onSend,
    this.onStop,
    this.onVoiceInput,
    this.isListening = false,
    this.voiceEnabled = false,
    this.voiceTooltip,
    this.allowVoiceDuringStreaming = false,
    this.dictatedText = '',
    this.maxLines = 5,
  }) : assert(maxLines > 0);

  @override
  State<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends State<ChatInput> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChanged);
  }

  void _handleTextChanged() {
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
  }

  @override
  void didUpdateWidget(covariant ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dictatedText.isNotEmpty &&
        widget.dictatedText != oldWidget.dictatedText) {
      _controller.value = TextEditingValue(
        text: widget.dictatedText,
        selection: TextSelection.collapsed(offset: widget.dictatedText.length),
      );
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleTextChanged)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleSend() {
    final text = _controller.text.trim();
    if (text.isEmpty || widget.isStreaming) return;
    widget.onSend(text);
    _controller.clear();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        minimum: keyboard
            ? const EdgeInsets.fromLTRB(6, 0, 6, 4)
            : const EdgeInsets.fromLTRB(12, 2, 12, 8),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: ListenableBuilder(
              listenable: _focusNode,
              builder: (context, child) => Material(
                color: theme.colorScheme.surfaceContainerLow,
                shape: AppShapes.surface.copyWith(
                  side: BorderSide(
                    color: _focusNode.hasFocus
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                animationDuration: AppMotionPolicy.of(
                  context,
                ).duration(AppMotion.tap),
                child: child,
              ),
              child: Padding(
                padding: EdgeInsets.all(keyboard ? 3 : 6),
                child: LayoutBuilder(
                  builder: (context, space) {
                    final narrow = space.maxWidth < 230;
                    return Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Padding(
                          padding: narrow
                              ? const EdgeInsets.only(bottom: 48)
                              : const EdgeInsets.symmetric(horizontal: 52),
                          child: TextField(
                            controller: _controller,
                            focusNode: _focusNode,
                            maxLines: widget.maxLines,
                            minLines: 1,
                            textInputAction: TextInputAction.newline,
                            onSubmitted: (_) => _handleSend(),
                            style: theme.textTheme.bodyMedium,
                            decoration: InputDecoration(
                              hintText: widget.isStreaming
                                  ? strings.aiResponding
                                  : strings.messageHint,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          bottom: 0,
                          child: IconButton(
                            tooltip:
                                widget.voiceTooltip ??
                                (widget.voiceEnabled
                                    ? strings.offlineVoiceInput
                                    : strings.offlineVoiceUnavailable),
                            onPressed:
                                widget.voiceEnabled &&
                                    (!widget.isStreaming ||
                                        widget.allowVoiceDuringStreaming)
                                ? widget.onVoiceInput
                                : null,
                            icon: Icon(
                              widget.isListening
                                  ? Icons.mic
                                  : Icons.mic_none_outlined,
                              color: widget.isListening
                                  ? theme.colorScheme.error
                                  : null,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: IconButton.filled(
                            tooltip: widget.isStreaming
                                ? strings.stopGenerating
                                : strings.send,
                            onPressed: widget.isStreaming
                                ? widget.onStop
                                : (_hasText ? _handleSend : null),
                            icon: Icon(
                              widget.isStreaming
                                  ? Icons.stop_rounded
                                  : Icons.arrow_upward_rounded,
                              size: 22,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: widget.isStreaming
                                  ? theme.colorScheme.errorContainer
                                  : theme.colorScheme.primary,
                              foregroundColor: widget.isStreaming
                                  ? theme.colorScheme.onErrorContainer
                                  : theme.colorScheme.onPrimary,
                              disabledBackgroundColor: theme
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.12),
                              disabledForegroundColor: theme
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.38),
                              minimumSize: const Size(48, 48),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
