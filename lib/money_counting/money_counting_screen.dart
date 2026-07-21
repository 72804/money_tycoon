import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cash_stack.dart';
import 'counting_feel.dart';
import 'departing_bill.dart';
import 'floating_money_feedback.dart';
import 'money_counting_audio.dart';
import 'swipeable_top_bill.dart';

/// Focused prototype screen for the money-counting swipe mechanic.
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
    with TickerProviderStateMixin {
  int _remaining = CountingFeel.initialBillCount;
  int _counted = 0;
  int _streak = 0;
  int _topBillGeneration = 0;
  bool _inputReady = true;
  bool _completed = false;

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
  int _bannerSeq = 0;

  final MoneyCountingAudioController _audio = MoneyCountingAudioController();
  final math.Random _rng = math.Random();
  int? _lastExitDriftSign;
  bool _milestoneHapticThisCommit = false;
  int _commitSequence = 0;
  int? _commitPointerId;

  @override
  void initState() {
    super.initState();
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
    unawaited(_audio.preload());
  }

  @override
  void dispose() {
    _streakTimer?.cancel();
    _acceptTimer?.cancel();
    _bufferTimer?.cancel();
    _compressController.dispose();
    _counterPulseController.dispose();
    _stackPulseController.dispose();
    _returnController.dispose();
    _instructionFadeController.dispose();
    unawaited(_audio.dispose());
    super.dispose();
  }

  void _reset() {
    _streakTimer?.cancel();
    _acceptTimer?.cancel();
    _bufferTimer?.cancel();
    _returnController.stop();
    _clearGestureState();
    _audio.playReset();
    setState(() {
      _remaining = CountingFeel.initialBillCount;
      _counted = 0;
      _streak = 0;
      _topBillGeneration++;
      _inputReady = true;
      _completed = false;
      _dragCompression = 0;
      _impulse = 0;
      _peelProgress = 0;
      _overlays.clear();
      _departingCount = 0;
      _floatingCount = 0;
      _bannerText = null;
      _buffer = null;
    });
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
    if (_completed || _remaining <= 0 || _resolving) return;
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
    if (!_inputReady || _completed || _remaining <= 0) return;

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
      if (!_completed && _remaining > 0) _inputReady = true;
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
      if (!_completed && _remaining > 0) _inputReady = true;
    });
  }

  void _onSwipeSuccess(TopBillSwipeResult result) {
    if (!_inputReady || _remaining <= 0 || _completed) {
      _clearGestureState();
      return;
    }

    // ── Commit frame: counters, sound, haptic, exit, feedback together ──
    _inputReady = false;
    _milestoneHapticThisCommit = false;
    final wasLast = _remaining == 1;
    final origin = _topBillOriginLocal();
    final billW = _billWidth;
    final variation = DepartingBillVariation.random(
      _rng,
      avoidSign: _lastExitDriftSign,
    );
    _lastExitDriftSign = variation.driftSign;

    final seq = ++_commitSequence;
    final pointer = _commitPointerId;
    debugPrint('[MONEY_INPUT] commit sequence=$seq pointer=$pointer');

    // Sound + light haptic exactly on commit (before milestone extras).
    // Non-blocking — never wait for audio before accepting the next swipe.
    _audio.playSuccessfulCount(commitSequence: seq);
    if (CountingFeel.hapticsEnabled) {
      HapticFeedback.selectionClick();
    }

    setState(() {
      _remaining -= 1;
      _counted += CountingFeel.billValue;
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
    _pulseCounterSoft();
    _spawnDepartingBill(result, origin, wasLast, variation);
    _spawnFloatingPlus(
      origin + Offset(billW * 0.42, 4) + Offset(result.offset.dx * 0.3, 0),
      variation.horizontalDrift,
    );
    _updateStreak();
    _updateInstructionFade();

    if (wasLast) {
      _onStackComplete();
    } else {
      _scheduleNextAccept();
    }
  }

  void _scheduleNextAccept() {
    _acceptTimer?.cancel();
    _acceptTimer = Timer(CountingFeel.nextBillAcceptDelay, () {
      if (!mounted || _completed) return;
      setState(() => _inputReady = true);
      _promoteBufferIfValid();
    });
  }

  void _spawnDepartingBill(
    TopBillSwipeResult result,
    Offset origin,
    bool isFinal,
    DepartingBillVariation variation,
  ) {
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
        onCompleted: remove,
      );
    });
    setState(() {
      _overlays.add(entry);
      _trimOverlays();
    });
  }

  void _spawnFloatingPlus(Offset origin, double drift) {
    final id = ++_overlaySeq;
    _floatingCount++;
    late _MoneyCountingScreenEntry entry;
    entry = _MoneyCountingScreenEntry(id, (remove) {
      return FloatingMoneyFeedback(
        key: ValueKey('float-$id'),
        origin: origin,
        horizontalDrift: drift,
        onCompleted: remove,
      );
    });
    setState(() {
      _overlays.add(entry);
      _trimOverlays();
    });
  }

  void _trimOverlays() {
    while (_overlays.length >
        CountingFeel.maxDepartingBills + CountingFeel.maxFloatingFeedback) {
      _overlays.removeAt(0);
    }
    _departingCount = math.min(_departingCount, _overlays.length);
    _floatingCount = math.min(_floatingCount, _overlays.length);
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
    if (_counted >= CountingFeel.instructionFadeAfterCounts &&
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

  void _showBanner(String text) {
    setState(() {
      _bannerText = text;
      _bannerSeq++;
    });
  }

  void _onStackComplete() {
    setState(() {
      _completed = true;
      _inputReady = false;
      _bannerText = 'Stack counted!';
      _bannerSeq++;
    });
    _pulseStack(1.4);
    if (CountingFeel.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
  }

  String _formatMoney(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final fromEnd = s.length - i;
      buf.write(s[i]);
      if (fromEnd > 1 && fromEnd % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFE8F0E2),
              Color(0xFFD2E0C8),
              Color(0xFFC3D4B6),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final layout = _layoutFor(constraints);
                    _billWidth = layout.billWidth;
                    _billHeight = layout.billHeight;

                    return Listener(
                      key: _gestureLayerKey,
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onPointerDown,
                      onPointerMove: _onPointerMove,
                      onPointerUp: _onPointerUp,
                      onPointerCancel: _onPointerCancel,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            top: layout.stackTop,
                            left: (constraints.maxWidth - layout.billWidth) / 2,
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
                                      billWidth: layout.billWidth,
                                      billHeight: layout.billHeight,
                                      compression: _dragCompression,
                                      impulse: _impulse,
                                    ),
                                  ),
                                  if (_remaining > 0)
                                    Positioned(
                                      top: 0,
                                      child: SettlingTopBillHost(
                                        settleKey: _topBillGeneration,
                                        child: TopBillVisual(
                                          key: ValueKey(
                                            'top-$_topBillGeneration',
                                          ),
                                          width: layout.billWidth,
                                          height: layout.billHeight,
                                          offset: _billOffset,
                                          rotation: _billRotation,
                                          scale: _billScale,
                                          peelProgress: _peelProgress,
                                          lifted: _lifted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),

                          if (!_completed && _remaining > 0)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 18,
                              child: AnimatedBuilder(
                                animation: _instructionFadeController,
                                builder: (context, child) {
                                  final t = _instructionFadeController.value;
                                  final opacity = 0.55 +
                                      (CountingFeel.instructionFadedOpacity -
                                              0.55) *
                                          t;
                                  return Opacity(
                                    opacity: opacity.clamp(0.0, 1.0),
                                    child: child,
                                  );
                                },
                                child: const Text(
                                  'Swipe up to count',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1A3D14),
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ),

                          if (_completed)
                            Positioned(
                              left: 24,
                              right: 24,
                              bottom: 28,
                              child: Column(
                                children: [
                                  const Text(
                                    'All 1,000 bills counted',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1A3D14),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Tap Reset to count again',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: const Color(0xFF1A3D14)
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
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
                                onCompleted: () {
                                  if (mounted && !_completed) {
                                    setState(() => _bannerText = null);
                                  }
                                },
                              ),
                            ),

                          ..._overlays.map((entry) {
                            return entry.builder(() {
                              if (!mounted) return;
                              setState(() {
                                _overlays.removeWhere((e) => e.id == entry.id);
                                _departingCount =
                                    math.min(_departingCount, _overlays.length);
                                _floatingCount =
                                    math.min(_floatingCount, _overlays.length);
                              });
                            });
                          }),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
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
                    // Peak then ease back — small pulse, no jitter restart.
                    final s = 1.0 +
                        math.sin(t * math.pi) *
                            (CountingFeel.counterPulseScale - 1.0);
                    return Transform.scale(scale: s, child: child);
                  },
                  child: Text(
                    '\$${_formatMoney(_counted)} counted',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1A3D14),
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_formatMoney(_remaining)} bills remaining',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.7),
                  ),
                ),
                if (_streak >= 3) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Streak $_streak',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF2F6B28).withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: _reset,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF1A3D14),
              minimumSize: const Size(64, 44),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
  }
}
