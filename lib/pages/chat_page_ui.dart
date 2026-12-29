part of 'chat_page.dart';

// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member

extension _ChatPageUiExt on _ChatPageState {
  /// Scrolls the chat list to the bottom-most message immediately when the
  /// keyboard opens, keeping the input area and latest message visible.
  /// Goes through the position directly (not the controller) so it is not
  /// swallowed by the keyboard-session scroll suppression.
  void _scrollToBottom() {
    if (_chatScrollController.hasClients) {
      _chatScrollController.position.jumpTo(
        _chatScrollController.position.maxScrollExtent,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_chatScrollController.hasClients) {
          _scrollToBottom();
        }
      });
    }
  }

  /// Current soft-keyboard inset in logical pixels, read from the VIEW
  /// (fresh) instead of the inherited [MediaQuery] (which can be one frame
  /// behind inside focus callbacks).
  double _currentKeyboardInset() {
    final view = View.of(context);
    return view.viewInsets.bottom / view.devicePixelRatio;
  }

  // Keep the live turn in place while reading expanded rows or selecting text.
  bool _onProcessExpansion(String messageId) {
    if (messageId == _streamingMsgId) _keptOpenTurnId = _streamingMsgId;
    // Following each expansion frame would scroll the tapped header
    // and the start of the revealed content out of view.
    _pendingContentGrowthFollow = false;
    if (_autoScrollEnabled) setState(() => _autoScrollEnabled = false);
    return true;
  }

  /// Tracks user drags on the chat list via scroll notifications. Only the
  /// drag-initiating [ScrollStartNotification] carries [dragDetails]; a
  /// fling's ballistic phase and every programmatic scroll (animateTo /
  /// jumpTo — the chat library's own keyboard handling, this page's
  /// keyboard-follow scroll) carry null and are ignored. [_userIsDragging]
  /// (instant, for the content-growth follow) stays true until the scroll
  /// ends.
  bool _onChatScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _userIsDragging = true;
        // A drag takes control away from a content-growth follow that was
        // waiting for a programmatic animation to settle.
        _pendingContentGrowthFollow = false;
      } else {
        _userIsDragging = false;
      }
    } else if (notification is ScrollEndNotification) {
      _userIsDragging = false;
    } else if (notification is UserScrollNotification) {
      if (notification.depth == 0 &&
          notification.direction == ScrollDirection.forward &&
          _streamingMsgId != null) {
        _keptOpenTurnId = _streamingMsgId;
      }
      if (notification.direction != ScrollDirection.idle) {
        // Wheel and other user scrolls do not carry dragDetails on the
        // ScrollStartNotification. They still take control from a pending
        // follow, which was retained across a programmatic animation.
        _pendingContentGrowthFollow = false;
      }
      if (notification.direction == ScrollDirection.forward &&
          notification.metrics.pixels <= 4.0 &&
          !_hasMoreMessages &&
          !_isLoadingMore) {
        // 用户在顶部继续向下拖动（滚向顶部方向，像素不再变化时
        // _onChatScroll 收不到回调）且没有更早的历史消息：
        // 提示"没有更多内容了"。metrics 判定防止在列表中部滚动时
        // 过早置位（提示会瞬间把内容下推 ~40px）。
        _markNoMoreMessagesReached();
      }
    }
    return false;
  }

  /// Ends the keyboard scroll session: the library's scrolls are
  /// un-swallowed and the session flags are reset. The list itself is NOT
  /// moved on dismiss — the user asked for no keyboard scroll at all —
  /// but the viewport growing back shrinks maxScrollExtent, so an offset
  /// left past it (e.g. the user scrolled to the bottom while the
  /// keyboard was up) would hang with blank space below; that overflow is
  /// snapped back with a single instant correction.
  void _restoreScrollPositionAfterKeyboard() {
    _keyboardFollowUpPending = false;
    _chatScrollController.swallowScrolls = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_chatScrollController.hasClients) return;
      final pos = _chatScrollController.position;
      final max = pos.maxScrollExtent;
      if (pos.pixels > max + 0.5) pos.jumpTo(max);
    });
  }

  /// Follows content growth while auto-scroll is engaged, mirroring the
  /// reasoning panel's button behavior: once the user is following (at the
  /// bottom, or just tapped the scroll-to-bottom button), the list must
  /// keep its bottom edge pinned to the newest content.
  ///
  /// [ScrollMetricsNotification] is dispatched — via a microtask, after the
  /// frame in which the metrics changed — whenever ANY scroll metric moves,
  /// pixels included. Three cases reach this hook:
  ///  1. Content growth (streaming message, mermaid auto-fit, image load):
  ///     `controller.updateMessage` never triggers the library's
  ///     insert-follow, so growth silently strands the viewport above the
  ///     true bottom unless something re-scrolls.
  ///  2. The sliver correcting its unbuilt-tail extent estimate after a
  ///     jump: the scroll-to-bottom button's `jumpTo(maxScrollExtent)`
  ///     lands short when the tail is unbuilt, and only the estimate
  ///     corrections converge it to the true bottom.
  ///  3. Anything else — ordinary scrolls (pixels moving), viewport-only
  ///     changes (composer growing, window resize): ignored. A user
  ///     scrolling up, even one stopping within the 80px at-bottom window,
  ///     must never be yanked back.
  ///
  /// The cases are told apart by the CONTENT extent (maxScrollExtent +
  /// viewportDimension — the list's total content height): cases 1 and 2
  /// strictly grow it, case 3 leaves it unchanged. User drags and
  /// keyboard-session scrolls are ignored because they steer the list
  /// themselves. A non-user animation can consume the growth notification;
  /// that case retains a pending follow and retries after the activity ends.
  ///
  /// (The keyboard-dismiss restore used to run an animation guarded by a
  /// "restoring" flag here; the per-frame keyboard pinning that introduced
  /// it was reverted — the restore is a single jump now, which the
  /// auto-scroll state bookkeeping already tolerates.)
  ///
  /// The extent record is updated on every notification — it tracks the
  /// LAST OBSERVED extent, so a content shrink (message removed, a reload
  /// landing on a shorter list, an estimate correction down) re-arms the
  /// gate instead of permanently suppressing the follow — while the strict
  /// growth comparison keeps pixels-only and viewport-only notifications
  /// inert. Since a later pixels-only notification cannot rediscover growth
  /// consumed during an animation, that case uses the pending retry above.
  ///
  /// The jump runs in a post-frame callback so it targets the final
  /// post-layout extent and coalesces to at most one jump per frame. Within
  /// the 80px "at bottom" window used by [_onChatScroll] a growth snaps to
  /// the exact bottom — the same semantics as the reasoning panel's 50px
  /// window.
  void _followContentGrowth() {
    if (_pendingInitialScrollAdjustment) return;
    // While a keyboard session is open the list is being scrolled by the
    // keyboard-appear animation and its follow-up; the lazy list building
    // the lower messages during that scroll makes maxScrollExtent grow,
    // and an instant jump here read as a sudden far "hop" on device. The
    // keyboard session's own follow-up closes the gap smoothly instead.
    if (_keyboardFollowUpPending) return;
    if (!_chatScrollController.hasClients) return;
    final pos = _chatScrollController.position;
    final contentExtent = pos.maxScrollExtent + pos.viewportDimension;
    final previous = _lastFollowContentExtent;
    _lastFollowContentExtent = contentExtent;
    if (previous != null && contentExtent <= previous) return;
    if (!_autoScrollEnabled || _userIsDragging) {
      _pendingContentGrowthFollow = false;
      return;
    }
    _pendingContentGrowthFollow = true;
    _scheduleContentGrowthFollowRetry();
  }

  /// Retries a consumed content-growth follow once the current non-user
  /// scroll activity settles. While scrolling, each metrics notification
  /// updates [_lastFollowContentExtent], so relying on another extent
  /// increase would lose the original follow request.
  void _scheduleContentGrowthFollowRetry() {
    if (!mounted || _contentGrowthFollowRetryScheduled) return;
    _contentGrowthFollowRetryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _contentGrowthFollowRetryScheduled = false;
      if (!mounted || !_pendingContentGrowthFollow) return;
      if (_pendingInitialScrollAdjustment ||
          _keyboardFollowUpPending ||
          !_autoScrollEnabled ||
          _userIsDragging ||
          !_chatScrollController.hasClients) {
        _pendingContentGrowthFollow = false;
        return;
      }
      final pos = _chatScrollController.position;
      if (pos.isScrollingNotifier.value) {
        _scheduleContentGrowthFollowRetry();
        return;
      }
      _pendingContentGrowthFollow = false;
      final target = pos.maxScrollExtent;
      if ((pos.pixels - target).abs() < 1) return;
      _chatScrollController.jumpTo(target);
    });
  }

  /// Handles chat list scroll events to track auto-scroll state.
  ///
  /// The overlay buttons' visibility is NOT touched here: [ChatOverlayButtons]
  /// owns it (recomputed from the current metrics on scroll events, keyboard
  /// metrics changes and the page's ScrollMetricsNotification ticks), so a
  /// button flip rebuilds only the small overlay subtree instead of the
  /// whole message list. This path only tracks the auto-scroll flag the
  /// list needs (shouldScrollToEndWhenAtBottom) and the no-more-messages
  /// hint.
  void _onChatScroll() {
    // While the initial positioning pass runs the list is hidden and all
    // scroll events are programmatic — skip auto-scroll/button bookkeeping
    // so the pass isn't disturbed.
    if (_pendingInitialScrollAdjustment) return;
    if (!_chatScrollController.hasClients) return;
    final maxScroll = _chatScrollController.position.maxScrollExtent;
    final currentScroll = _chatScrollController.position.pixels;
    final isAtBottom =
        (maxScroll - currentScroll) <= _ChatPageState._atBottomWindowPx;

    // 用户滚动到顶部且没有更早的历史消息：提示"没有更多内容了"。
    // 仅在用户滚动活动期间（拖动或惯性滚动）判定——程序化跳转
    // （进场定位、锚点校正、键盘恢复等）以及进场定位完成时的直接
    // 回调不会误触发，短对话进场时不会闪现提示。
    if (currentScroll <= 4.0 &&
        !_hasMoreMessages &&
        !_isLoadingMore &&
        _chatScrollController.position.isScrollingNotifier.value) {
      _markNoMoreMessagesReached();
    }

    if (isAtBottom) {
      // At bottom — user sees latest messages: enable auto-scroll so new
      // messages automatically keep them at the bottom.
      if (!_autoScrollEnabled && _readingSelections.isEmpty) {
        setState(() {
          if (_chatScrollController.hasClients &&
              _chatScrollController.position.maxScrollExtent > 0) {
            _autoScrollEnabled = true;
          }
        });
      }
    } else {
      // Content growth can move the old animation target outside the
      // at-bottom window before the deferred follow runs. Keep the auto
      // scroll intent captured by that growth until the non-user activity
      // settles; drag and wheel notifications clear the pending request.
      if (_pendingContentGrowthFollow &&
          _chatScrollController.position.isScrollingNotifier.value &&
          !_userIsDragging) {
        return;
      }
      // Scrolled up — disable auto-scroll.
      if (_autoScrollEnabled) {
        setState(() => _autoScrollEnabled = false);
      }
    }
  }

  /// Called when the user taps the scroll-to-bottom button.
  /// Enables auto-scroll and scrolls to the bottom. The button's own
  /// visibility hides itself via its scroll listener (the jump lands at
  /// the bottom).
  void _onScrollToBottomTap() {
    _scrollToBottom();
    setState(() {
      _autoScrollEnabled = true;
    });
  }

  /// Maximum number of frames the initial positioning pass may consume
  /// before giving up (defensive against pathological layouts).
  static const int _maxInitialAdjustSteps = 120;

  /// Consecutive frames the pass spends chasing a growing bottom
  /// (maxScrollExtent moving) before giving up and stepping up anyway —
  /// bounds how long a fast background stream can keep the list hidden.
  static const int _maxInitialAdjustChaseFrames = 30;

  /// Schedules the next frame of the initial positioning pass. At most one
  /// step runs per frame.
  void _scheduleInitialAdjustStep() {
    if (!mounted || _initialAdjustStepScheduled) return;
    _initialAdjustStepScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialAdjustStepScheduled = false;
      if (!mounted) return;
      if (_pendingInitialScrollAdjustment) _initialAdjustStep();
    });
  }

  /// One frame of the initial positioning pass, run while the list is
  /// hidden (offstage).
  ///
  /// A freshly loaded list starts at the top, so the last user message is
  /// usually not laid out yet. Each step jumps toward the bottom (where the
  /// latest messages live) until the last user message has a render box,
  /// then jumps to the resolved target — the top of that message, or the
  /// bottom when the remaining content fits in one viewport.
  ///
  /// Wrapped in try/catch: if a step ever throws, the pass must still
  /// terminate and reveal the list — a permanently hidden chat is worse
  /// than any wrong landing position.
  void _initialAdjustStep() {
    try {
      _initialAdjustStepInner();
    } catch (e, s) {
      debugPrint('[ChatPage] initial scroll adjustment failed: $e\n$s');
      _finishInitialScrollAdjustment();
    }
  }

  void _initialAdjustStepInner() {
    final c = _chatScrollController;
    if (!c.hasClients) {
      // List not attached yet — retry on the next frame.
      if (++_initialAdjustStepsTaken <= _maxInitialAdjustSteps) {
        _scheduleInitialAdjustStep();
      } else {
        _finishInitialScrollAdjustment();
      }
      return;
    }
    final pos = c.position;
    final maxExtent = pos.maxScrollExtent;
    if (maxExtent <= 0) {
      // Nothing scrollable — no positioning needed.
      _finishInitialScrollAdjustment();
      return;
    }

    final lastUserMsgId = _lastUserMessageId();
    if (lastUserMsgId == null) {
      // Conversation has no user message — settle at the true bottom.
      _settleAtBottomAndFinish();
      return;
    }
    // The target message must be in the chat controller (only the last
    // _pageSize messages are loaded into it). If it isn't, it can never be
    // laid out — settle at the true bottom.
    final targetInController =
        _controller?.messages.any((m) => m.id == lastUserMsgId) ?? false;
    if (!targetInController) {
      _settleAtBottomAndFinish();
      return;
    }
    final box = _messageKeys[lastUserMsgId]?.currentContext?.findRenderObject()
        as RenderBox?;
    if (box == null || !box.attached) {
      // Target message not laid out yet. First land at the bottom; while
      // maxScrollExtent is still moving (the sliver estimates it from the
      // built children, so jumping down grows it toward the true value —
      // or a background stream is growing the content), keep re-jumping
      // down. Once the bottom is stable, step UP one viewport per frame
      // until the target message is built. The chase cap makes the pass
      // give up on a fast-growing stream and step up anyway.
      if (++_initialAdjustStepsTaken > _maxInitialAdjustSteps) {
        _finishAtBottom();
        return;
      }
      final double next;
      if (pos.pixels < maxExtent - 1.0) {
        if (++_initialAdjustChaseFrames > _maxInitialAdjustChaseFrames) {
          _initialAdjustChaseFrames = 0;
          next = (pos.pixels - pos.viewportDimension).clamp(0.0, maxExtent);
          if (next >= pos.pixels - 1.0) {
            _finishAtBottom();
            return;
          }
        } else {
          next = maxExtent;
        }
      } else {
        _initialAdjustChaseFrames = 0;
        next = (pos.pixels - pos.viewportDimension).clamp(0.0, maxExtent);
        if (next >= pos.pixels - 1.0) {
          // No progress possible (degenerate viewport) — settle at the
          // bottom.
          _finishAtBottom();
          return;
        }
      }
      c.jumpTo(next);
      _scheduleInitialAdjustStep();
      return;
    }

    // Target message is laid out — resolve the exact scroll offset.
    final viewportBox =
        pos.context.notificationContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null) {
      _finishAtBottom();
      return;
    }
    final targetTop = box.localToGlobal(Offset.zero).dy -
        viewportBox.localToGlobal(Offset.zero).dy +
        pos.pixels;
    // Measure the tail from the LAST message's render box (when it is
    // built, the geometry is exact — unlike maxScrollExtent, which the
    // sliver can only estimate while its last child is unbuilt).
    final lastMessageId = _controller?.messages.isNotEmpty == true
        ? _controller!.messages.last.id
        : null;
    final lastBox = lastMessageId == null
        ? null
        : _messageKeys[lastMessageId]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (lastBox == null || !lastBox.attached) {
      // Tail not measurable (e.g. the last message is a streaming
      // placeholder without a key) — assume it does not fit and show the
      // last user message at the top. targetTop is measured from a built
      // box, so it is in-range by construction; the viewport clamps at
      // layout if the estimated maxScrollExtent ever disagrees.
      c.jumpTo(targetTop);
      _finishInitialScrollAdjustment();
      return;
    }
    final tailBottom = lastBox.localToGlobal(Offset.zero).dy -
        viewportBox.localToGlobal(Offset.zero).dy +
        pos.pixels +
        lastBox.size.height;
    final target = resolveInitialChatScrollTarget(
      lastUserMessageTop: targetTop,
      tailBottom: tailBottom,
      maxScrollExtent: maxExtent,
      viewportDimension: pos.viewportDimension,
    );
    c.jumpTo(target);
    _finishInitialScrollAdjustment();
  }

  /// Settles at the TRUE bottom: while maxScrollExtent is still moving
  /// (the sliver estimates it from the built children — jumping down grows
  /// it toward the true value), keep re-jumping down; once it stabilizes,
  /// finish the pass at the exact bottom. Used when no meaningful target
  /// can be positioned (no user message, or the target is older than the
  /// loaded controller window).
  void _settleAtBottomAndFinish() {
    final c = _chatScrollController;
    if (!c.hasClients) {
      _finishInitialScrollAdjustment();
      return;
    }
    final pos = c.position;
    if (pos.maxScrollExtent <= 0) {
      _finishInitialScrollAdjustment();
      return;
    }
    if (pos.pixels < pos.maxScrollExtent - 1.0) {
      if (++_initialAdjustStepsTaken > _maxInitialAdjustSteps) {
        _finishInitialScrollAdjustment();
        return;
      }
      c.jumpTo(pos.maxScrollExtent);
      _scheduleInitialAdjustStep();
      return;
    }
    _finishInitialScrollAdjustment();
  }

  /// Gives up the pass at the current bottom position and makes the list
  /// visible.
  void _finishAtBottom() {
    final c = _chatScrollController;
    if (c.hasClients && c.position.maxScrollExtent > 0) {
      c.jumpTo(c.position.maxScrollExtent);
    }
    _finishInitialScrollAdjustment();
  }

  /// Completes the initial positioning pass and makes the list visible.
  void _finishInitialScrollAdjustment() {
    _pendingInitialScrollAdjustment = false;
    _initialAdjustStepsTaken = 0;
    _initialAdjustChaseFrames = 0;
    _initialAdjustStepScheduled = false;
    // Re-run the normal scroll bookkeeping once against the settled
    // position: at the bottom it re-enables auto-scroll. (The overlay
    // buttons' visibility is recomputed by ChatOverlayButtons on the same
    // final jump's scroll events and the reveal frame's metrics
    // notifications.)
    _onChatScroll();
    if (mounted) setState(() {});
  }

  /// ID of the last user message in [_history], or null when the
  /// conversation has no user messages.
  String? _lastUserMessageId() {
    for (var i = _history.length - 1; i >= 0; i--) {
      if (_history[i].role == 'user') return _history[i].id;
    }
    return null;
  }

  void _showJsonInspection(String msgId) {
    final chatMsg = _history.where((m) => m.id == msgId).firstOrNull;
    if (chatMsg == null) return;

    showJsonInspectionDialog(
      context: context,
      rawRequest: chatMsg.rawRequest,
      rawResponse: chatMsg.rawResponse,
    );
  }

  /// 上下文统计行：显示实际 context（API usage）、使用比例、累计花费。
  ///
  /// 与上下文统计一致的三项：
  /// - context：最近一次请求的实际输入 token 数（来自 API usage，不估算）
  /// - 使用比例：context / 模型上下文窗口（模型页"上下文长度"）
  /// - 花费：按模型价格累计的美元
  Widget _buildContextStatusLine(String convId) {
    final conv = ref
        .watch(conversationsProvider)
        .where((c) => c.id == convId)
        .firstOrNull;
    final modelContext =
        (_adapter.modelConfig?.typeConfig['context'] as num?)?.toInt();
    final inputTokens = conv?.lastInputTokens;
    final cost = conv?.totalCost ?? 0;
    final cs = Theme.of(context).colorScheme;

    final parts = <String>[];
    if (inputTokens != null) {
      parts.add('ctx ${formatTokenCount(inputTokens)}');
      if (modelContext != null && modelContext > 0) {
        final pct = (inputTokens / modelContext * 100);
        parts.add('${pct.toStringAsFixed(pct >= 10 ? 0 : 1)}%');
      }
    }
    parts.add('\$${formatCost(cost)}');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        parts.join(' · '),
        style: TextStyle(
          fontSize: 11,
          fontFamily: 'monospace',
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  /// 上下文压缩 banner：对话被压缩过时显示，点击可展开摘要预览。
  Widget _buildCompactionBanner(String convId) {
    final conv = ref
        .watch(conversationsProvider)
        .where((c) => c.id == convId)
        .firstOrNull;
    final summary = conv?.contextSummary;
    if (summary == null || summary.isEmpty) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.tertiaryContainer.withValues(alpha: 0.4),
      child: InkWell(
        onTap: () =>
            setState(() => _showCompactionSummary = !_showCompactionSummary),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.compress, size: 14, color: cs.tertiary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      (_showCompactionSummary
                          ? AppLocalizations.of(context)!
                              .chatCompactionCollapsed
                          : AppLocalizations.of(context)!
                              .chatCompactionExpanded),
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showCompactionSummary) ...[
                const SizedBox(height: 4),
                SelectableText(
                  summary,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: cs.onTertiaryContainer.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _showErrorDetailDialog(
    BuildContext context,
    String messageId, {
    String? fallbackErrorText,
  }) {
    final chatMsg = _history.where((m) => m.id == messageId).firstOrNull;
    if (chatMsg == null) return;

    showDataDetailDialog(
      context: context,
      rawRequest: chatMsg.rawRequest,
      rawResponse: chatMsg.rawResponse ??
          (fallbackErrorText == null
              ? null
              : {'error': fallbackErrorText}),
    );
  }

  /// Shows a dialog with raw HTTP request/response data for the given message.
  void _showRawDataDialog(BuildContext context, String messageId) {
    _showErrorDetailDialog(context, messageId);
  }

  /// Top bar with title, temporary-conversation toggle and search toggle.
  Widget _buildTopBar(
      {required bool wide,
      required String title,
      Conversation? conversation,
      required bool showAssistant,
      Assistant? assistant}) {
    final cs = Theme.of(context).colorScheme;
    final temporaryDuration = ref.watch(temporaryConversationDurationProvider);
    final isTemporary = conversation?.isTemporary ?? false;
    final wasTemporary = conversation == null
        ? null
        : _lastTemporaryModeByConversation[conversation.id];
    if (conversation != null) {
      _lastTemporaryModeByConversation[conversation.id] = isTemporary;
    }
    final activatedTemporary = isTemporary && wasTemporary == false;
    final temporaryExpiresAt =
        isTemporary ? conversation!.temporaryExpiresAt : null;
    final temporaryPausedRemaining =
        isTemporary ? conversation!.temporaryPausedRemainingMilliseconds : null;
    final l = AppLocalizations.of(context)!;
    final divider = SizedBox(
        height: 18,
        child: VerticalDivider(
            width: 1,
            thickness: .7,
            color: cs.outlineVariant.withValues(alpha: .7)));
    Widget pill(Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
                color: cs.shadow.withValues(alpha: .09),
                blurRadius: 10,
                offset: const Offset(0, 3))
          ],
        ),
        child: Material(
            color: cs.brightness == Brightness.light
                ? cs.surfaceContainerLowest
                : cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            child: child));
    void revealTitle(BuildContext anchor) {
      final box = anchor.findRenderObject() as RenderBox;
      final overlayOwner =
          Navigator.of(context, rootNavigator: true).overlay!.context;
      final overlay = overlayOwner.findRenderObject() as RenderBox;
      final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
      final center = origin.dx + box.size.width / 2;
      final extra = overlay.size.width - 28 - 460;
      final alignment = extra > 0
          ? ((2 * center - overlay.size.width) / extra).clamp(-1.0, 1.0)
          : 0.0;
      final top = origin.dy +
          box.size.height -
          MediaQuery.paddingOf(overlayOwner).top +
          14;
      showDialog<void>(
          context: context,
          barrierColor: cs.scrim.withValues(alpha: .12),
          builder: (ctx) => AlertDialog(
                  scrollable: true,
                  alignment: Alignment(alignment, -1),
                  constraints: const BoxConstraints.tightFor(width: 460),
                  backgroundColor: cs.brightness == Brightness.light
                      ? cs.surfaceContainerLowest
                      : cs.surfaceContainerHigh,
                  surfaceTintColor: Colors.transparent,
                  insetPadding: EdgeInsets.fromLTRB(
                      14, top.clamp(0.0, overlay.size.height / 4), 14, 12),
                  contentPadding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(title,
                        textAlign: TextAlign.center,
                        style: Theme.of(ctx)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    if (showAssistant && assistant != null) ...[
                      const SizedBox(height: 10),
                      Text('${assistant.emoji} ${assistant.name}',
                          style: Theme.of(ctx)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                          textAlign: TextAlign.center),
                    ]
                  ]),
                  actions: [
                    if (conversation != null)
                      TextButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showRenameConversationDialog(conversation);
                          },
                          icon: const Icon(Icons.edit_outlined),
                          label: ConstrainedText(l.chatEditConversationTitle,
                              maxLines: 1)),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: ConstrainedText(l.actionClose, maxLines: 1))
                  ]));
    }

    // A moving title distracts from reading the conversation. Deliberately
    // exempt this single line from ConstrainedText's marquee. Tap/click
    // expands the full title; desktop hover also reveals it without a click.
    final titleWidget = Tooltip(
        message: title,
        triggerMode: TooltipTriggerMode.manual,
        child: Builder(
            builder: (anchor) => InkWell(
                key: const ValueKey('chat-title'),
                onTap: () => revealTitle(anchor),
                onLongPress: () =>
                    setState(() => _developerMode = !_developerMode),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  if (showAssistant && assistant != null)
                    ConstrainedText('${assistant.emoji} ${assistant.name}',
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: cs.onSurfaceVariant)),
                ]))));
    // A drawer adds a local history entry, not another chat route.
    final back = ModalRoute.of(context)?.impliesAppBarDismissal == true;
    final newTopic = IconButton(
        icon: const Icon(CupertinoIcons.square_pencil),
        tooltip: l.topicSelectionNewTopic,
        onPressed: () => _newTopic(assistant));
    void toggleTemporary() {
      if (conversation != null) {
        ref
            .read(conversationsProvider.notifier)
            .toggleTemporary(
              conversation.id,
              conversationVisible: ChatTabVisibility.of(context) &&
                  RootRouteVisibilityScope.of(context) && _appIsResumed,
            );
      }
    }
    final temporaryIcon = SvgPicture.asset(
      'assets/icons/phosphor/detective_${isTemporary ? 'fill' : 'regular'}.svg',
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(cs.primary, BlendMode.srcIn),
      excludeFromSemantics: true,
    );

    final left = pill(Row(mainAxisSize: MainAxisSize.min, children: [
      if (back)
        IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: l.actionBack,
            onPressed: () => Navigator.pop(context)),
      if (wide)
        Semantics(
          expanded: _railVisible,
          child: IconButton(
            key: const ValueKey('chat-toggle-rail'),
            icon: const Icon(CupertinoIcons.person_crop_circle),
            isSelected: _railVisible,
            tooltip: l.chatAssistants,
            onPressed: () => setState(() => _railVisible = !_railVisible),
          ),
        ),
      IconButton(
          isSelected: wide ? _topicsVisible : null,
          icon: const Icon(Icons.menu),
          tooltip: l.chatTopics,
          onPressed: _toggleNavigation),
      if (!wide) ...[divider, newTopic],
    ]));
    final status =
        conversation == null ? null : _buildContextStatusLine(conversation.id);
    final right = pill(Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        key: const ValueKey('chat-temporary-toggle'),
        isSelected: isTemporary,
        icon: temporaryIcon,
        tooltip: isTemporary ? l.conversationKeep : l.conversationTemporary,
        onPressed: conversation == null ? null : toggleTemporary,
      ),
      if (wide) newTopic,
      divider,
      if (conversation == null)
        PopupMenuButton<String>(
          key: const ValueKey('chat-more'),
          tooltip: l.assistantMoreActions,
          iconColor: cs.primary,
          icon: const Icon(Icons.more_horiz),
          onSelected: (action) {
            if (action == 'search') {
              setState(() {
                _isSearching = true;
                _searchMode = SearchMode.current;
              });
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem<String>(
              value: 'search',
              child: Row(children: [
                const Icon(Icons.search, size: 20),
                const SizedBox(width: 12),
                Flexible(child: ConstrainedText(l.chatSearchMessages,
                    maxLines: 1)),
              ]),
            ),
          ],
        )
      else
        IconButton(
          key: const ValueKey('chat-more'),
          tooltip: l.assistantMoreActions,
          icon: const Icon(Icons.more_horiz, size: 24),
          onPressed: () => showContextualActionMenu(
                  context: context,
                  title: l.chatManageTopics,
                  status: status,
                  actions: [
                    ContextualAction(
                      icon: Icons.search,
                      label: l.chatSearchMessages,
                      onPressed: () => setState(() {
                        _isSearching = true;
                        _searchMode = SearchMode.current;
                      }),
                    ),
                    ContextualAction(
                      icon: Icons.edit_outlined,
                      label: l.chatEditConversationTitle,
                      onPressed: () => _showRenameConversationDialog(conversation),
                    ),
                    ContextualAction(
                      icon: conversation.isPinned
                          ? Icons.push_pin_outlined
                          : Icons.push_pin,
                      label: conversation.isPinned
                          ? l.conversationUnpin
                          : l.conversationPin,
                      onPressed: () => ref
                          .read(conversationsProvider.notifier)
                          .togglePin(conversation.id),
                    ),
                    ContextualAction(
                      icon: Icons.delete_outline,
                      label: l.actionDelete,
                      destructive: true,
                      onPressed: () => _confirmDeleteConversation(conversation),
                    ),
                  ],
                ),
        ),
    ]));
    return IconButtonTheme(
        data: IconButtonThemeData(
            style: IconButton.styleFrom(
                foregroundColor: cs.primary,
                iconSize: 19,
                minimumSize: const Size(46, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: LayoutBuilder(builder: (context, constraints) {
              final side = wide
                  ? 193.0
                  : back
                      ? 145.0
                      : 97.0;
              final stacked = constraints.maxWidth < side * 2 + 76;
              return Column(mainAxisSize: MainAxisSize.min, children: [
                if (stacked) ...[
                  Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [left, right]),
                  titleWidget,
                ] else
                  Row(children: [
                    SizedBox(
                        width: side,
                        child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: left)),
                    Expanded(
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: titleWidget)),
                    SizedBox(
                        width: side,
                        child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: right)),
                  ]),
                if (isTemporary)
                  TemporaryCountdownCapsule(
                    key: ValueKey(conversation!.id),
                    expiresAt: temporaryExpiresAt,
                    staticRemaining: temporaryExpiresAt == null
                        ? temporaryDuration
                        : null,
                    pausedRemainingMilliseconds: temporaryPausedRemaining,
                    animationKey: conversation.temporaryExpiryRevision,
                    animateOnMount: activatedTemporary,
                    animateOnChange: true,
                  ),
              ]);
            })));
  }

  void _showRenameConversationDialog(Conversation conversation) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _RenameConversationDialog(
        conversation: conversation,
        onSave: _saveConversationTitle,
      ),
    );
  }

  Future<void> _confirmDeleteConversation(Conversation conversation) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: ConstrainedText(l.conversationDeleteTitle, maxLines: 1),
        content: Text(l.conversationDeleteNamed(
            conversation.title.isEmpty ? l.conversationNew : conversation.title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: ConstrainedText(l.actionCancel, maxLines: 1),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error),
            child: ConstrainedText(l.actionDelete, maxLines: 1),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(conversationsProvider.notifier)
          .deleteConversation(conversation.id);
    }
  }

  void _saveConversationTitle(
    BuildContext dialogContext,
    Conversation conversation,
    TextEditingController controller,
  ) {
    final title = controller.text.trim();
    if (title.isNotEmpty) {
      ref
          .read(conversationsProvider.notifier)
          .renameConversation(conversation.id, title);
    }
    Navigator.of(dialogContext).pop();
  }

  /// Banner shown when no chat API is configured.
  Widget _buildUnconfiguredBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color:
          Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.3),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context)!.chatApiMissingSettings,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
            ),
          ),
          TextButton(
            onPressed: _navigateToProviderConfig,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: ConstrainedText(
              AppLocalizations.of(context)!.appSettings,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Action buttons beneath a message bubble (copy / save / retry or edit /
  /// raw data / JSON / delete), rendered by the shared [MessageActionRow].
  MessageActionRow _buildMessageActionButtons({
    required BuildContext context,
    required TextMessage message,
    required bool isAi,
    required bool isStreaming,
  }) {
    final index = _history.indexWhere((m) => m.id == message.id);
    final stored = index < 0 ? null : _history[index];
    // Retry resends the immediately preceding message. A deleted prompt or
    // stopped placeholder must not leave a dead button or resend a reply.
    bool hasPrompt(int i) =>
        i > 0 &&
        _history[i].role == 'assistant' &&
        _history[i - 1].role == 'user';
    bool latestRetry() {
      for (var i = _history.length - 1; i >= index && i > 0; i--) {
        if (hasPrompt(i)) return i == index;
      }
      return false;
    }

    final hasRawData =
        stored?.rawRequest != null || stored?.rawResponse != null;
    final hasErrorBubble =
        (stored?.isError ?? false) || message.text.startsWith('错误:');
    final busy =
        _isStreamingActive || isStreaming || _streamingMsgId == message.id;
    String currentText() {
      if (!isAi) return message.text;
      // The sheet may stay open through completion. Read the latest segments
      // at invocation, including intermediate output omitted from content.
      if (_streamingMsgId == message.id) {
        final id = ref.read(activeConversationIdProvider);
        if (id != null) {
          final manager = ref.read(chatStreamManagerProvider);
          if (manager.isStreamingFor(id)) {
            final chunks = manager
                .textChunksFor(id)
                .where((text) => text.trim().isNotEmpty);
            return chunks.isEmpty
                ? manager.fullReplyFor(id)
                : chunks.join('\n\n');
          }
          final snapshot = _legacyFullReplySnapshots['$id:${message.id}'];
          if (snapshot != null) return snapshot;
        }
      }
      final parts = mergeConsecutiveTextSegments(
              _chatSegments[message.id] ?? const <MessageSegment>[])
          .whereType<TextSegment>()
          .map((s) => s.liveTextFragments?.join() ?? s.text)
          .where((text) => text.trim().isNotEmpty);
      if (parts.isNotEmpty) return parts.join('\n\n');
      return _controller?.messages
              .whereType<TextMessage>()
              .where((m) => m.id == message.id)
              .firstOrNull
              ?.text ??
          message.text;
    }

    final hasSegments = isAi &&
        (_chatSegments[message.id]
                ?.whereType<TextSegment>()
                .any((s) => s.hasVisibleText) ??
            false);
    return MessageActionRow(
      messageText: message.text,
      readText: isAi ? currentText : null,
      hasSegmentText: hasSegments,
      inlineRetry: isAi && latestRetry() && !hasErrorBubble,
      trailing: isAi && stored != null && _streamingMsgId != message.id
          ? replyFootnote(context, stored,
              hasRawData ? () => _showRawDataDialog(context, message.id) : null)
          : null,
      isAi: isAi,
      showRawData: isAi && hasRawData,
      showJsonInspection: isAi && hasRawData && _developerMode,
      onCopy: () {
        HapticFeedback.lightImpact();
        Clipboard.setData(ClipboardData(text: currentText()));
        if (isAi) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatCopied),
            duration: Duration(seconds: 1),
          ),
        );
      },
      onRetryOrEdit: stored == null ||
              _viewingArchive ||
              busy ||
              (isAi && !hasPrompt(index))
          ? null
          : () => isAi
              ? _confirmRetryOrEdit(message.id)
              : _startEditMessage(message.id),
      // Live text is still held in incremental renderer fragments.
      onSave: isAi && _streamingMsgId != message.id
          ? () => _saveMessageAsMarkdown(context, message)
          : null,
      onViewRawData: isAi && hasRawData
          ? () => _showRawDataDialog(context, message.id)
          : null,
      onJsonInspection: isAi && hasRawData && _developerMode
          ? () => _showJsonInspection(message.id)
          : null,
      onDelete: busy ? null : () => _confirmDeleteMessage(message.id),
    );
  }

  /// 将消息的正式输出保存为 Markdown 文件。
  ///
  /// 先让用户选择保存位置；多步工具调用且步骤间有回复文本时，再选择
  /// 保存完整消息或仅保存最后的回复。
  Future<void> _saveMessageAsMarkdown(
    BuildContext context,
    TextMessage message,
  ) async {
    if (_isSavingMarkdown) return;
    _isSavingMarkdown = true;
    try {
      final plan = buildMessageSavePlan(
        segments: mergeConsecutiveTextSegments(
            _chatSegments[message.id] ?? const <MessageSegment>[]),
        fallbackText: message.text,
      );
      if (plan == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatNoSavableText),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }

      final destination = await _askSaveDestinationDialog(context);
      if (destination == null || !mounted) return;

      if (destination == MessageSaveDestination.appFiles) {
        await _saveMarkdownToAppFiles(plan);
      } else {
        final markdown = await _chooseMarkdownContent(context, plan);
        if (markdown == null || !mounted) return;
        await _saveMarkdownToDevice(markdown);
      }
    } finally {
      _isSavingMarkdown = false;
    }
  }

  /// 首先选择保存位置；应用文件排在第一项。
  Future<MessageSaveDestination?> _askSaveDestinationDialog(
    BuildContext context,
  ) =>
      showMessageSaveDestinationDialog(context);

  /// 多步工具调用且步骤之间有回话反馈时弹出的选择面板：
  /// "保存完整消息" / "保存最后的消息" / 取消。
  Future<MessageSaveOption?> _askSaveScopeDialog(BuildContext context) {
    return showDialog<MessageSaveOption>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.chatSaveMarkdownTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppLocalizations.of(context)!.chatSaveToolCallChoice,
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.article_outlined, size: 18),
              label: ConstrainedText(
                AppLocalizations.of(context)!.chatSaveCompleteMessage,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () => Navigator.of(ctx).pop(MessageSaveOption.full),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.last_page, size: 18),
              label: Text(AppLocalizations.of(context)!.chatSaveLastMessage),
              onPressed: () => Navigator.of(ctx).pop(MessageSaveOption.last),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: ConstrainedText(
              AppLocalizations.of(context)!.actionCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _chooseMarkdownContent(
    BuildContext context,
    MessageSavePlan plan,
  ) async {
    if (plan.scope == MessageSaveScope.single) return plan.fullMarkdown;

    final option = await _askSaveScopeDialog(context);
    if (option == null || !mounted) return null;
    return option == MessageSaveOption.full
        ? plan.fullMarkdown
        : plan.lastMarkdown;
  }

  /// 弹出系统保存面板并把 [markdown] 内容写入 .md 文件。
  Future<void> _saveMarkdownToDevice(String markdown) async {
    try {
      final bytes = Uint8List.fromList(utf8.encode(markdown));
      final outputUri = await saveFileWithType(
        dialogTitle: AppLocalizations.of(context)!.chatSaveMarkdownTitle,
        fileName: '${_defaultMarkdownFileName()}.md',
        extensions: ['md'],
        bytes: bytes,
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (outputUri != null && mounted) {
        final outputPath = filePickerLocationLabel(outputUri);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSavedToPath(outputPath),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSaveFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 保存到应用的文本储存区，可选择文件夹并编辑默认的 Markdown 文件名。
  Future<void> _saveMarkdownToAppFiles(MessageSavePlan plan) async {
    if (!mounted) return;
    final recordsNotifier = ref.read(textRecordsProvider.notifier);
    final foldersNotifier = ref.read(textFolderListProvider.notifier);
    final refreshSignal = ref.read(filesRefreshSignalProvider.notifier);

    try {
      final folders = await TextManifest.getAllFolders();
      if (!mounted) return;

      // 控制器由页面持有，在对话框退场动画期间仍保持有效。
      _saveMarkdownFileNameController.text = _defaultMarkdownFileName();
      final selectedFolder = await FolderPickerDialog.show(
        context,
        availableFolders: folders,
        title: AppLocalizations.of(context)!.chatSaveToAppFiles,
        hintText: AppLocalizations.of(context)!.chatSaveFolderHint,
        fileNameController: _saveMarkdownFileNameController,
        fileNameHintText: AppLocalizations.of(context)!.chatSaveFilenameHint,
        onCreateFolder: (name) async {
          await TextManifest.addFolder(name);
          return null;
        },
        onRefreshFolders: TextManifest.getAllFolders,
      );
      if (selectedFolder == null || !mounted) return;

      final enteredName = sanitizeFileName(
        _saveMarkdownFileNameController.text.trim(),
      );
      final fileName = enteredName
          .replaceFirst(RegExp(r'\.md$', caseSensitive: false), '')
          .trim();
      if (fileName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.chatFilenameRequired),
          ),
        );
        return;
      }

      // Show the required folder/name panel immediately after the user picks
      // app files; ask about multi-step reply contents only after that panel.
      final markdown = await _chooseMarkdownContent(context, plan);
      if (markdown == null || !mounted) return;

      final records = await TextManifest.loadRecords();
      var finalName = fileName;
      var suffix = 2;
      while (records.any(
        (record) => record.name == finalName && record.folder == selectedFolder,
      )) {
        finalName = '$fileName ($suffix)';
        suffix++;
      }

      final bytes = Uint8List.fromList(utf8.encode(markdown));
      final hash = computeTextHash(bytes);
      await TextManifest.saveTextRecord(
        TextRecord(
          name: finalName,
          hash: hash,
          format: 'md',
          createdAt: DateTime.now(),
          size: bytes.length,
          folder: selectedFolder,
          textLength: markdown.length,
        ),
        markdown,
      );
      await recordsNotifier.loadRecords();
      await foldersNotifier.loadFolders();
      refreshSignal.state++;

      if (mounted) {
        final folderPath = selectedFolder.isEmpty
            ? '$finalName.md'
            : '$selectedFolder/$finalName.md';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSavedToAppFiles(folderPath),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.chatSaveFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 紧凑时间戳（yyyyMMdd_HHmmss），用作默认文件名。
  String _defaultMarkdownFileName() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'chat_message_${now.year}${two(now.month)}${two(now.day)}'
        '_${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({
    required this.conversation,
    required this.onSave,
  });

  final Conversation conversation;
  final void Function(
    BuildContext dialogContext,
    Conversation conversation,
    TextEditingController controller,
  )
  onSave;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;
  final MaterialStatesController _hintStatesController =
      MaterialStatesController();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.conversation.title);
  }

  @override
  void dispose() {
    _controller.dispose();
    _hintStatesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AlertDialog(
      title: ConstrainedText(
        l.conversationRename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        statesController: _hintStatesController,
        decoration: InputDecoration(
          hint: ConstrainedInputHint(
            l.conversationRenameHint,
            statesController: _hintStatesController,
          ),
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) =>
            widget.onSave(context, widget.conversation, _controller),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: ConstrainedText(
            l.actionCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(
          onPressed: () =>
              widget.onSave(context, widget.conversation, _controller),
          child: ConstrainedText(
            l.actionConfirm,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
