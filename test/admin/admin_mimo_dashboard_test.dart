import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:maslaki/features/admin/data/admin_api.dart';
import 'package:maslaki/features/admin/state/admin_controller.dart';
import 'package:maslaki/features/admin/ui/admin_mimo_dashboard_screen.dart';

class _Api extends AdminApi {
  _Api() : super(Dio());

  final updates = <String>[];
  final deleted = <int>[];
  final answerUpdates = <String>[];
  final answerDeleted = <int>[];
  final gapUpdates = <String>[];
  List<Map<String, dynamic>> knowledge = [
    {
      'id': 3,
      'question': 'شنو أكلة بسمايا المشهورة؟',
      'answer': 'الكص بالصمون',
      'status': 'community',
      'confirmations': 1,
      'uses': 4,
      'playbook': false,
    },
  ];
  List<Map<String, dynamic>> answerMemory = [
    {
      'id': 18,
      'question': 'شنو عاصمة العراق؟',
      'answer': 'عاصمة العراق هي بغداد.',
      'status': 'review',
      'source_kind': 'model_reasoning',
      'scope': 'user',
      'confidence': 0.9,
      'rationale': 'اعتمدت الإجابة على فهم السؤال',
      'concepts': ['العراق', 'بغداد'],
      'feedback_up': 1,
      'feedback_down': 0,
      'evidence': [
        {'title': 'مصدر رسمي', 'url': 'https://example.org/fact'},
      ],
      'evidence_checked_at': '2026-10-30T07:00:00.000Z',
      'evidence_verified': 'true',
      'quality_flags': ['approximate'],
      'feedback_reasons': {'misunderstood': 3},
      'answer_structure': [
        {'role': 'conclusion', 'text': 'عاصمة العراق هي بغداد.'},
        {'role': 'support', 'text': 'هذه معلومة جغرافية ثابتة.'},
        {'role': 'action', 'text': 'راجع المصدر الرسمي عند الحاجة.'},
      ],
    },
  ];
  List<Map<String, dynamic>> knowledgeGaps = [
    {
      'id': 22,
      'question': 'ليش السما زركة؟',
      'status': 'open',
      'occurrences': 7,
      'intent': 'general_question',
      'concepts': ['السما', 'اللون'],
    },
  ];

  @override
  Future<Map<String, dynamic>> mimoDashboard({int days = 30}) async => {
    'days': days,
    'kpis': {
      'questions': 1200,
      'users': 140,
      'satisfaction': 91,
      'avgReplySeconds': 3.2,
      'estimatedCostUsd': 4.75,
      'costPerQuestionUsd': 0.004,
      'cartAdds': 77,
      'escalations': 6,
      'escalationsOpen': 2,
      'learnedVerified': 12,
      'learnedCommunity': 3,
      'playbooks': 4,
      'nudgesShown': 80,
      'nudgesTapped': 12,
      'feedbackDown': 9,
    },
    'daily': [
      {'day': '2026-10-17', 'questions': 40, 'cost_usd': 0.2},
      {'day': '2026-10-18', 'questions': 55, 'cost_usd': 0.3},
    ],
    'tools': [
      {'tool': 'search_products', 'n': 70},
    ],
    'badAnswers': [
      {'question': 'وين طلبي', 'answer': 'ما أعرف', 'reason': 'مو مفيد'},
    ],
    'demand': {
      'unmet': [
        {'text': 'شاورما عربي', 'times': 14},
      ],
      'misses': [],
      'synonyms': [],
    },
    'tickets': [
      {
        'id': 9,
        'ticket_number': 'SUP-9',
        'subject': 'الطلب وصل تالف',
        'status': 'OPEN',
        'priority': 'urgent',
      },
    ],
    'costNote': 'تقدير تقريبي',
    'aiGateway': {
      'runtime': <Map<String, dynamic>>[],
      'database': {'physicallySeparate': true},
      'stats': {'foundation_answers': 128},
      'learningWorker': {
        'scheduled': true,
        'running': false,
        'lastSuccessAt': '2026-10-30T08:00:00.000Z',
        'lastError': null,
      },
    },
  };

  @override
  Future<List<Map<String, dynamic>>> mimoKnowledge({
    String? status,
    String? query,
    int offset = 0,
  }) async => knowledge;

  @override
  Future<Map<String, dynamic>> monitoringOrders({
    String? status,
    String? search,
    String? from,
    String? to,
    int limit = 25,
    int offset = 0,
  }) async => {'items': <Map<String, dynamic>>[]};

  @override
  Future<Map<String, dynamic>> monitoringDeliveryCouriers({
    String? status,
    String? search,
    String? region,
    int limit = 25,
    int offset = 0,
  }) async => {'items': <Map<String, dynamic>>[]};

