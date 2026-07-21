/// Centralized feel-tuning for the money-counting swipe prototype.
///
/// Tweak these values to change how addictive / responsive the mechanic feels.
/// Each constant notes what happens when you raise or lower it.
class CountingFeel {
  CountingFeel._();

  // ── Stack ──────────────────────────────────────────────────────────────

  /// Bills per fresh gameplay stack (economy). Visual thickness uses normalized progress.
  static const int initialBillCount = 100;

  /// Dollar value of one bill for legacy feel labels (economy uses cents).
  static const int billValue = 1;

  /// Bill width as a fraction of available screen width (target ~78–84%).
  /// Raise = bigger bill; lower = more margin / less clipping risk.
  static const double billWidthFraction = 0.81;

  /// Intrinsic banknote aspect ratio (width / height). Keep stable.
  static const double billAspectRatio = 220 / 108;

  /// Reference width the stack-body heights were authored against.
  /// Used to scale thickness/gaps with responsive bill size.
  static const double referenceBillWidth = 220;

  /// Visual center of the stack as a fraction of the gesture area height.
  /// Raise = lower on screen (easier thumb); lower = higher reach.
  static const double stackCenterYFraction = 0.64;

  /// Max visual thickness of the stack body (px) at [referenceBillWidth].
  /// Raise = taller pile; lower = flatter pile. Scales with bill width.
  static const double maxStackBodyHeight = 72;

  /// Minimum visible stack-body height so the pile never vanishes early.
  /// Raise = thicker leftover; lower = closer to disappearing.
  static const double minStackBodyHeight = 6;

  /// How many discrete bill layers sit above the stack body for depth.
  /// Raise = richer top; lower = cheaper but flatter.
  static const int visibleTopLayers = 4;

  /// Vertical gap between the discrete top layers (px) at reference width.
  /// Raise = more separation; lower = tighter stack. Scales with bill width.
  static const double topLayerGap = 2.2;

  // ── Swipe thresholds ───────────────────────────────────────────────────

  /// Upward drag distance (px) required to count without velocity.
  /// Raise = harder commits; lower = easier short thumb flicks.
  static const double swipeCompleteDistance = 55;

  /// Upward fling velocity (px/s) that counts on release.
  /// Raise = needs snappier flicks; lower = soft releases still count.
  static const double upwardVelocityThreshold = 550;

  /// Upward travel (px) before the gesture owns the bill visually.
  /// Raise = ignores more accidental wiggles; lower = reacts sooner.
  static const double verticalIntentSlop = 10;

  /// Max horizontal drift while dragging (px).
  /// Raise = looser diagonal thumb flicks; lower = more vertical lock.
  static const double maxHorizontalDisplacement = 80;

  /// Max bill tilt during drag (radians).
  /// Raise = more dramatic twist; lower = subtler rotation.
  static const double maxBillRotation = 0.18;

  // ── Attached-to-release drag curve ─────────────────────────────────────

  /// Finger travel (px) in the initial resistance / attached zone.
  /// Raise = longer sticky peel; lower = frees sooner.
  static const double resistanceZoneDistance = 22;

  /// Bill travel multiplier while in the resistance zone (vs finger).
  /// Raise = looser early peel; lower = stickier / closer to stack.
  static const double resistanceMoveMultiplier = 0.62;

  /// Bill travel multiplier in the free-movement zone.
  /// Raise above 1 = slight overshoot vs finger; 1 = matched.
  static const double freeMoveMultiplier = 1.0;

  /// Scale applied as the bill lifts off the stack.
  /// Raise = pops more; lower = subtler lift.
  static const double liftScale = 1.028;

  /// Extra vertical squash of the bill during peel (illusion of flex).
  /// Raise = more squish; lower = flatter card feel.
  static const double peelVerticalScaleAmount = 0.018;

  /// Mild perspective tilt (radians) during peel.
  /// Raise = stronger foreshortening; lower = flatter.
  static const double peelPerspectiveTilt = 0.045;

  /// Shadow elevation boost while lifted (CustomPaint elevation units).
  /// Raise = deeper separation; lower = subtler shadow.
  static const double liftShadowBoost = 2.4;

  /// Unused legacy alias — prefer [resistanceZoneDistance].
  static const double peelZone = resistanceZoneDistance;

  /// Unused legacy alias — prefer resistance multipliers.
  static const double dragResistance = 0.22;

  // ── Stack physical reaction ────────────────────────────────────────────

  /// Max downward compression of stack body as a fraction of body height.
  /// Raise = stronger squash; lower = subtler.
  static const double stackCompressionAmount = 0.12;

  /// Absolute max stack top compression in logical pixels (~2–5).
  /// Raise = more squash; lower = denser / less reactive.
  static const double maxStackCompressionPx = 4.0;

  /// Max width expansion during compression (fraction, ~0.3–0.7%).
  /// Raise = more paper-spread; lower = rigid brick.
  static const double maxStackWidthExpansion = 0.005;

  /// Successful rebound overshoot as a fraction of compression.
  /// Raise = bouncier snap; lower = tighter settle.
  static const double stackSuccessOvershoot = 0.22;

  /// Successful stack rebound duration.
  /// Raise = floatier settle; lower = snappier paper snap.
  static const Duration stackSuccessReboundDuration =
      Duration(milliseconds: 180);

  /// Failed-return stack settle duration (less energetic than success).
  /// Raise = softer miss; lower = quicker restore.
  static const Duration stackFailedSettleDuration =
      Duration(milliseconds: 160);

  // ── Timing ─────────────────────────────────────────────────────────────

  /// Duration of a failed swipe returning to the stack.
  /// Raise = floatier miss; lower = snappier snap-back.
  static const Duration failedReturnDuration = Duration(milliseconds: 150);

