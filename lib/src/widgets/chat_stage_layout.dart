import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keeps the conversation in one column as the editor and keyboard change size.
class ChatStageLayout extends StatelessWidget {
  const ChatStageLayout({
    super.key,
    required this.stage,
    required this.controls,
    this.history,
    this.typingActions,
    required this.stageOnly,
  });

  final Widget stage;
  final Widget controls;
  final Widget? history;
  final Widget? typingActions;
  final bool stageOnly;

  // The inline platform view is usually shown smaller than its backing canvas.
  // Keep the native buffers bounded on high-density displays and let the full
  // stage use the available resolution for close-ups.
  static const maxInlineAndroidEdge = 1280.0;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        // The original Live2D projection used the entire Scaffold body.
        // Only the viewport changes when the transcript or editor expands.
        final stageSize = box.biggest;
        var canvas = stageSize;
        if (!stageOnly &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android) {
          final edge = canvas.longestSide * pixelRatio;
          if (edge > maxInlineAndroidEdge) {
            canvas *= maxInlineAndroidEdge / edge;
          }
        }
        return Padding(
          padding: EdgeInsets.only(
            bottom: stageOnly ? 0 : math.min(keyboard, box.maxHeight),
          ),
          child: CustomMultiChildLayout(
            delegate: _ConversationLayout(stageOnly, keyboard),
            children: [
              LayoutId(
                id: _Region.avatar,
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, viewport) => TickerMode(
                      enabled: viewport.maxHeight > 0 && viewport.maxWidth > 0,
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: stageSize.width,
                        maxWidth: stageSize.width,
                        minHeight: stageSize.height,
                        maxHeight: stageSize.height,
                        child: FittedBox(
                          child: SizedBox.fromSize(size: canvas, child: stage),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (history != null)
                LayoutId(
                  id: _Region.history,
                  child: SafeArea(top: false, bottom: false, child: history!),
                ),
              LayoutId(
                id: _Region.controls,
                child: SingleChildScrollView(
                  primary: false,
                  reverse: true,
                  child: SafeArea(top: false, bottom: false, child: controls),
                ),
              ),
              if (typingActions != null)
                LayoutId(
                  id: _Region.actions,
                  child: SafeArea(bottom: false, child: typingActions!),
                ),
            ],
          ),
        );
      },
    );
  }
}

enum _Region { avatar, history, controls, actions }

class _ConversationLayout extends MultiChildLayoutDelegate {
  _ConversationLayout(this.stageOnly, this.keyboard);

  final bool stageOnly;
  final double keyboard;

  @override
  void performLayout(Size size) {
    final hasHistory = hasChild(_Region.history);
    // Measure actual text and safe-area padding. Excess captions and errors
    // scroll above the editor, which stays at the bottom of this viewport.
    final maxControls = stageOnly
        ? size.height
        : math.min(size.height, math.max(72.0, size.height * .55));
    final controls = layoutChild(
      _Region.controls,
      BoxConstraints.tightFor(
        width: size.width,
      ).copyWith(maxHeight: maxControls),
    );
    final controlsTop = size.height - controls.height;
    positionChild(_Region.controls, Offset(0, controlsTop));

    var stageHeight = stageOnly ? size.height : controlsTop;
    if (hasHistory) {
      // Give short windows room for both the transcript header and messages.
      var historyHeight = math.max(
        controlsTop * .5,
        math.min(controlsTop, (controlsTop * .72).clamp(96.0, 144.0)),
      );
      if (keyboard > 0 && size.width < size.height + keyboard) {
        // Keep more of the original portrait stage visible while typing.
        // Leave space for the transcript header and a scrollable message area.
        final preferredStage = (size.height + keyboard) * .4;
        historyHeight = math.min(
          historyHeight,
          math.max(80.0, controlsTop - preferredStage),
        );
      }
      stageHeight = controlsTop - historyHeight;
      layoutChild(
        _Region.history,
        BoxConstraints.tight(Size(size.width, historyHeight)),
      );
      positionChild(_Region.history, Offset(0, stageHeight));
    }
    layoutChild(
      _Region.avatar,
      BoxConstraints.tight(Size(size.width, stageHeight)),
    );
    positionChild(_Region.avatar, Offset.zero);
    if (hasChild(_Region.actions)) {
      layoutChild(
        _Region.actions,
        BoxConstraints.tightFor(
          width: size.width,
        ).copyWith(maxHeight: stageHeight),
      );
      positionChild(_Region.actions, Offset.zero);
    }
  }

  @override
  bool shouldRelayout(_ConversationLayout oldDelegate) =>
      stageOnly != oldDelegate.stageOnly || keyboard != oldDelegate.keyboard;
}
