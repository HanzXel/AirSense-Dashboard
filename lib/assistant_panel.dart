import 'package:flutter/material.dart';

import 'services/assistant_service.dart';
import 'theme.dart';

/// Floating assistant. With the `askAirSense` Cloud Function deployed it
/// answers free-text questions from the live dashboard readings using an AI
/// model. If the service cannot be reached it falls back to built-in answers
/// written from the same live values, and says so.
class AirSenseAssistant extends StatefulWidget {
  const AirSenseAssistant({
    super.key,
    this.snapshot = const AssistantSnapshot(),
    this.service = const AssistantService(),
  });

  /// What the dashboard is showing right now.
  final AssistantSnapshot snapshot;
  final AssistantService service;

  @override
  State<AirSenseAssistant> createState() => _AirSenseAssistantState();
}

class _Msg {
  const _Msg(this.text, {required this.fromUser, this.offline = false});
  final String text;
  final bool fromUser;

  /// True for answers written locally because the AI service was unreachable.
  final bool offline;
}

class _AirSenseAssistantState extends State<AirSenseAssistant> {
  static const _greeting =
      'Hello! Ask me about the readings, the forecast, connection status, '
      'or the sensor limits shown on this dashboard.';

  static const _airOkay = 'Is the air okay?';
  static const _forecastRising = 'Why is the forecast rising?';
  static const _explain = 'Explain today’s readings';
  static const _gasMeaning = 'What does Gas (relative) mean?';
  static const _disconnected = 'Why is a sensor disconnected?';
  static const _categories = 'What do prototype categories mean?';

  static const _prompts = [
    _airOkay,
    _forecastRising,
    _explain,
    _gasMeaning,
    _disconnected,
    _categories,
  ];

  /// How many earlier messages are sent along for follow-up questions.
  static const _historyTurns = 6;

  bool _open = false;
  bool _busy = false;

  /// Set when the last request failed, so the notice stays truthful.
  bool _offline = false;

  final _messages = <_Msg>[const _Msg(_greeting, fromUser: false)];
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Built-in answer used when the AI service cannot be reached.
  String _localAnswer(String prompt) => switch (prompt) {
        _airOkay => widget.snapshot.describe(),
        _forecastRising => _forecastRisingAnswer(),
        _explain => widget.snapshot.describe(),
        _gasMeaning =>
          'The MQ-135 reports relative raw sensor response. It does not identify a specific gas or provide a CO₂ ppm measurement.',
        _disconnected =>
          'The dashboard marks a device disconnected when its latest timestamp becomes stale or Firebase cannot provide a reading.',
        _categories =>
          'Low, Moderate, and High use project thresholds for demonstration. They are not an official AQI or a health or safety rating.',
        _ => 'I can’t reach the AI service right now, so I can only answer '
            'the suggested questions below.',
      };

  String _forecastRisingAnswer() {
    final confidence = widget.snapshot.confidence;
    if (widget.snapshot.trend == 'rising') {
      final confidenceNote = confidence == null || confidence == 'unknown'
          ? 'There is not enough test data to rate confidence yet.'
          : 'Forecast confidence is $confidence.';
      return 'Recent PM2.5 readings are trending upward, so the five-minute '
          'estimate follows that pattern. It is an estimate, not a guarantee. '
          '$confidenceNote';
    }
    if (widget.snapshot.trend == 'falling') {
      return 'The latest forecast is falling based on recent PM2.5 readings. '
          'Forecasts are estimates, not guarantees.';
    }
    if (widget.snapshot.trend == 'stable') {
      return 'Recent PM2.5 readings are mostly stable. Small changes can still '
          'move a short-term estimate.';
    }
    return 'There is not enough recent PM2.5 data to explain the forecast yet.';
  }

