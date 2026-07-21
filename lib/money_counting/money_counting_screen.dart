import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auto_counter_machine.dart';
import 'cash_stack.dart';
import 'contracts.dart';
import 'contracts_sheet.dart';
import 'counting_feel.dart';
import 'branch_office_sheet.dart';
import 'branch_opening_overlay.dart';
import 'debug_balance_panel.dart';
import 'denomination_selector.dart';
import 'denominations.dart';
import 'departing_bill.dart';
import 'floating_money_feedback.dart';
import 'incremental_upgrade_dock.dart';
import 'incremental_upgrades.dart';
import 'money_counting_audio.dart';
import 'money_counting_progress.dart';
import 'money_formatter.dart';
import 'offline_earnings.dart';
import 'overdrive_meter.dart';
import 'prestige.dart';
import 'session_balance_metrics.dart';
import 'swipeable_top_bill.dart';
import 'welcome_back_sheet.dart';
import 'workspace_environment_background.dart';
import 'workspace_environments.dart';

/// Money-counting vertical-slice screen: swipe stack + incremental upgrades.
class MoneyCountingScreen extends StatefulWidget {
  const MoneyCountingScreen({super.key});

  @override
  State<MoneyCountingScreen> createState() => _MoneyCountingScreenState();
}

class _MoneyCountingScreenEntry {
  _MoneyCountingScreenEntry(this.id, this.builder);
  final int id;
  final Widget Function(VoidCallback remove) builder;
}

class _StackLayout {
  const _StackLayout({
    required this.billWidth,
    required this.billHeight,
    required this.stackTop,
    required this.stackHeight,
  });

  final double billWidth;
  final double billHeight;
  final double stackTop;
  final double stackHeight;
}

/// Buffered early gesture — must still be a real upward drag once accepted.
class _BufferedGesture {
  _BufferedGesture({
    required this.pointer,
    required this.raw,
    required this.velocity,
    required this.createdAt,
  });

  final int pointer;
  Offset raw;
  Offset velocity;
  final DateTime createdAt;
}

