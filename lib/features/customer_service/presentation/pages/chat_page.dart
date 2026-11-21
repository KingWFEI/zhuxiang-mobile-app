import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radius.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/network/api_result.dart';
import '../../../../core/widgets/app_api_error_view.dart';
import '../../../../core/widgets/app_loading_view.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../data/providers/cs_providers.dart';
import '../../data/services/customer_service_api.dart';
import '../../domain/entities/cs_entities.dart';
import '../widgets/customer_service_header.dart';

const _messagePageSize = 20;

final _messagesProvider = FutureProvider.autoDispose
    .family<List<CsMessage>, String>((ref, sessionId) async {
      final api = ref.read(csApiProvider);
      final result = await api.getMessages(sessionId, limit: _messagePageSize);
      if (result is ApiSuccess<List<CsMessage>>) {
        return result.data;
      }
      if (result is ApiFailure<List<CsMessage>>) {
        throw Exception(result.message);
      }
      return [];
    });

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({this.sessionId, super.key});
  final String? sessionId;

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  double? _lastScrollPixels;
  bool _isSending = false;
  String _streamingContent = '';
  StreamSubscription<SseEvent>? _sseSub;
  final List<CsMessage> _messages = [];
  bool _historyLoaded = false;
  bool _historyRequestEnabled = false;
  bool _hasMoreHistory = false;
  bool _isLoadingOlder = false;
  Timer? _dotsTimer;
  int _dotsCount = 0;
  String? _resolvedSessionId;
  bool _isEntering = false;

  static const _quickQuestions = [
    '我的租约',
    '我的账单',
    '门锁打不开',
    '预约看房',
    '报修进度',
    '押金怎么退',
  ];

  String get _effectiveSessionId =>
      _resolvedSessionId ?? widget.sessionId ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.sessionId != null) {
      _resolvedSessionId = widget.sessionId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _historyRequestEnabled = true);
      });
    } else {
      // 推迟到首帧后执行，避免 enter 的 HTTP 请求和 setState 在转场动画期间阻塞主线程
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _enter();
      });
    }
    _scrollCtrl.addListener(_onScroll);
  }

  Future<void> _enter() async {
    if (_isEntering) return;
    _isEntering = true;
    final api = ref.read(csApiProvider);
    final result = await api.enterSession();
    if (!mounted) return;
    if (result is ApiSuccess<EnterSessionResponse>) {
      setState(() {
        _resolvedSessionId = result.data.sessionId;
        _historyRequestEnabled = true;
      });
      _isEntering = false;
      return;
    }

    // enter 失败（401 等由 interceptor 统一处理），退避尝试创建新会话
    final r2 = await api.createSession();
    if (!mounted) {
      _isEntering = false;
      return;
    }
    if (r2 is ApiSuccess<CsSession>) {
      setState(() {
        _resolvedSessionId = r2.data.id;
        _historyRequestEnabled = true;
      });
      _isEntering = false;
      return;
    }

    _isEntering = false;
    final errMsg = result is ApiFailure<EnterSessionResponse>
        ? result.message
        : (r2 is ApiFailure<CsSession> ? r2.message : '');
    AppToast.show(
      context,
      errMsg.isNotEmpty ? errMsg : '客服服务暂不可用',
      type: AppToastType.error,
    );
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _sseSub?.cancel();
    _dotsTimer?.cancel();
    super.dispose();
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      if (animate) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      } else {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) {
      _lastScrollPixels = null;
      return;
    }

    final pixels = _scrollCtrl.position.pixels;
    final movingTowardHistory =
        _lastScrollPixels != null && pixels < _lastScrollPixels!;
    _lastScrollPixels = pixels;

    if (!movingTowardHistory ||
        pixels > 72 ||
        !_historyLoaded ||
        !_hasMoreHistory ||
        _isLoadingOlder) {
      return;
    }
    _loadOlderMessages();
  }

  Future<void> _loadOlderMessages() async {
    final sessionId = _effectiveSessionId;
    if (sessionId.isEmpty || _messages.isEmpty) return;
    final beforeSequenceNo = _messages.first.sequenceNo;
    if (beforeSequenceNo == null) {
      setState(() => _hasMoreHistory = false);
      return;
    }

    final oldPixels = _scrollCtrl.position.pixels;
    final oldMaxScrollExtent = _scrollCtrl.position.maxScrollExtent;
    setState(() => _isLoadingOlder = true);

    final result = await ref
        .read(csApiProvider)
        .getMessages(
          sessionId,
          limit: _messagePageSize,
          beforeSequenceNo: beforeSequenceNo,
        );
    if (!mounted) return;

    if (result is ApiSuccess<List<CsMessage>>) {
      final existingIds = _messages.map((message) => message.id).toSet();
      final olderMessages = result.data
          .where((message) => !existingIds.contains(message.id))
          .toList(growable: false);
      setState(() {
        _messages.insertAll(0, olderMessages);
        _hasMoreHistory = result.data.length >= _messagePageSize;
        _isLoadingOlder = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollCtrl.hasClients) return;
        final newMaxScrollExtent = _scrollCtrl.position.maxScrollExtent;
        final target = oldPixels + (newMaxScrollExtent - oldMaxScrollExtent);
        _scrollCtrl.jumpTo(target.clamp(0.0, newMaxScrollExtent).toDouble());
      });
      return;
    }

    setState(() => _isLoadingOlder = false);
    if (result is ApiFailure<List<CsMessage>>) {
      AppToast.show(context, result.message, type: AppToastType.error);
    }
  }

  void _scrollToBottomAfterHistoryLoad({int attempt = 0}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;

      final position = _scrollCtrl.position;
      if (position.pixels < position.maxScrollExtent) {
        position.jumpTo(position.maxScrollExtent);
      }

      // ListView.builder estimates unbuilt Markdown row heights. Recheck after
      // layout so the initial position stays at the actual end of the list.
      if (attempt < 2) {
        _scrollToBottomAfterHistoryLoad(attempt: attempt + 1);
      }
    });
  }

  Future<void> _startNewSession() async {
    final api = ref.read(csApiProvider);
    final r = await api.createSession();
    if (!mounted) return;
    if (r is ApiSuccess<CsSession>) {
      setState(() {
        _resolvedSessionId = r.data.id;
        _messages.clear();
        _historyLoaded = false;
        _historyRequestEnabled = true;
        _hasMoreHistory = false;
        _lastScrollPixels = null;
        _isSending = false;
        _streamingContent = '';
      });
    } else {
      AppToast.show(context, '创建失败', type: AppToastType.error);
    }
  }

  void _sendMessage([String? text]) {
    final t = (text ?? _inputCtrl.text).trim();
    if (t.isEmpty || _isSending) return;
    _inputCtrl.clear();

    // 立即添加用户消息
    final userMsg = CsMessage(
      id: 'u_${DateTime.now().millisecondsSinceEpoch}',
      sessionId: _effectiveSessionId,
      role: 'USER',
      content: t,
      status: 'SENT',
      createdAt: DateTime.now(),
    );
    setState(() {
      _messages.add(userMsg);
      _isSending = true;
      _streamingContent = '';
    });
    // 启动等待点动画
    _dotsCount = 0;
    _dotsTimer?.cancel();
    _dotsTimer = Timer.periodic(const Duration(milliseconds: 400), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _dotsCount = (_dotsCount + 1) % 4);
    });
    _scrollToBottom(animate: true);

    final api = ref.read(csApiProvider);
    _sseSub?.cancel();
    _sseSub = api
        .streamMessage(sessionId: _effectiveSessionId, message: t)
        .listen(
          (e) {
            if (!mounted) return;
            final j = e.jsonData;
            switch (e.event) {
              case 'delta':
                _dotsTimer?.cancel();
                final c = j?['content'] as String? ?? '';
                if (c.isNotEmpty) setState(() => _streamingContent += c);
              case 'done':
                _dotsTimer?.cancel();
                final answer = j?['answer'] as String? ?? _streamingContent;
                final ai = CsMessage(
                  id: 'd_${DateTime.now().millisecondsSinceEpoch}',
                  sessionId: _effectiveSessionId,
                  role: 'ASSISTANT',
                  content: answer,
                  status: 'DONE',
                  createdAt: DateTime.now(),
                );
                setState(() {
                  _messages.add(ai);
                  _streamingContent = '';
                  _isSending = false;
                });
                _scrollToBottom(animate: true);
              case 'session_timeout':
                _dotsTimer?.cancel();
                setState(() => _isSending = false);
                AppToast.show(context, '会话已超时，请重新进入', type: AppToastType.error);
              case 'error':
                _dotsTimer?.cancel();
                if (_streamingContent.isNotEmpty) {
                  _messages.add(
                    CsMessage(
                      id: 'e_${DateTime.now().millisecondsSinceEpoch}',
                      sessionId: _effectiveSessionId,
                      role: 'ASSISTANT',
                      content: '$_streamingContent\n\n（回复中断）',
                      status: 'FAILED',
                      createdAt: DateTime.now(),
                    ),
                  );
                }
                setState(() {
                  _streamingContent = '';
                  _isSending = false;
                });
                AppToast.show(
                  context,
                  j?['message'] as String? ?? '回复失败',
                  type: AppToastType.error,
                );
            }
          },
          onError: (_) {
            if (mounted) setState(() => _isSending = false);
          },
        );
  }

  /// 页面完全就绪（session 已解析 + 历史消息已加载）
  bool get _ready =>
      !_isEntering &&
      _effectiveSessionId.isNotEmpty &&
      _historyLoaded &&
      !_isSending;

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goNamed(RouteNames.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sid = _effectiveSessionId;
    final hasSession = sid.isNotEmpty && !_isEntering;
    final async = hasSession && _historyRequestEnabled
        ? ref.watch(_messagesProvider(sid))
        : const AsyncLoading<List<CsMessage>>();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CustomerServiceHeader(
              title: '智能客服',
              onBack: _handleBack,
              trailing: IconButton(
                icon: const Icon(Icons.add_comment_outlined, size: 20),
                tooltip: '新建会话',
                onPressed: _ready ? _startNewSession : null,
              ),
            ),
            Expanded(
              child: !hasSession
                  ? const Center(child: AppLoadingView(message: '正在连接勿忧管家...'))
                  : Column(
                      children: [
                        Expanded(child: _body(async)),
                        _inputBar(),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(AsyncValue<List<CsMessage>> async) {
    // 首次加载完成：延迟一帧同步到本地列表（不在 build 中直接改 _messages）
    if (!_historyLoaded && async is AsyncData<List<CsMessage>>) {
      _historyLoaded = true;
      _hasMoreHistory = async.value.length >= _messagePageSize;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _messages.replaceRange(0, _messages.length, async.value);
          });
          _scrollToBottomAfterHistoryLoad();
        }
      });
    }

    // 本地列表未同步前用服务端数据渲染，同步后走本地列表
    final msgs = _historyLoaded
        ? _messages
        : (async is AsyncData<List<CsMessage>> ? async.value : <CsMessage>[]);
    final showLoading =
        !_historyLoaded && _messages.isEmpty && async is AsyncLoading;

    if (showLoading) {
      return const Center(child: AppLoadingView(message: '加载消息'));
    }
    if (async.hasError && msgs.isEmpty && !_historyLoaded) {
      return AppApiErrorView(
        error: async.error,
        onRetry: () => ref.invalidate(_messagesProvider(_effectiveSessionId)),
      );
    }
    if (msgs.isEmpty && !_isSending) {
      return _welcome();
    }
    return ListView.builder(
      controller: _scrollCtrl,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.md,
        AppSpacing.pageHorizontal,
        AppSpacing.lg,
      ),
      itemCount: msgs.length + (_isLoadingOlder ? 1 : 0) + (_isSending ? 1 : 0),
      itemBuilder: (_, i) {
        if (_isLoadingOlder && i == 0) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final messageIndex = i - (_isLoadingOlder ? 1 : 0);
        if (messageIndex == msgs.length && _isSending) {
          return _bubble(
            isUser: false,
            content: _streamingContent,
            streaming: _streamingContent.isEmpty,
            dots: _streamingContent.isEmpty ? _dotsCount : 0,
          );
        }
        final m = msgs[messageIndex];
        return _bubble(isUser: m.isUser, content: m.content, streaming: false);
      },
    );
  }

  Widget _welcome() {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.pageHorizontal,
        vertical: 48,
      ),
      children: [
        const Center(
          child: Icon(
            Icons.headset_mic_outlined,
            size: 56,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const Center(
          child: Text('你好，我是勿忧管家智能客服', style: AppTextStyles.titleMedium),
        ),
        const SizedBox(height: AppSpacing.sm),
        const Center(
          child: Text(
            '可以帮你查询租约、账单、门锁、预约和报修问题',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: _quickQuestions
              .map(
                (q) => ActionChip(
                  label: Text(
                    q,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.primary,
                    ),
                  ),
                  backgroundColor: AppColors.primaryLight,
                  side: BorderSide.none,
                  onPressed: () => _sendMessage(q),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _inputBar() {
    final canSend = _historyLoaded && !_isSending;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageHorizontal,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputCtrl,
                enabled: canSend,
                decoration: InputDecoration(
                  hintText: '输入消息...',
                  hintStyle: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textMuted,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF3F5F4),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  isDense: true,
                ),
                style: AppTextStyles.bodyMedium,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                onPressed: canSend ? () => _sendMessage() : null,
                icon: Icon(
                  Icons.send_rounded,
                  color: canSend ? AppColors.primary : AppColors.textMuted,
                  size: 22,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _bubble({
  required bool isUser,
  required String content,
  required bool streaming,
  int dots = 0,
}) {
  final showDots = dots > 0 && content.isEmpty;
  final displayText = showDots
      ? '.' * dots
      : (content.isEmpty ? '...' : content);
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: isUser
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: [
        if (!isUser) ...[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.headset_mic,
              size: 20,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            decoration: BoxDecoration(
              color: isUser ? AppColors.primary : AppColors.surface,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(AppRadius.xl),
                topRight: const Radius.circular(AppRadius.xl),
                bottomLeft: Radius.circular(
                  isUser ? AppRadius.xl : AppRadius.sm,
                ),
                bottomRight: Radius.circular(
                  isUser ? AppRadius.sm : AppRadius.xl,
                ),
              ),
              border: isUser ? null : Border.all(color: AppColors.border),
            ),
            child: isUser
                ? Text(
                    displayText,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Colors.white,
                      height: 1.55,
                    ),
                  )
                : showDots
                ? Text(
                    displayText,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.55,
                    ),
                  )
                : MarkdownBody(
                    data: content,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet(
                      p: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        height: 1.55,
                      ),
                      h1: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                      h2: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                      h3: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                      strong: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      listBullet: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        height: 1.55,
                      ),
                      code: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.primary,
                        backgroundColor: const Color(0xFFF3F5F4),
                      ),
                      codeblockDecoration: const BoxDecoration(
                        color: Color(0xFFF3F5F4),
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppRadius.sm),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        if (isUser) const SizedBox(width: AppSpacing.sm),
      ],
    ),
  );
}
