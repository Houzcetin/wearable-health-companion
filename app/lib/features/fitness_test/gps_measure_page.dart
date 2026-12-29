part of 'fitness_test_screens.dart';

/// Measures one test with the phone's GPS: permission, waiting for the signal,
/// the running test, and what to do when it could not be measured.
class _MeasurePage extends ConsumerStatefulWidget {
  const _MeasurePage({
    required this.guide,
    required this.onRunning,
    required this.onMeasured,
    required this.onManual,
  });
  final TestGuide guide;

  /// Whether leaving now would lose a running test.
  final ValueChanged<bool> onRunning;
  final ValueChanged<GpsTestResult> onMeasured;
  final VoidCallback onManual;

  @override
  ConsumerState<_MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends ConsumerState<_MeasurePage> {
  late GpsTestMeter _meter = GpsTestMeter(widget.guide.kind);
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<GpsFix>? _fixes;
  Timer? _ticker;
  GpsAccess? _access;

  /// Check access again on return, but only from a settings page: the
  /// permission dialog itself also pauses and resumes the app.
  var _openedSettings = false;

  DateTime get _now => ref.read(nowProvider)();

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_openedSettings) _begin();
    });
    _begin();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stopListening();
    super.dispose();
  }

  void _stopListening() {
    unawaited(_fixes?.cancel());
    _fixes = null;
    _ticker?.cancel();
    _ticker = null;
  }

  /// Asks for access and starts looking for the signal, with a fresh meter.
  Future<void> _begin() async {
    _openedSettings = false;
    _stopListening();
    setState(() {
      _access = null;
      _meter = GpsTestMeter(widget.guide.kind);
    });
    final source = ref.read(gpsSourceProvider);
    final access = await source.requestAccess();
    if (!mounted) return;
    setState(() => _access = access);
    if (access != GpsAccess.granted) return;
    _stopListening();
    _fixes = source.fixes.listen(
      (fix) {
        _meter.add(fix, _now);
        _update();
      },
      onError: (Object _) {
        // A running test goes on: the meter ends it if no positions follow.
        if (_meter.phase(_now) == GpsTestPhase.running) return;
        _stopListening();
        if (mounted) setState(() => _access = GpsAccess.unavailable);
      },
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _meter.tick(_now);
      _update();
    });
  }

  void _start() {
    if (_meter.phase(_now) != GpsTestPhase.ready) return;
    setState(() => _meter.start(_now));
    unawaited(HapticFeedback.mediumImpact());
    widget.onRunning(true);
  }

  void _update() {
    if (!mounted) return;
    final result = _meter.result;
    if (result != null) {
      _stopListening();
      unawaited(ref.read(testFinishAlertProvider)());
      widget.onRunning(false);
      if (result.problem == null) {
        widget.onMeasured(result);
        return;
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    if (access != null && access != GpsAccess.granted) return _noAccess(access);
    if (_meter.result?.problem case final problem?) return _failed(problem);
    return switch (_meter.phase(_now)) {
      GpsTestPhase.searching || GpsTestPhase.ready => _waiting(),
      // Finished: the page is on its way out.
      GpsTestPhase.running || GpsTestPhase.finished => _running(),
    };
  }

  Widget _header(String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Kicker(widget.guide.title),
      Text(title, style: AppType.number(40)),
      const SizedBox(height: AppSpace.l),
    ],
  );

  Widget _message(IconData icon, String title, String body) {
    final amber = FitnessColors.of(context);
    return _InfoRow(
      icon: icon,
      iconColor: amber.text,
      iconBackground: amber.tint,
      title: title,
      body: body,
    );
  }

  Widget get _manualButton => TextButton(
    key: const Key('gps-manual'),
    onPressed: widget.onManual,
    child: const Text('Enter my result by hand'),
  );

  Widget _noAccess(GpsAccess access) {
    final canOpenSettings =
        access != GpsAccess.unavailable && access != GpsAccess.denied;
    return _Page(
      actions: [
        FilledButton(
          key: const Key('gps-fix-access'),
          onPressed: canOpenSettings
              ? () {
                  _openedSettings = true;
                  unawaited(ref.read(gpsSourceProvider).openSettings(access));
                }
              : _begin,
          child: Text(canOpenSettings ? 'Open settings' : 'Try again'),
        ),
        const SizedBox(height: AppSpace.xs),
        _manualButton,
      ],
      children: [
        _header('GPS is not available'),
        switch (access) {
          GpsAccess.off => _message(
            Icons.location_off_outlined,
            'Location is off',
            'Turn on location for this phone to measure the test.',
          ),
          GpsAccess.approximate => _message(
            Icons.location_searching,
            'Precise location is off',
            'An approximate location cannot measure a run. Turn on precise '
                'location for Nazir.',
          ),
          GpsAccess.unavailable => _message(
            Icons.gps_off,
            'No GPS signal from this phone',
            'Try again, or measure with a watch and enter your result by hand.',
          ),
          _ => _message(
            Icons.location_off_outlined,
            'Nazir may not use your location',
            'It is only used during the test, to measure your distance.',
          ),
        },
      ],
    );
  }

  Widget _failed(GpsTestProblem problem) => _Page(
    actions: [
      FilledButton(
        key: const Key('gps-try-again'),
        onPressed: _begin,
        child: const Text('Try again'),
      ),
      const SizedBox(height: AppSpace.xs),
      _manualButton,
    ],
    children: [
      _header('No result this time'),
      switch (problem) {
        GpsTestProblem.weakSignal => _message(
          Icons.gps_off,
          'The GPS signal was too weak',
          'It was lost for part of the test, so the distance would be wrong. '
              'Try an open route away from tall buildings and trees.',
        ),
        GpsTestProblem.tooLong => _message(
          Icons.timer_off_outlined,
          'The distance took too long',
          'The test ends after 30 minutes. If this was hard, start with the '
              '1.6 km walk.',
        ),
      },
    ],
  );

  Widget _waiting() {
    final ready = _meter.phase(_now) == GpsTestPhase.ready;
    final accuracy = _meter.accuracyM;
    final walk = widget.guide.kind == FitnessTestKind.walk1600m;
    return _Page(
      actions: [
        FilledButton(
          key: const Key('gps-start'),
          onPressed: ready ? _start : null,
          child: Text(ready ? 'Start' : 'Waiting for GPS…'),
        ),
        const SizedBox(height: AppSpace.xs),
        _manualButton,
      ],
      children: [
        _header(ready ? 'Ready' : 'Looking for GPS'),
        _message(
          ready ? Icons.gps_fixed : Icons.gps_not_fixed,
          ready ? 'GPS is accurate to ${accuracy!.ceil()} m' : 'Stand in the open',
          ready
              ? 'Tap Start and set off at once.'
              : 'It can take a minute. The signal is best away from tall '
                    'buildings and trees.',
        ),
        const SizedBox(height: AppSpace.l),
        _message(
          Icons.lock_outline,
          'You can lock the phone',
          'Keep it in your hand, on your arm or in a pocket. Do not close the '
              'app.',
        ),
        const SizedBox(height: AppSpace.l),
        _message(
          Icons.flag_outlined,
          'The test ends by itself',
          walk
              ? 'Look at the phone near the finish: you need your heart rate '
                    'right away.'
              : 'Going on a little longer does no harm: only the test counts.',
        ),
      ],
    );
  }

  Widget _running() {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final elapsed = _meter.elapsedSeconds(_now);
    final target = _meter.targetM;
    final lost = _meter.signalLost(_now);
    final metres = NumberFormat.decimalPattern('en');
    // What is left leads; what has been done so far sits under it.
    final left = target == null
        ? minutesSeconds(math.max(0, GpsTestMeter.runSeconds - elapsed))
        : metres.format(math.max(0, target - _meter.distanceM).round());
    final done = target == null
        ? '${metres.format(_meter.distanceM.round())} m so far'
        : '${minutesSeconds(elapsed)} min so far';
    final progress = target == null
        ? elapsed / GpsTestMeter.runSeconds
        : _meter.distanceM / target;
    return _Page(
      actions: [
        OutlinedButton(
          key: const Key('gps-stop'),
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Stop the test'),
        ),
      ],
      children: [
        Center(child: _Kicker(widget.guide.title)),
        const SizedBox(height: AppSpace.l),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(left, key: const Key('gps-left'), style: AppType.number(104)),
        ),
        Center(
          child: Text(
            target == null ? 'minutes left' : 'metres left',
            style: AppType.label(size: 16, color: muted),
          ),
        ),
        const SizedBox(height: AppSpace.xl),
        LinearProgressIndicator(
          value: progress.clamp(0.0, 1.0),
          minHeight: 10,
          borderRadius: BorderRadius.circular(5),
          color: FitnessColors.solid,
          backgroundColor: theme.colorScheme.surfaceContainerHigh,
        ),
        const SizedBox(height: AppSpace.m),
        Center(
          child: Text(done, key: const Key('gps-done'), style: AppType.mono(size: 20)),
        ),
        const SizedBox(height: AppSpace.xl),
        if (lost)
          _message(
            Icons.gps_off,
            'GPS signal lost',
            'Keep going. If it stays away too long, this test will not count.',
          ),
      ],
    );
  }
}