class _MoneyCountingScreenState extends State<MoneyCountingScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final MoneyCountingProgress _progress;
  bool _progressReady = false;

  int _sessionSwipeCount = 0;
  final SessionBalanceMetrics _sessionMetrics = SessionBalanceMetrics();
  int _streak = 0;
  int _topBillGeneration = 0;
  bool _inputReady = true;
  bool _cashPulseIsSpend = false;

  int _autoAggEarningsCents = 0;
  Timer? _autoFeedbackTimer;
  int _autoFloatingCount = 0;
  static const _maxAutoFloating = 2;
  static const _autoFeedbackAggregate = Duration(milliseconds: 550);
  bool _branchTransitionActive = false;
  OpenNewBranchResult? _branchTransitionResult;
  String? _reputationBonusHint;
  String? _overdriveFlashText;
  Timer? _overdriveFlashTimer;
  bool _welcomeBackOpen = false;
  final GlobalKey<DenominationUnlockBannerHostState> _unlockHostKey =
      GlobalKey<DenominationUnlockBannerHostState>();

  double _dragCompression = 0;
  double _impulse = 0;
  double _peelProgress = 0;

  double _billWidth = CountingFeel.referenceBillWidth;
  double _billHeight =
      CountingFeel.referenceBillWidth / CountingFeel.billAspectRatio;

  // ── Single gesture owner ───────────────────────────────────────────────
  int? _activePointer;
  bool _gestureOwned = false;
  bool _resolving = false;
  Offset _raw = Offset.zero;
  Offset _billOffset = Offset.zero;
  double _billRotation = 0;
  double _billScale = 1;
  bool _lifted = false;
  Offset _lastPos = Offset.zero;
  Duration _lastTime = Duration.zero;
  Offset _velocity = Offset.zero;
  _BufferedGesture? _buffer;

  late final AnimationController _compressController;
  late final AnimationController _counterPulseController;
  late final AnimationController _stackPulseController;
  late final AnimationController _returnController;
  late final AnimationController _instructionFadeController;

  Animation<double>? _compressAnim;
  Animation<Offset>? _returnOffset;
  Animation<double>? _returnRotation;
  Animation<double>? _returnScale;

  Timer? _streakTimer;
  Timer? _acceptTimer;
  Timer? _bufferTimer;

  final GlobalKey _stackAreaKey = GlobalKey();
  final GlobalKey _gestureLayerKey = GlobalKey();
  final List<_MoneyCountingScreenEntry> _overlays = [];
  int _overlaySeq = 0;
  int _departingCount = 0;
  int _floatingCount = 0;

  String? _bannerText;
  Duration _bannerDuration = CountingFeel.smoothBannerDuration;
  int _bannerSeq = 0;

  final MoneyCountingAudioController _audio = MoneyCountingAudioController();
  final math.Random _rng = math.Random();
  int? _lastExitDriftSign;
  bool _milestoneHapticThisCommit = false;
  int _commitSequence = 0;
  int? _commitPointerId;

  int get _remaining => _progress.currentStackRemainingBills;

  bool get _metaInteractionLocked => _branchTransitionActive;

  Future<void> _openContracts() async {
    if (_metaInteractionLocked || !_progressReady) return;
    await showContractsSheet(
      context: context,
      progress: _progress,
      onClaimed: _onContractClaimed,
    );
  }

  void _onContractClaimed(ContractClaimResult result) {
    if (!mounted || !result.succeeded) return;
    _sessionMetrics.ensureStarted();
    _sessionMetrics.contractClaimsThisSession += 1;
    _sessionMetrics.contractCashEarnedThisSessionCents += result.rewardCents;
    _sessionMetrics.cashEarnedThisSessionCents += result.rewardCents;
    _pulseCashEarned();
    _showBanner(
      '+${MoneyFormatter.formatCents(result.rewardCents)} contract reward',
      duration: const Duration(milliseconds: 900),
    );
  }

  void _onOverdriveActivated() {
    if (!mounted) return;
    _sessionMetrics.ensureStarted();
    _sessionMetrics.overdriveActivationsThisSession += 1;
    if (CountingFeel.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
    _overdriveFlashTimer?.cancel();
    setState(() => _overdriveFlashText = 'OVERDRIVE\n2× AUTO');
    _overdriveFlashTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() => _overdriveFlashText = null);
    });
  }

  void _onContractBecameReady(ActiveContract contract) {
    if (!mounted) return;
    if (CountingFeel.hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
    _showBanner(
      'Contract complete',
      duration: const Duration(milliseconds: 850),
    );
  }

  Future<void> _openBranchOffice() async {
    if (_metaInteractionLocked || !_progressReady) return;
    final result = await showBranchOfficeSheet(
      context: context,
      progress: _progress,
    );
    if (!mounted || result == null || !result.succeeded) return;
    _beginBranchTransition(result);
  }

  void _beginBranchTransition(OpenNewBranchResult result) {
    _clearGestureState();
    _acceptTimer?.cancel();
    _bufferTimer?.cancel();
    _buffer = null;
    setState(() {
      _branchTransitionActive = true;
      _branchTransitionResult = result;
      _inputReady = false;
      _topBillGeneration++;
      _overdriveFlashText = null;
      _bannerText = null;
      _reputationBonusHint =
          'Reputation bonus active · ${MoneyFormatter.formatMultiplierBasisPoints(_progress.reputationEarningsMultiplierBasisPoints)} earnings';
    });
  }

  void _endBranchTransition() {
    if (!mounted) return;
    setState(() {
      _branchTransitionActive = false;
      _branchTransitionResult = null;
      _inputReady = true;
    });
    // Clear optional hint after a short delay.
    Future<void>.delayed(const Duration(milliseconds: 2800), () {
      if (!mounted) return;
      setState(() => _reputationBonusHint = null);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progress = MoneyCountingProgress();
    _compressController = AnimationController(
      vsync: this,
      duration: CountingFeel.stackSuccessReboundDuration,
    )..addListener(() {
        if (_compressAnim == null) return;
        setState(() => _dragCompression = _compressAnim!.value);
      });
    _counterPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _stackPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addListener(() {
        setState(() {
          _impulse = math.sin(_stackPulseController.value * math.pi);
        });
      });
    _returnController = AnimationController(
      vsync: this,
      duration: CountingFeel.failedReturnDuration,
    )..addListener(() {
        if (_returnOffset == null) return;
        setState(() {
          _billOffset = _returnOffset!.value;
          _billRotation = _returnRotation!.value;
          _billScale = _returnScale!.value;
          _peelProgress = SwipeMotion.dragProgress(_billOffset);
        });
        _setCompression(SwipeMotion.dragProgress(_billOffset));
      });
    _instructionFadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _progress.addListener(_onProgressChanged);
    _progress.onAutomaticTransaction = _onAutomaticTransaction;
    _progress.onOverdriveActivated = _onOverdriveActivated;
    _progress.onContractBecameReady = _onContractBecameReady;
    unawaited(_audio.preload());
    unawaited(_initProgress());
  }

  Future<void> _initProgress() async {
    await _progress.load();
    if (!mounted) return;
    _sessionMetrics.reset();
    final offline = _progress.applyOfflineEarningsIfDue();
    setState(() => _progressReady = true);
    await _presentOfflineResult(offline);
    if (!mounted) return;
    _progress.setAppActive(true);
    _progress.syncAutoScheduler();
  }

  Future<void> _presentOfflineResult(OfflineEarningsResult? result) async {
    if (!mounted || result == null || !result.shouldShowSummary) return;
    _sessionMetrics.noteOffline(
      OfflineSessionSnapshot(
        awayDurationMs: result.awayDurationMs,
        creditedDurationMs: result.creditedDurationMs,
        billsProcessed: result.billsProcessed,
        cashEarnedCents: result.cashEarnedCents,
        stacksCompleted: result.stacksCompleted,
      ),
    );
    _welcomeBackOpen = true;
    _progress.setLiveAutoPaused(true);
    try {
      await WelcomeBackSheet.show(context: context, result: result);
    } finally {
      _welcomeBackOpen = false;
      if (mounted) {
        _progress.setLiveAutoPaused(false);
        if (result.newlyUnlocked.isNotEmpty) {
          _unlockHostKey.currentState?.enqueueUnlocked(
            result.newlyUnlocked,
            playHaptic: false,
          );
        }
      }
    }
  }

  void _onProgressChanged() {
    if (!mounted || !_progressReady) return;
    setState(() {});
  }

  void _onAutomaticTransaction(CountBillsResult result) {
    if (!mounted || result.billsProcessed <= 0) return;

    _sessionMetrics.ensureStarted();
    _sessionMetrics.automaticBillsProcessed += result.billsProcessed;
    _sessionMetrics.cashEarnedThisSessionCents += result.totalEarnedCents;
    if (result.completedStacks > 0) {
      _sessionMetrics.stacksCompletedThisSession += result.completedStacks;
    }

    // Quiet stack settle — no flick sound / swipe haptic.
    _pulseStack(0.35);
    _pulseCashEarned();

    if (result.stackCompleted) {
      _onStackCompleteFeedback(
        result.completionBonusCents,
        playHaptic: false,
        completedDenominationId: result.startingDenominationId,
      );
    }

    _autoAggEarningsCents += result.manualEarningsCents;
    _autoFeedbackTimer?.cancel();
    _autoFeedbackTimer = Timer(_autoFeedbackAggregate, () {
      if (!mounted) return;
      final amount = _autoAggEarningsCents;
      _autoAggEarningsCents = 0;
      if (amount > 0) _spawnAutoFloating(amount);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_onAppResumed());
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _progress.setAppActive(false);
      unawaited(_progress.flushIfDirty());
      // Do not leave input locked if the visual transition is interrupted.
      if (_branchTransitionActive) {
        _endBranchTransition();
      }
    }
  }

  Future<void> _onAppResumed() async {
    if (!_progressReady || !mounted) return;
    // Avoid stacking a second summary while one is open.
    if (_welcomeBackOpen) {
      _progress.setAppActive(true);
      return;
    }
    final offline = _progress.applyOfflineEarningsIfDue();
    _progress.setAppActive(true);
    await _presentOfflineResult(offline);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _streakTimer?.cancel();
    _acceptTimer?.cancel();
    _bufferTimer?.cancel();
    _autoFeedbackTimer?.cancel();
    _overdriveFlashTimer?.cancel();
    _progress.onAutomaticTransaction = null;
    _progress.onOverdriveActivated = null;
    _progress.onContractBecameReady = null;
    _progress.removeListener(_onProgressChanged);
    _compressController.dispose();
    _counterPulseController.dispose();
    _stackPulseController.dispose();
    _returnController.dispose();
    _instructionFadeController.dispose();
    unawaited(_audio.dispose());
    _progress.dispose();
    super.dispose();
  }

  Future<void> _confirmResetProgress() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Progress'),
        content: const Text(
          'Erase the complete save: Branch 1, Reputation 0, all cash, '
          'all-time totals, upgrades, and denominations. '
          'This is not Open New Branch.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _resetProgress();
  }

  Future<void> _resetProgress() async {
    _streakTimer?.cancel();
    _acceptTimer?.cancel();
    _bufferTimer?.cancel();
    _autoFeedbackTimer?.cancel();
    _overdriveFlashTimer?.cancel();
    _autoAggEarningsCents = 0;
    _returnController.stop();
    _clearGestureState();
    await _progress.resetProgressForDebugging();
    _audio.playReset();
    if (!mounted) return;
    setState(() {
      _sessionSwipeCount = 0;
      _streak = 0;
      _topBillGeneration++;
      _inputReady = true;
      _dragCompression = 0;
      _impulse = 0;
      _peelProgress = 0;
      _overlays.clear();
      _departingCount = 0;
      _floatingCount = 0;
      _autoFloatingCount = 0;
      _bannerText = null;
      _buffer = null;
      _branchTransitionActive = false;
      _branchTransitionResult = null;
      _reputationBonusHint = null;
      _overdriveFlashText = null;
      _welcomeBackOpen = false;
    });
    _sessionMetrics.reset();
    _unlockHostKey.currentState?.clearQueue();
    _instructionFadeController.value = 0;
  }

  void _clearGestureState() {
    _activePointer = null;
    _gestureOwned = false;
    _resolving = false;
    _raw = Offset.zero;
    _billOffset = Offset.zero;
    _billRotation = 0;
    _billScale = 1;
    _lifted = false;
    _peelProgress = 0;
    _velocity = Offset.zero;
  }

  _StackLayout _layoutFor(BoxConstraints constraints) {
    final maxW = constraints.maxWidth;
    final maxH = constraints.maxHeight;

    var billWidth = maxW * CountingFeel.billWidthFraction;
    var billHeight = billWidth / CountingFeel.billAspectRatio;
    final scale = CountingFeel.stackScaleFor(billWidth);
    var maxBody = CountingFeel.maxStackBodyHeight * scale;
    final layerPad =
        CountingFeel.visibleTopLayers * CountingFeel.topLayerGap * scale;
    const instructionReserve = 52.0;
    const shadowReserve = 16.0;
    var stackHeight =
        billHeight + maxBody + layerPad + 16 * scale + shadowReserve;

    final maxStackHeight = maxH - instructionReserve - 8;
    if (stackHeight > maxStackHeight && maxStackHeight > 0) {
      final fitScale = maxStackHeight / stackHeight;
      billWidth *= fitScale;
      billHeight *= fitScale;
      stackHeight = maxStackHeight;
    }

    final centerY = maxH * CountingFeel.stackCenterYFraction;
    var stackTop = centerY - stackHeight / 2;
    const minTop = 4.0;
    final maxTop = maxH - stackHeight - instructionReserve;
    stackTop = stackTop.clamp(minTop, math.max(minTop, maxTop));

    return _StackLayout(
      billWidth: billWidth,
      billHeight: billHeight,
      stackTop: stackTop,
      stackHeight: stackHeight,
    );
  }

  Offset _topBillOriginLocal() {
    final stackBox =
        _stackAreaKey.currentContext?.findRenderObject() as RenderBox?;
    final layerBox =
        _gestureLayerKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || layerBox == null) return Offset.zero;
    final global = stackBox.localToGlobal(Offset.zero);
    return layerBox.globalToLocal(global);
  }

  /// AUTO labels spawn near the decorative machine (right of stack when space).
  Offset _autoMachineFeedbackOriginLocal() {
    final stack = _topBillOriginLocal();
    final layerBox =
        _gestureLayerKey.currentContext?.findRenderObject() as RenderBox?;
    final maxW = layerBox?.size.width ?? 375;
    final machineW = math.min(88.0, math.max(52.0, maxW * 0.2));
    if (stack == Offset.zero) {
      return Offset(maxW * 0.72, _billHeight * 0.55);
    }
    final spaceRight = maxW - (stack.dx + _billWidth);
    final onRight = spaceRight >= machineW + 6;
    if (onRight) {
      return Offset(
        stack.dx + _billWidth + 4 + machineW * 0.15,
        stack.dy + _billHeight * 0.35,
      );
    }
    return Offset(
      math.max(4.0, stack.dx - machineW - 4) + machineW * 0.15,
      stack.dy + _billHeight * 0.35,
    );
  }

  void _setCompression(
    double progress, {
    bool springBack = false,
    bool success = false,
  }) {
    if (springBack) {
      final start = _dragCompression;
      if (success) {
        // Controlled overshoot then settle — paper snap, not jelly.
        final overshoot = -CountingFeel.stackSuccessOvershoot * start;
        _compressAnim = TweenSequence<double>([
          TweenSequenceItem(
            tween: Tween(begin: start, end: overshoot)
                .chain(CurveTween(curve: Curves.easeOut)),
            weight: 35,
          ),
          TweenSequenceItem(
            tween: Tween(begin: overshoot, end: 0.0)
                .chain(CurveTween(curve: Curves.easeOutCubic)),
            weight: 65,
          ),
        ]).animate(_compressController);
        _compressController
          ..duration = CountingFeel.stackSuccessReboundDuration
          ..forward(from: 0);
      } else {
        _compressAnim = Tween<double>(begin: start, end: 0).animate(
          CurvedAnimation(
            parent: _compressController,
            curve: Curves.easeOutCubic,
          ),
        );
        _compressController
          ..duration = CountingFeel.stackFailedSettleDuration
          ..forward(from: 0);
      }
    } else {
      _compressController.stop();
      setState(() => _dragCompression = progress.clamp(0.0, 1.0));
    }
  }

  void _applyBillVisual() {
    final next = SwipeMotion.visualFromRaw(_raw);
    final progress = SwipeMotion.dragProgress(next);
    setState(() {
      _billOffset = next;
      _billRotation = SwipeMotion.rotationFor(next);
      _billScale = CountingFeel.liftScale;
      _lifted = true;
      _peelProgress = progress;
    });
    _setCompression(progress);
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_metaInteractionLocked) return;
    if (!_progressReady || _remaining <= 0 || _resolving) return;
    if (_activePointer != null) {
      // Secondary finger while a gesture is active — ignore (no double count).
      return;
    }

    if (!_inputReady) {
      // Hold a real early gesture briefly — never auto-count on touch alone.
      _buffer = _BufferedGesture(
        pointer: e.pointer,
        raw: Offset.zero,
        velocity: Offset.zero,
        createdAt: DateTime.now(),
      );
      _bufferTimer?.cancel();
      _bufferTimer = Timer(CountingFeel.gestureBufferWindow, () {
        _buffer = null;
      });
      _lastPos = e.position;
      _lastTime = e.timeStamp;
      return;
    }

    _returnController.stop();
    _activePointer = e.pointer;
    _gestureOwned = false;
    _raw = Offset.zero;
    _lastPos = e.position;
    _lastTime = e.timeStamp;
    _velocity = Offset.zero;
    _buffer = null;
  }

  void _onPointerMove(PointerMoveEvent e) {
    // Update buffered gesture while waiting for next-bill accept.
    if (_buffer != null && e.pointer == _buffer!.pointer) {
      final dt = (e.timeStamp - _lastTime).inMicroseconds / 1e6;
      if (dt > 0) {
        final rawV = (e.position - _lastPos) / dt;
        _buffer!.velocity = Offset(
          _buffer!.velocity.dx * 0.35 + rawV.dx * 0.65,
          _buffer!.velocity.dy * 0.35 + rawV.dy * 0.65,
        );
      }
      _lastPos = e.position;
      _lastTime = e.timeStamp;
      _buffer!.raw += e.delta;
      if (_inputReady) _promoteBufferIfValid();
      return;
    }

    if (e.pointer != _activePointer || _resolving) return;
    if (!_inputReady || !_progressReady || _remaining <= 0) return;

    final dt = (e.timeStamp - _lastTime).inMicroseconds / 1e6;
    if (dt > 0) {
      final rawV = (e.position - _lastPos) / dt;
      _velocity = Offset(
        _velocity.dx * 0.35 + rawV.dx * 0.65,
        _velocity.dy * 0.35 + rawV.dy * 0.65,
      );
    }
    _lastPos = e.position;
    _lastTime = e.timeStamp;
    _raw += e.delta;

    if (!_gestureOwned) {
      final upward = -_raw.dy;
      final horizontal = _raw.dx.abs();
      if (upward < CountingFeel.verticalIntentSlop) return;
      if (horizontal > upward * 2.2 &&
          upward < CountingFeel.verticalIntentSlop * 1.5) {
        return;
      }
      _gestureOwned = true;
    }

    _applyBillVisual();

    if (-_billOffset.dy >= CountingFeel.swipeCompleteDistance) {
      _resolve(success: true);
    }
  }

  void _promoteBufferIfValid() {
    final buf = _buffer;
    if (buf == null || !_inputReady || _resolving) return;
    final age = DateTime.now().difference(buf.createdAt);
    if (age > CountingFeel.gestureBufferWindow) {
      _buffer = null;
      return;
    }
    final upward = -buf.raw.dy;
    if (upward < CountingFeel.verticalIntentSlop) return;

    _bufferTimer?.cancel();
    _buffer = null;
    _activePointer = buf.pointer;
    _raw = buf.raw;
    _velocity = buf.velocity;
    _gestureOwned = true;
    _applyBillVisual();
    if (-_billOffset.dy >= CountingFeel.swipeCompleteDistance) {
      _resolve(success: true);
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    if (_buffer != null && e.pointer == _buffer!.pointer) {
      _buffer = null;
      _bufferTimer?.cancel();
      return;
    }
    if (e.pointer != _activePointer) return;
    // Release pointer lock immediately on up — do not wait for audio/animation.
    final pointer = e.pointer;
    _finishGesture();
    // If finish did not already clear (e.g. unused), force release.
    if (_activePointer == pointer) {
      _activePointer = null;
    }
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (_buffer != null && e.pointer == _buffer!.pointer) {
      _buffer = null;
      _bufferTimer?.cancel();
      return;
    }
    if (e.pointer != _activePointer) return;
    // Always drop the lock on cancel so the next finger can start immediately.
    _activePointer = null;
    _gestureOwned = false;
    if (_lifted || _billOffset != Offset.zero) {
      _animateReturn(playTap: false);
    } else {
      _resolving = false;
      _clearGestureState();
      if (mounted) setState(() {});
      if (_remaining > 0) _inputReady = true;
    }
  }

  void _finishGesture() {
    if (_resolving) return;

    if (!_gestureOwned) {
      _clearGestureState();
      if (mounted) setState(() {});
      return;
    }

    final upwardSpeed = -_velocity.dy;
    final farEnough =
        -_billOffset.dy >= CountingFeel.swipeCompleteDistance;
    final fastEnough =
        upwardSpeed >= CountingFeel.upwardVelocityThreshold;
    _resolve(success: farEnough || fastEnough);
  }

  void _resolve({required bool success}) {
    if (_resolving) return;
    _resolving = true;
    // Capture then release pointer lock immediately — next finger can start
    // as soon as input is ready; do not wait for sound or exit animation.
    _commitPointerId = _activePointer;
    _activePointer = null;

    final result = TopBillSwipeResult(
      success: success,
      offset: _billOffset,
      rotation: _billRotation,
      velocity: _velocity,
    );

    if (success) {
      _onSwipeSuccess(result);
    } else {
      _setCompression(0, springBack: true, success: false);
      _animateReturn(playTap: true);
    }
  }

  void _animateReturn({required bool playTap}) {
    if (playTap) _audio.playFailedReturn();
    _returnController.duration = CountingFeel.failedReturnDuration;
    _returnOffset =
        Tween<Offset>(begin: _billOffset, end: Offset.zero).animate(
      CurvedAnimation(parent: _returnController, curve: Curves.easeOutCubic),
    );
    _returnRotation = Tween<double>(begin: _billRotation, end: 0).animate(
      CurvedAnimation(parent: _returnController, curve: Curves.easeOutCubic),
    );
    _returnScale = Tween<double>(begin: _billScale, end: 1).animate(
      CurvedAnimation(parent: _returnController, curve: Curves.easeOutCubic),
    );
    _returnController.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      setState(() => _clearGestureState());
      _setCompression(0);
      if (_remaining > 0) _inputReady = true;
    });
  }

  void _onSwipeSuccess(TopBillSwipeResult result) {
    if (!_progressReady || !_inputReady || _remaining <= 0) {
      _clearGestureState();
      return;
    }

    // ── Commit frame: counters, sound, haptic, exit, feedback together ──
    _inputReady = false;
    _milestoneHapticThisCommit = false;
    final origin = _topBillOriginLocal();
    final billW = _billWidth;
    final variation = DepartingBillVariation.random(
      _rng,
      avoidSign: _lastExitDriftSign,
    );
    _lastExitDriftSign = variation.driftSign;

    final seq = ++_commitSequence;
    final pointer = _commitPointerId;
    if (kDebugMode) {
      debugPrint('[MONEY_INPUT] commit sequence=$seq pointer=$pointer');
    }

    // One gesture → one economy transaction (may process multiple bills).
    final economy = _progress.countBills(_progress.billsPerSwipe);
    final stackCompleted = economy.stackCompleted;
    final billsProcessed = math.max(1, economy.billsProcessed);
    final departingDenom = economy.startingDenominationId;

    _sessionMetrics.ensureStarted();
    _sessionMetrics.manualSwipesCommitted += 1;
    _sessionMetrics.manualBillsProcessed += economy.billsProcessed;
    _sessionMetrics.cashEarnedThisSessionCents += economy.totalEarnedCents;
    if (economy.completedStacks > 0) {
      _sessionMetrics.stacksCompletedThisSession += economy.completedStacks;
    }

    // Sound + light haptic exactly once per swipe (not per bill).
    _audio.playSuccessfulCount(commitSequence: seq);
    if (CountingFeel.hapticsEnabled) {
      HapticFeedback.selectionClick();
    }

    setState(() {
      _sessionSwipeCount += 1;
      _topBillGeneration++;
      _dragCompression = math.max(_dragCompression, 0.85);
      _raw = Offset.zero;
      _billOffset = Offset.zero;
      _billRotation = 0;
      _billScale = 1;
      _lifted = false;
      _peelProgress = 0;
      _gestureOwned = false;
      _velocity = Offset.zero;
      _resolving = false;
    });

    _setCompression(0, springBack: true, success: true);
    _pulseCashEarned();
    _spawnDepartingBill(
      result,
      origin,
      stackCompleted,
      variation,
      billsProcessed: billsProcessed,
      denominationId: departingDenom,
    );
    _spawnFloatingPlus(
      origin + Offset(billW * 0.42, 4) + Offset(result.offset.dx * 0.3, 0),
      variation.horizontalDrift,
      label: MoneyFormatter.formatSignedCents(economy.manualEarningsCents),
    );
    _updateStreak();
    _updateInstructionFade();

    if (stackCompleted) {
      _onStackCompleteFeedback(
        economy.completionBonusCents,
        completedDenominationId: economy.startingDenominationId,
      );
    } else {
      _scheduleNextAccept();
    }
  }

  void _scheduleNextAccept() {
    _acceptTimer?.cancel();
    _acceptTimer = Timer(CountingFeel.nextBillAcceptDelay, () {
      if (!mounted) return;
      setState(() => _inputReady = true);
      _promoteBufferIfValid();
    });
  }

  void _spawnDepartingBill(
    TopBillSwipeResult result,
    Offset origin,
    bool isFinal,
    DepartingBillVariation variation, {
    int billsProcessed = 1,
    DenominationId denominationId = DenominationId.one,
  }) {
    final id = ++_overlaySeq;
    final w = _billWidth;
    final h = _billHeight;
    _departingCount++;
    late _MoneyCountingScreenEntry entry;
    entry = _MoneyCountingScreenEntry(id, (remove) {
      return DepartingBill(
        key: ValueKey('departing-$id'),
        width: w,
        height: h,
        startOffset: result.offset,
        startRotation: result.rotation,
        velocity: result.velocity,
        origin: origin,
        isFinalBill: isFinal,
        variation: variation,
        billsProcessed: billsProcessed,
        denominationId: denominationId,
        onCompleted: remove,
      );
    });
    setState(() {
      _overlays.add(entry);
      _trimOverlays();
    });
  }

  void _spawnFloatingPlus(
    Offset origin,
    double drift, {
    required String label,
    bool automatic = false,
  }) {
    final id = ++_overlaySeq;
    if (automatic) {
      _autoFloatingCount++;
    } else {
      _floatingCount++;
    }
    late _MoneyCountingScreenEntry entry;
    entry = _MoneyCountingScreenEntry(id, (remove) {
      return FloatingMoneyFeedback(
        key: ValueKey('float-$id'),
        origin: origin,
        horizontalDrift: drift,
        label: label,
        automatic: automatic,
        onCompleted: remove,
      );
    });
    setState(() {
      _overlays.add(entry);
      _trimOverlays();
    });
  }

  void _spawnAutoFloating(int earningsCents) {
    if (_autoFloatingCount >= _maxAutoFloating) return;
    final origin = _autoMachineFeedbackOriginLocal();
    _spawnFloatingPlus(
      origin,
      (_rng.nextDouble() * 2 - 1) * 10,
      label: MoneyFormatter.formatAutoEarningsLabel(earningsCents),
      automatic: true,
    );
  }

  UpgradePurchaseResult _purchaseUpgrade(UpgradeId id) {
    if (_metaInteractionLocked) {
      return UpgradePurchaseResult.insufficientFunds;
    }
    final before = _progress.totalCashCents;
    final result = switch (id) {
      UpgradeId.billsPerSwipe => _progress.purchaseBillsPerSwipeUpgrade(),
      UpgradeId.billEarnings => _progress.purchaseBillEarningsUpgrade(),
      UpgradeId.stackBonus => _progress.purchaseStackBonusUpgrade(),
      UpgradeId.autoCounter => _progress.purchaseAutoCounterUpgrade(),
    };

    if (!mounted) return result;

    switch (result) {
      case UpgradePurchaseResult.purchased:
        final spent = before - _progress.totalCashCents;
        if (spent > 0) {
          _sessionMetrics.cashSpentThisSessionCents += spent;
        }
        _pulseCashSpent();
        setState(() {});
      case UpgradePurchaseResult.insufficientFunds:
        final status = _progress.statusFor(id);
        final need = math.max(
          0,
          (status.nextCostCents ?? 0) - _progress.totalCashCents,
        );
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              'Need ${MoneyFormatter.formatCents(need)} more',
            ),
            duration: const Duration(milliseconds: 1100),
            behavior: SnackBarBehavior.floating,
          ),
        );
      case UpgradePurchaseResult.maxLevel:
        setState(() {});
    }
    return result;
  }

  void _trimOverlays() {
    while (_overlays.length >
        CountingFeel.maxDepartingBills + CountingFeel.maxFloatingFeedback) {
      _overlays.removeAt(0);
    }
    _departingCount = math.min(_departingCount, _overlays.length);
    _floatingCount = math.min(_floatingCount, _overlays.length);
  }

  void _pulseCashEarned() {
    _cashPulseIsSpend = false;
    _pulseCounterSoft();
  }

  void _pulseCashSpent() {
    _cashPulseIsSpend = true;
    if (_counterPulseController.isAnimating &&
        _counterPulseController.value < 0.55) {
      _counterPulseController.forward(from: 0);
      return;
    }
    _counterPulseController.forward(from: 0);
  }

  void _pulseCounterSoft() {
    // Reinforce rather than hard-restart mid-pulse to avoid jitter.
    if (_counterPulseController.isAnimating &&
        _counterPulseController.value < 0.55) {
      return;
    }
    _counterPulseController.forward(from: 0);
  }

  void _updateInstructionFade() {
    if (_sessionSwipeCount >= CountingFeel.instructionFadeAfterCounts &&
        _instructionFadeController.value < 1) {
      _instructionFadeController.forward();
    }
  }

  void _updateStreak() {
    _streakTimer?.cancel();
    setState(() => _streak += 1);
    _streakTimer = Timer(CountingFeel.streakTimeout, () {
      if (!mounted) return;
      setState(() => _streak = 0);
    });

    final s = _streak;
    if (s == CountingFeel.streakPulseSoft) {
      _pulseCounterSoft();
    } else if (s == CountingFeel.streakPulseMedium) {
      _pulseCounterSoft();
      _pulseStack(0.7);
    } else if (s == CountingFeel.streakSmooth) {
      _showBanner('Smooth!');
      _pulseCounterSoft();
    } else if (s == CountingFeel.streakPulseStrong) {
      _pulseStack(1.0);
      _pulseCounterSoft();
    } else if (s == CountingFeel.streakBurst) {
      _pulseStack(1.25);
      _pulseCounterSoft();
      _showBanner('100!');
      // Stronger milestone haptic once — skip if we already clicked this frame.
      if (CountingFeel.hapticsEnabled && !_milestoneHapticThisCommit) {
        _milestoneHapticThisCommit = true;
        HapticFeedback.lightImpact();
      }
    }
  }

  void _pulseStack(double strength) {
    _stackPulseController
      ..duration = Duration(milliseconds: (280 + 60 * strength).round())
      ..forward(from: 0);
  }

  void _showBanner(String text, {Duration? duration}) {
    setState(() {
      _bannerText = text;
      _bannerDuration = duration ?? CountingFeel.smoothBannerDuration;
      _bannerSeq++;
    });
  }

  void _onStackCompleteFeedback(
    int bonusCents, {
    bool playHaptic = true,
    DenominationId? completedDenominationId,
  }) {
    final bonusLabel = MoneyFormatter.formatCents(bonusCents);
    final denom = Denominations.byId(
      completedDenominationId ?? _progress.currentStackDenominationId,
    );
    _showBanner(
      'Stack complete\n+$bonusLabel bonus\n${denom.displayLabel} stack counted',
      duration: CountingFeel.stackCompleteBannerDuration,
    );
    _pulseStack(1.4);
    if (playHaptic && CountingFeel.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    // Next stack is already started by progress — resume input quickly.
    _scheduleNextAccept();
  }

  @override
  Widget build(BuildContext context) {
    if (!_progressReady) {
      final loadingEnv = WorkspaceEnvironmentResolver.bedroomDesk;
      return Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                loadingEnv.theme.gradientTop,
                loadingEnv.theme.gradientMid,
                loadingEnv.theme.gradientBottom,
              ],
            ),
          ),
          child: const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        ),
      );
    }

    final environment =
        WorkspaceEnvironmentResolver.forBranch(_progress.branchNumber);
    final machineActive = _progress.isAppActive &&
        !_branchTransitionActive &&
        _progress.autoCounterUpgradeLevel > 0;

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              label: 'Workspace: ${environment.displayName}',
              child: AnimatedSwitcher(
                duration: _branchTransitionActive
                    ? const Duration(milliseconds: 420)
                    : Duration.zero,
                child: WorkspaceEnvironmentBackground(
                  key: ValueKey(environment.id),
                  environment: environment,
                  reputationPoints: _progress.reputationPoints,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _buildHeader(environment),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final layout = _layoutFor(constraints);
                      _billWidth = layout.billWidth;
                      _billHeight = layout.billHeight;

                      final stackLeft =
                          (constraints.maxWidth - layout.billWidth) / 2;
                      final machineWidth = math
                          .min(
                            88.0,
                            math.max(52.0, constraints.maxWidth * 0.2),
                          )
                          .toDouble();
                      final spaceRight = constraints.maxWidth -
                          (stackLeft + layout.billWidth);
                      final machineOnRight = spaceRight >= machineWidth + 6;
                      final machineLeft = machineOnRight
                          ? stackLeft + layout.billWidth + 4
                          : math.max(4.0, stackLeft - machineWidth - 4);
                      final machineTop =
                          layout.stackTop + layout.billHeight * 0.42;

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: Listener(
                              key: _gestureLayerKey,
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: _onPointerDown,
                              onPointerMove: _onPointerMove,
                              onPointerUp: _onPointerUp,
                              onPointerCancel: _onPointerCancel,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // Soft contact scrim behind the stack for
                                  // denomination readability on every env.
                                  Positioned(
                                    top: layout.stackTop - 4,
                                    left: stackLeft - 8,
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(
                                            alpha: environment.id ==
                                                    WorkspaceEnvironmentId
                                                        .privateVault
                                                ? 0.22
                                                : 0.06,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: SizedBox(
                                          width: layout.billWidth + 16,
                                          height: layout.stackHeight + 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: layout.stackTop,
                                    left: stackLeft,
                                    child: SizedBox(
                                      key: _stackAreaKey,
                                      width: layout.billWidth,
                                      height: layout.stackHeight,
                                      child: Stack(
                                        alignment: Alignment.topCenter,
                                        clipBehavior: Clip.none,
                                        children: [
                                          Positioned(
                                            top: 8,
                                            child: CashStack(
                                              remainingBills: _remaining,
                                              startingBills: _progress
                                                  .currentStackStartingBills,
                                              billWidth: layout.billWidth,
                                              billHeight: layout.billHeight,
                                              compression: _dragCompression,
                                              impulse: _impulse,
                                              denominationId: _progress
                                                  .currentStackDenominationId,
                                            ),
                                          ),
                                          if (_remaining > 0)
                                            Positioned(
                                              top: 0,
                                              child: SettlingTopBillHost(
                                                settleKey: _topBillGeneration,
                                                child: TopBillVisual(
                                                  key: ValueKey(
                                                    'top-$_topBillGeneration-'
                                                    '${_progress.currentStackDenominationId.name}',
                                                  ),
                                                  width: layout.billWidth,
                                                  height: layout.billHeight,
                                                  offset: _billOffset,
                                                  rotation: _billRotation,
                                                  scale: _billScale,
                                                  peelProgress: _peelProgress,
                                                  lifted: _lifted,
                                                  denominationId: _progress
                                                      .currentStackDenominationId,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),

                                  Positioned(
                                    top: machineTop,
                                    left: machineLeft,
                                    child: Column(
                                      crossAxisAlignment:
                                          machineOnRight
                                              ? CrossAxisAlignment.start
                                              : CrossAxisAlignment.end,
                                      children: [
                                        AutoCounterMachine(
                                          autoLevel: _progress
                                              .autoCounterUpgradeLevel,
                                          rateMilliBillsPerSecond: _progress
                                              .effectiveAutoRateMilliBillsPerSecond,
                                          denominationId: _progress
                                              .currentStackDenominationId,
                                          environment: environment,
                                          active: machineActive,
                                          overdriveActive:
                                              _progress.isOverdriveActive &&
                                                  machineActive,
                                          width: machineWidth,
                                        ),
                                        if (_progress.isOverdriveAvailable) ...[
                                          const SizedBox(height: 6),
                                          OverdriveMeter(
                                            progress: _progress,
                                            darkSurface: environment.id ==
                                                WorkspaceEnvironmentId
                                                    .privateVault,
                                          ),
                                        ],
                                        if (_overdriveFlashText != null) ...[
                                          const SizedBox(height: 4),
                                          IgnorePointer(
                                            child: Text(
                                              _overdriveFlashText!,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                height: 1.15,
                                                color: _hudInk(environment),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),

                                  if (_remaining > 0)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 18,
                                      child: AnimatedBuilder(
                                        animation: _instructionFadeController,
                                        builder: (context, child) {
                                          final t =
                                              _instructionFadeController.value;
                                          final opacity = 0.55 +
                                              (CountingFeel
                                                          .instructionFadedOpacity -
                                                      0.55) *
                                                  t;
                                          return Opacity(
                                            opacity: opacity.clamp(0.0, 1.0),
                                            child: child,
                                          );
                                        },
                                        child: Text(
                                          'Swipe up to count',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: _hudInk(environment)
                                                .withValues(alpha: 0.85),
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ),
                                    ),

                                  if (_bannerText != null)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      top: constraints.maxHeight * 0.08,
                                      child: FeelBanner(
                                        key: ValueKey('banner-$_bannerSeq'),
                                        text: _bannerText!,
                                        duration: _bannerDuration,
                                        onCompleted: () {
                                          if (mounted) {
                                            setState(() => _bannerText = null);
                                          }
                                        },
                                      ),
                                    ),

                                  Positioned(
                                    left: 12,
                                    right: 12,
                                    top: constraints.maxHeight * 0.18,
                                    child: DenominationUnlockBannerHost(
                                      key: _unlockHostKey,
                                      progress: _progress,
                                      onUnlockedSideEffect: (ids) {
                                        for (final id in ids) {
                                          _sessionMetrics.noteUnlock(id.name);
                                        }
                                      },
                                    ),
                                  ),

                                  ..._overlays.map((entry) {
                                    return entry.builder(() {
                                      if (!mounted) return;
                                      setState(() {
                                        _overlays.removeWhere(
                                          (e) => e.id == entry.id,
                                        );
                                        _departingCount = math.min(
                                          _departingCount,
                                          _overlays.length,
                                        );
                                        _floatingCount = math.min(
                                          _floatingCount,
                                          _overlays.length,
                                        );
                                        _autoFloatingCount = math.min(
                                          _autoFloatingCount,
                                          _overlays.length,
                                        );
                                      });
                                    });
                                  }),
                                ],
                              ),
                            ),
                          ),
                          if (kDebugMode)
                            Positioned(
                              left: 8,
                              bottom: 8,
                              child: DebugBalancePanel(
                                progress: _progress,
                                metrics: _sessionMetrics,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                IgnorePointer(
                  ignoring: _metaInteractionLocked,
                  child: IncrementalUpgradeDock(
                    progress: _progress,
                    onPurchase: _purchaseUpgrade,
                  ),
                ),
              ],
            ),
          ),
          if (_branchTransitionActive && _branchTransitionResult != null)
            Positioned.fill(
              child: BranchOpeningOverlay(
                key: ValueKey(
                  'branch-open-${_branchTransitionResult!.branchNumberAfter}-'
                  '${_branchTransitionResult!.reputationAfter}',
                ),
                result: _branchTransitionResult!,
                onCompleted: _endBranchTransition,
              ),
            ),
        ],
      ),
    );
  }

  Color _hudInk(WorkspaceEnvironmentDefinition environment) {
    return environment.id == WorkspaceEnvironmentId.privateVault
        ? const Color(0xFFE8E4D8)
        : const Color(0xFF1A3D14);
  }

  Widget _buildHeader(WorkspaceEnvironmentDefinition environment) {
    final denom = Denominations.byId(_progress.currentStackDenominationId);
    final stackValue =
        MoneyFormatter.formatCents(_progress.stackBaseValueCents);
    final bonus =
        MoneyFormatter.formatCents(_progress.stackCompletionBonusCents);
    final remainingLabel = _remaining.toString();
    final ink = _hudInk(environment);
    final accent = environment.id == WorkspaceEnvironmentId.privateVault
        ? const Color(0xFFC4A35A)
        : const Color(0xFF2F6B28);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: _counterPulseController,
                  builder: (context, child) {
                    final t = Curves.easeOut
                        .transform(_counterPulseController.value);
                    final amplitude = _cashPulseIsSpend
                        ? 0.035
                        : (CountingFeel.counterPulseScale - 1.0);
                    final s = _cashPulseIsSpend
                        ? 1.0 - math.sin(t * math.pi) * amplitude
                        : 1.0 + math.sin(t * math.pi) * amplitude;
                    return Transform.scale(scale: s, child: child);
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: environment.theme.hudScrim,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Text(
                        MoneyFormatter.formatCentsForHud(
                          _progress.totalCashCents,
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    BranchStatusChip(
                      progress: _progress,
                      onTap: _openBranchOffice,
                    ),
                    IgnorePointer(
                      ignoring: _metaInteractionLocked,
                      child: ContractsStatusChip(
                        progress: _progress,
                        onTap: _openContracts,
                        darkSurface: environment.id ==
                            WorkspaceEnvironmentId.privateVault,
                      ),
                    ),
                  ],
                ),
                if (_reputationBonusHint != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _reputationBonusHint!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: accent.withValues(alpha: 0.85),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  '$remainingLabel × ${denom.displayLabel} remaining',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Stack $stackValue · Bonus $bonus',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: ink.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(height: 8),
                IgnorePointer(
                  ignoring: _metaInteractionLocked,
                  child: DenominationSelectorBar(progress: _progress),
                ),
                if (_progress.baseAutoRateMilliBillsPerSecond > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    MoneyFormatter.formatAutoHudWithOverdrive(
                      baseMilliBillsPerSec:
                          _progress.baseAutoRateMilliBillsPerSecond,
                      effectiveMilliBillsPerSec:
                          _progress.effectiveAutoRateMilliBillsPerSecond,
                      overdriveActive: _progress.isOverdriveActive,
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                      color: accent.withValues(alpha: 0.8),
                    ),
                  ),
                ],
                if (_streak >= 3) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Streak $_streak',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: accent.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (kDebugMode)
            TextButton(
              onPressed: _metaInteractionLocked ? null : _confirmResetProgress,
              style: TextButton.styleFrom(
                foregroundColor: ink,
                minimumSize: const Size(64, 44),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: const Text(
                'Reset\nProgress',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, height: 1.15),
              ),
            ),
        ],
      ),
    );
  }
}