  @override
  Future<void> updateMimoKnowledge(
    int id, {
    String? status,
    String? answer,
  }) async {
    updates.add('$id:${status ?? answer}');
    knowledge = [
      {...knowledge.single, 'status': status ?? knowledge.single['status']},
    ];
  }

  @override
  Future<void> deleteMimoKnowledge(int id) async => deleted.add(id);

  @override
  Future<List<Map<String, dynamic>>> mimoAnswerMemory({
    String? status,
    String? source,
    String? query,
    int offset = 0,
  }) async => answerMemory;

  @override
  Future<Map<String, dynamic>> reviewMimoAnswerMemory(
    int id, {
    String? status,
    String? answer,
  }) async {
    answerUpdates.add('$id:${status ?? answer}');
    answerMemory = [
      {
        ...answerMemory.single,
        'status': status ?? answerMemory.single['status'],
        'answer': answer ?? answerMemory.single['answer'],
      },
    ];
    return answerMemory.single;
  }

  @override
  Future<void> deleteMimoAnswerMemory(int id) async => answerDeleted.add(id);

  @override
  Future<List<Map<String, dynamic>>> mimoKnowledgeGaps({
    String? status,
    String? query,
    int offset = 0,
  }) async => knowledgeGaps;

  @override
  Future<Map<String, dynamic>> reviewMimoKnowledgeGap(
    int id, {
    required String status,
    String? answer,
  }) async {
    gapUpdates.add('$id:$status:${answer ?? ''}');
    knowledgeGaps = [
      {...knowledgeGaps.single, 'status': status, 'candidate_answer': ?answer},
    ];
    return knowledgeGaps.single;
  }
}

void main() {
  testWidgets('admin sees Mimo KPIs, demand, and manages what he learned', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Api();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [adminApiProvider.overrideWithValue(api)],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: AdminMimoDashboardScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapTab(String label) async {
      final tab = find.text(label);
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
    }

    expect(find.text('1,200'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);
    expect(find.text('\$4.75'), findsOneWidget);
    expect(find.text('البحث بالمنتجات'), findsOneWidget);
    expect(find.text('صيانة معرفة ميمو مجدولة'), findsOneWidget);
    expect(find.textContaining('آخر نجاح:'), findsOneWidget);

    await tapTab('يطلبون وماكو');
    expect(find.text('شاورما عربي'), findsOneWidget);
    expect(find.text('14 مرة'), findsOneWidget);

    await tapTab('ذاكرة الأجوبة');
    expect(find.text('عاصمة العراق هي بغداد.'), findsOneWidget);
    expect(find.text('ثقة 90%'), findsOneWidget);
    expect(find.textContaining('مصدر رسمي'), findsOneWidget);
    expect(find.textContaining('آخر تحقق:'), findsOneWidget);
    expect(find.text('دليل رسمي أو متعدد المصادر'), findsOneWidget);
    expect(find.text('إجابة تقريبية'), findsOneWidget);
    expect(find.text('ما فهم السؤال: 3'), findsOneWidget);
    expect(find.textContaining('النتيجة: عاصمة العراق'), findsOneWidget);
    expect(find.textContaining('الدليل المختصر:'), findsOneWidget);
    expect(find.textContaining('الخطوة العملية:'), findsOneWidget);
    await tester.tap(find.text('اعتمد'));
    await tester.pumpAndSettle();
    expect(api.answerUpdates, ['18:active']);

    await tapTab('شنو تعلم');
    expect(find.text('الكص بالصمون'), findsOneWidget);
    await tester.tap(find.text('اعتمد'));
    await tester.pumpAndSettle();
    expect(api.updates, ['3:verified']);
    expect(find.text('مؤكدة'), findsWidgets);

    await tester.tap(find.byTooltip('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('احذف'));
    await tester.pumpAndSettle();
    expect(api.deleted, [3]);

    await tapTab('فجوات المعرفة');
    expect(find.text('ليش السما زركة؟'), findsOneWidget);
    expect(find.text('تكرر 7 مرة'), findsOneWidget);
    await tester.tap(find.text('اكتب الجواب الصحيح'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'لأن الضوء الأزرق يتشتت بالجو أكثر من بقية الألوان.',
    );
    await tester.tap(find.text('اعتماد وتعليم ميمو'));
    await tester.pumpAndSettle();
    expect(api.gapUpdates.single, contains('22:resolved:'));

    await tapTab('تذاكر ميمو');
    expect(find.text('الطلب وصل تالف'), findsOneWidget);
    expect(find.byIcon(Icons.notification_important_rounded), findsOneWidget);
  });
}