  List<ChatTurn> _history() {
    final turns = [
      for (final m in _messages.skip(1))
        if (!m.offline) ChatTurn(m.fromUser ? 'user' : 'assistant', m.text),
    ];
    return turns.length <= _historyTurns
        ? turns
        : turns.sublist(turns.length - _historyTurns);
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    final history = _history();
    _input.clear();

    // Without a configured service every question is answered locally.
    if (!widget.service.configured) {
      setState(() {
        _messages.add(_Msg(q, fromUser: true));
        _messages.add(_Msg(_localAnswer(q), fromUser: false, offline: true));
      });
      _scrollToEnd();
      return;
    }

    setState(() {
      _messages.add(_Msg(q, fromUser: true));
      _busy = true;
    });
    _scrollToEnd();

    String answer;
    var offline = false;
    try {
      answer = await widget.service
          .ask(question: q, history: history, snapshot: widget.snapshot);
    } catch (_) {
      answer = _localAnswer(q);
      offline = true;
    }
    if (!mounted) return;
    setState(() {
      _messages.add(_Msg(answer, fromUser: false, offline: offline));
      _offline = offline;
      _busy = false;
    });
    _scrollToEnd();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 520;
      final panelWidth = compact ? constraints.maxWidth - 28 : 408.0;
      final panelHeight = compact
          ? constraints.maxHeight - 104
          : constraints.maxHeight.clamp(0.0, 650.0).toDouble();

      return Stack(
        children: [
          if (_open)
            Positioned(
              right: compact ? 14 : 24,
              bottom: compact ? 84 : 96,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: panelWidth,
                  height: panelHeight,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                        color: const Color(0xFF74CDB5).withValues(alpha: 0.8)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF176C72).withValues(alpha: 0.20),
                        blurRadius: 32,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      _panelHeader(p),
                      Expanded(
                        child: ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                          children: [
                            _notice(p),
                            const SizedBox(height: 14),
                            for (final m in _messages) ...[
                              _bubble(p, m),
                              const SizedBox(height: 9),
                            ],
                            if (_busy) ...[
                              _bubble(
                                  p, const _Msg('Thinking…', fromUser: false)),
                              const SizedBox(height: 9),
                            ],
                            const SizedBox(height: 7),
                            Text('TRY ASKING',
                                style: TextStyle(
                                    color: p.muted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8)),
                            const SizedBox(height: 8),
                            for (final prompt in _prompts)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: OutlinedButton(
                                  onPressed:
                                      _busy ? null : () => _send(prompt),
                                  style: OutlinedButton.styleFrom(
                                    alignment: Alignment.centerLeft,
                                    foregroundColor: p.dark
                                        ? const Color(0xFF8BE0D2)
                                        : const Color(0xFF176F76),
                                    side: BorderSide(
                                        color: const Color(0xFF76CDBB)
                                            .withValues(alpha: 0.85)),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 11),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                  child: Text(prompt,
                                      style: const TextStyle(fontSize: 14)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _inputBar(p),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            right: compact ? 14 : 24,
            bottom: compact ? 14 : 24,
            child: _launcher(p, compact),
          ),
        ],
      );
    });
  }

  Widget _panelHeader(Palette p) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        decoration: BoxDecoration(
          color: p.dark ? const Color(0xFF173B42) : const Color(0xFFE8F7F1),
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(children: [
          const _AssistantAvatar(size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AirSense assistant',
                    style: TextStyle(
                        color: p.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                    widget.service.configured && !_offline
                        ? 'AI ASSISTANT · BETA'
                        : 'PROTOTYPE PREVIEW',
                    style: TextStyle(
                        color: p.dark
                            ? const Color(0xFF8BE0BD)
                            : const Color(0xFF24855F),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close assistant',
            onPressed: () => setState(() => _open = false),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
      );

  Widget _notice(Palette p) {
    final live = widget.service.configured && !_offline;
    final title = live
        ? 'AI answers from your live readings.'
        : widget.service.configured
            ? 'AI service not reachable.'
            : 'AI model planned—not connected yet.';
    final body = live
        ? 'Answers are AI-generated from the values on this screen. They can '
            'be wrong and are not health or safety advice.'
        : 'Showing built-in answers written from the current readings, not '
            'live AI chat.';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.dark ? const Color(0xFF193D3A) : const Color(0xFFE6F6EF),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  color: p.dark
                      ? const Color(0xFF9DE8C8)
                      : const Color(0xFF176A57),
                  fontSize: 13,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(body,
              style: TextStyle(
                  color: p.dark
                      ? const Color(0xFFC1D8D2)
                      : const Color(0xFF56766F),
                  fontSize: 14)),
        ],
      ),
    );
  }

  /// Assistant messages use the mint tint; the visitor's messages are blue.
  Widget _bubble(Palette p, _Msg m) => Align(
        alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.dark
                  ? (m.fromUser
                      ? const Color(0xFF203B56)
                      : const Color(0xFF1B3D37))
                  : (m.fromUser
                      ? const Color(0xFFEAF5FA)
                      : const Color(0xFFF0F8F3)),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(m.text,
                    style:
                        TextStyle(color: p.text, fontSize: 13, height: 1.38)),
                if (m.offline) ...[
                  const SizedBox(height: 6),
                  Text('Built-in answer · AI service not reachable',
                      style: TextStyle(color: p.muted, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _inputBar(Palette p) {
    final enabled = widget.service.configured && !_busy;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Row(children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
                color: p.dark
                    ? const Color(0xFF1C3448)
                    : const Color(0xFFF0F5F5),
                borderRadius: BorderRadius.circular(12)),
            child: TextField(
              controller: _input,
              enabled: widget.service.configured,
              maxLength: 500,
              maxLines: 1,
              textInputAction: TextInputAction.send,
              onSubmitted: _send,
              style: TextStyle(color: p.text, fontSize: 13),
              decoration: InputDecoration(
                border: InputBorder.none,
                counterText: '',
                hintText: widget.service.configured
                    ? 'Ask about the readings…'
                    : 'Chat is not connected in this prototype',
                hintStyle: TextStyle(color: p.muted, fontSize: 13),
                contentPadding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Send',
          onPressed: enabled ? () => _send(_input.text) : null,
          icon: Icon(Icons.send_rounded,
              color: enabled
                  ? (p.dark
                      ? const Color(0xFF8BE0D2)
                      : const Color(0xFF176F76))
                  : const Color(0xFF8AA6A8),
              size: 20),
        ),
      ]),
    );
  }

  Widget _launcher(Palette p, bool compact) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => setState(() => _open = !_open),
          child: Container(
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 18, vertical: compact ? 10 : 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: const Color(0xFF79CDBA)),
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFF1C7778).withValues(alpha: 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 7)),
              ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const _AssistantAvatar(size: 30),
              const SizedBox(width: 9),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_open ? 'Close assistant' : 'Ask AirSense',
                    style: TextStyle(
                        color: p.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                Text(
                    widget.service.configured && !_offline
                        ? 'AI assistant'
                        : 'Prototype assistant',
                    style: TextStyle(color: p.muted, fontSize: 10)),
              ]),
            ]),
          ),
        ),
      );
}

class _AssistantAvatar extends StatelessWidget {
  const _AssistantAvatar({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
              colors: [Color(0xFFBCEBD5), Color(0xFF68C69B)]),
        ),
        child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.eco_rounded, color: Colors.white, size: size * 0.68),
          Positioned(
            right: size * 0.12,
            top: size * 0.10,
            child: Icon(Icons.auto_awesome,
                color: const Color(0xFFFFF4B2), size: size * 0.24),
          ),
        ]),
      );
}
