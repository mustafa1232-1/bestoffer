import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/domino_api.dart';
import 'domino/domino_common.dart';
import 'domino/domino_event_screen.dart';

/// Admin: schedule domino tournaments, announce them, cancel them.
class AdminDominoEventsScreen extends ConsumerStatefulWidget {
  const AdminDominoEventsScreen({super.key});

  @override
  ConsumerState<AdminDominoEventsScreen> createState() =>
      _AdminDominoEventsScreenState();
}

class _AdminDominoEventsScreenState
    extends ConsumerState<AdminDominoEventsScreen> {
  List<Map<String, dynamic>>? _events;
  String? _error;
  bool _busy = false;

  DominoApi get _api => ref.read(dominoApiProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final events = await _api.adminEvents();
      if (mounted) {
        setState(() {
          _events = events;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = dominoErrorText(error));
    }
  }

  Future<void> _run(Future<void> Function() call, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await call();
      _say(done);
      await _load();
    } catch (error) {
      _say(dominoErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('نعم'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _edit([Map<String, dynamic>? event]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EventForm(event: event),
    );
    if (body == null) return;
    final id = dInt(event?['id']);
    await _run(
      () => id > 0
          ? _api.adminUpdateEvent(id, body)
          : _api.adminCreateEvent(body),
      id > 0 ? 'حُفظت التعديلات' : 'أُنشئت البطولة',
    );
  }

  Future<void> _announce(Map<String, dynamic> event) async {
    final ok = await _confirm(
      'إعلان للجميع',
      'يوصل إشعار لكل مستخدمي التطبيق عن «${event['title']}». ما يتكرر قبل 6 ساعات. نرسل؟',
    );
    if (!ok) return;
    await _run(
      () => _api.adminAnnounceEvent(dInt(event['id'])),
      'أُرسل الإعلان',
    );
  }

  Future<void> _cancel(Map<String, dynamic> event) async {
    final ok = await _confirm(
      'إلغاء البطولة',
      'تُلغى «${event['title']}» ويوصل إشعار لكل المسجلين. ما يتراجع. نلغي؟',
    );
    if (!ok) return;
    await _run(
      () => _api.adminCancelEvent(dInt(event['id'])),
      'أُلغيت البطولة',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('بطولات الدومينو')),
    floatingActionButton: FloatingActionButton.extended(
      key: const ValueKey('admin-domino-event-new'),
      onPressed: _busy ? null : () => unawaited(_edit()),
      icon: const Icon(Icons.add_rounded),
      label: const Text('بطولة جديدة'),
    ),
    body: DominoLoad(
      ready: _events != null,
      error: _error,
      onRetry: () => unawaited(_load()),
      builder: (_) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (_events!.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'ما كو بطولات بعد. اضغط «بطولة جديدة».',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final event in _events!) _tile(event),
          ],
        ),
      ),
    ),
  );

  Widget _tile(Map<String, dynamic> event) {
    final status = '${event['status']}';
    final rules = dMap(event['rules']);
    final at = _baghdadOf(DateTime.tryParse('${event['startsAt']}'));
    final announced = DateTime.tryParse('${event['announcedAt'] ?? ''}');
    return Card(
      key: ValueKey('admin-domino-event-${event['id']}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${event['title']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text(_statusName(status))),
              ],
            ),
            Text(
              [
                if (at != null) '${_fmt(at)} بتوقيت بغداد',
                '${dInt(event['registered'])} مسجل من ${dInt(event['maxPlayers'])}',
                if (status != 'open') '${dInt(event['checkedIn'])} حاضر',
                'المباراة ${dInt(rules['target'])}، النهائي ${dInt(rules['finalTarget'])}، ${dInt(rules['matchMinutes'])} دقيقة',
                if ('${event['prize'] ?? ''}'.isNotEmpty)
                  'الجائزة: ${event['prize']}',
                if (dMap(event['champion'])['name'] != null)
                  'البطل: ${dMap(event['champion'])['name']}',
                if (announced != null)
                  'آخر إعلان: ${_fmt(_baghdadOf(announced)!)}',
              ].join('\n'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            DominoEventScreen(eventId: dInt(event['id'])),
                      ),
                    ),
                  ),
                  child: const Text('افتح'),
                ),
                if (status == 'open')
                  OutlinedButton(
                    onPressed: _busy ? null : () => unawaited(_edit(event)),
                    child: const Text('تعديل'),
                  ),
                if (status == 'open' || status == 'checkin')
                  FilledButton.tonal(
                    onPressed: _busy ? null : () => unawaited(_announce(event)),
                    child: const Text('أعلن للجميع'),
                  ),
                if (const {'open', 'checkin', 'active'}.contains(status))
                  TextButton(
                    onPressed: _busy ? null : () => unawaited(_cancel(event)),
                    child: const Text('إلغاء'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _statusName(String status) => switch (status) {
  'open' => 'التسجيل مفتوح',
  'checkin' => 'تأكيد الحضور',
  'active' => 'جارية',
  'completed' => 'انتهت',
  _ => 'ملغاة',
};

/// Baghdad wall time (UTC+3, no daylight saving) as a plain DateTime.
DateTime? _baghdadOf(DateTime? at) {
  if (at == null) return null;
  final b = at.toUtc().add(const Duration(hours: 3));
  return DateTime(b.year, b.month, b.day, b.hour, b.minute);
}

/// The instant of a Baghdad wall time.
DateTime _utcOf(DateTime baghdad) => DateTime.utc(
  baghdad.year,
  baghdad.month,
  baghdad.day,
  baghdad.hour,
  baghdad.minute,
).subtract(const Duration(hours: 3));

String _fmt(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${at.year}/${two(at.month)}/${two(at.day)} ${two(at.hour)}:${two(at.minute)}';
}

class _EventForm extends StatefulWidget {
  const _EventForm({this.event});

  final Map<String, dynamic>? event;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  late final _title = TextEditingController(
    text: '${widget.event?['title'] ?? 'بطولة الدومينو الكبرى'}',
  );
  late final _prize = TextEditingController(
    text: '${widget.event?['prize'] ?? ''}',
  );
  late DateTime _at;
  late int _max;
  late int _target;
  late int _finalTarget;
  late int _minutes;
  late int _checkin;
  late bool _verified;
  String? _problem;

  @override
  void initState() {
    super.initState();
    final event = widget.event;
    final rules = dMap(event?['rules']);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _at =
        _baghdadOf(DateTime.tryParse('${event?['startsAt'] ?? ''}')) ??
        DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 20);
    _max = event == null ? 64 : dInt(event['maxPlayers']);
    _target = event == null ? 51 : dInt(rules['target']);
    _finalTarget = event == null ? 101 : dInt(rules['finalTarget']);
    _minutes = event == null ? 20 : dInt(rules['matchMinutes']);
    _checkin = event == null ? 15 : dInt(rules['checkinMinutes']);
    _verified = rules['requireVerified'] == true;
  }

  @override
  void dispose() {
    _title.dispose();
    _prize.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (time == null) return;
    setState(
      () =>
          _at = DateTime(day.year, day.month, day.day, time.hour, time.minute),
    );
  }

  void _save() {
    final title = _title.text.trim();
    if (title.length < 3) {
      return setState(() => _problem = 'اكتب اسمًا للبطولة.');
    }
    final soon = DateTime.now().toUtc().add(const Duration(minutes: 5));
    if (_utcOf(_at).isBefore(soon)) {
      return setState(() => _problem = 'اختر وقتًا بالمستقبل.');
    }
    Navigator.pop(context, {
      'title': title,
      'prize': _prize.text.trim(),
      'startsAt': _utcOf(_at).toIso8601String(),
      'maxPlayers': _max,
      'target': _target,
      'finalTarget': _finalTarget,
      'matchMinutes': _minutes,
      'checkinMinutes': _checkin,
      'requireVerified': _verified,
    });
  }

  Widget _choice(
    String label,
    int value,
    List<int> options,
    ValueChanged<int> onChanged, {
    String suffix = '',
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        DropdownButton<int>(
          value: value,
          items: [
            for (final o in ({...options, value}.toList()..sort()))
              DropdownMenuItem(value: o, child: Text('$o$suffix')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => onChanged(v));
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.event == null ? 'بطولة جديدة' : 'تعديل البطولة',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('admin-domino-event-title'),
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'الاسم'),
          ),
          TextField(
            key: const ValueKey('admin-domino-event-prize'),
            controller: _prize,
            maxLength: 240,
            decoration: const InputDecoration(
              labelText: 'الجائزة',
              hintText: 'مثال: وجبة عائلية من مطعم ... + وسام البطل',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('وقت البداية (بتوقيت بغداد)'),
            subtitle: Text(_fmt(_at)),
            trailing: const Icon(Icons.edit_calendar_rounded),
            onTap: () => unawaited(_pickTime()),
          ),
          _choice('عدد الأماكن', _max, const [
            8,
            16,
            32,
            64,
            128,
          ], (v) => _max = v),
          _choice('نقاط المباراة', _target, const [
            31,
            51,
            101,
          ], (v) => _target = v),
          _choice('نقاط النهائي', _finalTarget, const [
            51,
            101,
            31,
          ], (v) => _finalTarget = v),
          _choice(
            'وقت المباراة',
            _minutes,
            const [10, 15, 20, 25, 30, 40],
            (v) => _minutes = v,
            suffix: ' د',
          ),
          _choice(
            'تأكيد الحضور قبل',
            _checkin,
            const [10, 15, 20, 30],
            (v) => _checkin = v,
            suffix: ' د',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _verified,
            onChanged: (v) => setState(() => _verified = v),
            title: const Text('للأرقام الموثّقة فقط'),
            subtitle: const Text('يمنع الحسابات المكررة، بس يقلل المشاركين.'),
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _problem!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          FilledButton(
            key: const ValueKey('admin-domino-event-save'),
            onPressed: _save,
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
}