  /// Duration of a successful bill flying off-screen.
  /// Raise = longer trail; lower = quicker exit (better for rapid count).
  static const Duration successfulExitDuration = Duration(milliseconds: 380);

  /// Exit-duration random variation (± fraction).
  /// Raise = more variety; lower = more consistent exits.
  static const double exitDurationJitter = 0.08;

  /// Horizontal exit drift range (± px).
  /// Raise = wilder sideways; lower = straighter up.
  static const double exitHorizontalDriftRange = 18;

  /// Additional exit rotation range (± radians ≈ ±3°).
  /// Raise = more spin; lower = calmer exits.
  static const double exitRotationJitter = 0.052;

  /// Exit scale variation (± fraction).
  /// Raise = more size variety; lower = uniform.
  static const double exitScaleJitter = 0.015;

  /// How long after a count before the next bill accepts input (~30–50ms).
  /// Raise = safer but slower; lower = faster chaining.
  static const Duration nextBillAcceptDelay = Duration(milliseconds: 40);

  /// Brief window to hold a new upward gesture started slightly early.
  /// Raise = more forgiving rapid rhythm; lower = stricter timing.
  static const Duration gestureBufferWindow = Duration(milliseconds: 70);

  /// Window between successful swipes that keeps the streak alive.
  /// Raise = more forgiving streak; lower = demands continuous speed.
  static const Duration streakTimeout = Duration(milliseconds: 1250);

  /// Final-bill exit is this factor slower/stronger than normal.
  /// Raise = more dramatic last bill; lower = same as others.
  static const double finalBillExitScale = 1.35;

  /// Max simultaneous departing-bill overlays.
  /// Raise = more trails; lower = cheaper / less clutter.
  static const int maxDepartingBills = 8;

  /// Max simultaneous floating +$1 labels.
  /// Raise = denser feedback; lower = cleaner HUD.
  static const int maxFloatingFeedback = 5;

  /// Successful counts before the swipe instruction fades down.
  /// Raise = instruction lingers; lower = fades sooner.
  static const int instructionFadeAfterCounts = 4;

  /// Instruction opacity after fade (still visible, not gone).
  /// Raise = more visible hint; lower = nearly hidden.
  static const double instructionFadedOpacity = 0.18;

  // ── Counter / floating feedback ────────────────────────────────────────

  /// Counted-money label pulse peak scale.
  /// Raise = punchier pulse; lower = subtler.
  static const double counterPulseScale = 1.032;

  /// How long floating +$1 labels live.
  /// Raise = linger longer; lower = cleaner HUD.
  static const Duration floatingFeedbackDuration = Duration(milliseconds: 360);

  /// Floating +$1 upward travel (px).
  /// Raise = flies higher; lower = stays near stack.
  static const double floatingFeedbackRise = 32;

  /// Brief "Smooth!" banner after hitting the 25-streak milestone.
  static const Duration smoothBannerDuration = Duration(milliseconds: 900);

  /// Stack-complete banner — short display while input already resumes.
  static const Duration stackCompleteBannerDuration =
      Duration(milliseconds: 480);

  /// Completion message linger before it just sits there (no auto-nav).
  static const Duration completionPulseDuration = Duration(milliseconds: 700);

  // ── Audio ──────────────────────────────────────────────────────────────

  /// Master switch for money-counting SFX (debug).
  /// Set false to silence all money-counting audio.
  static const bool audioEnabled = true;

  /// Banknote flick volume (dominant success sound).
  /// Raise = louder flick; lower = quieter.
  static const double flickVolume = 0.92;

  /// Quiet paper-tap layered under a successful flick (~35–45%).
  /// Raise = heavier paper weight; lower = flick-only feel.
  static const double successTapVolume = 0.42;

  /// Quiet tap on a failed return (~35–45%).
  /// Raise = more miss feedback; lower = near-silent miss.
  static const double failedTapVolume = 0.35;

  /// Reset-button banknote_reset volume.
  /// Raise = louder reset; lower = softer.
  static const double resetVolume = 0.85;

  /// Layer a quiet paper tap under successful flicks.
  /// Disabled for this rapid-swipe audio reliability pass.
  static const bool successPaperTapEnabled = false;

  /// Play a quiet paper tap on failed returns.
  /// Disabled for this rapid-swipe audio reliability pass.
  static const bool failedPaperTapEnabled = false;

  /// Max simultaneous AudioPlayer voices in the one-shot pool.
  /// Raise = denser overlap; lower = drops quiet taps sooner.
  static const int audioPoolSize = 6;

  /// Min gap between quiet paper taps (ms). 0 = unrestricted.
  /// Raise = less muddy tap layer; lower = denser paper.
  static const int paperTapMinIntervalMs = 55;

  /// Avoid repeating the same flick this many times in a row.
  /// Raise = more forced variety; 1 = never same twice consecutively.
  static const int maxConsecutiveSameFlick = 1;

  /// Concise `[MONEY_AUDIO]` debug logs.
  /// Set false to quiet the console.
  static const bool audioDebugLogging = true;

  // ── Haptics ────────────────────────────────────────────────────────────

  /// Whether light haptic ticks fire on successful counts.
  /// Set false to silence haptics entirely.
  static const bool hapticsEnabled = true;

  // ── Streak milestones (feel only — never change money math) ────────────

  static const int streakPulseSoft = 5;
  static const int streakPulseMedium = 10;
  static const int streakSmooth = 25;
  static const int streakPulseStrong = 50;
  static const int streakBurst = 100;

  /// Scale factor for stack thickness / gaps given the live bill width.
  static double stackScaleFor(double billWidth) =>
      billWidth / referenceBillWidth;
}
