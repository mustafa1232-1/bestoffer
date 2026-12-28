import '../auth/state/auth_controller.dart';
import '../merchants/state/merchants_controller.dart';
import '../merchants/models/merchant_model.dart';
import '../merchants/ui/merchant_products_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/parsers.dart';
import 'budget_recipes_api.dart';
import 'recipe_screens.dart';

const budgetCategories = <String, String>{
  'rent': 'الإيجار',
  'electricity': 'الكهرباء',
  'water': 'المي',
  'internet': 'الإنترنت',
  'gas': 'الغاز',
  'food': 'الطعام',
  'shopping': 'الأسواق والتسوق',
  'transport': 'النقل والتكسي',
  'health': 'الصحة',
  'education': 'التعليم',
  'other': 'مصروفات أخرى',
};
String? amountError(
  String? value, {
  bool required = false,
  bool positive = false,
}) {
  final t = normalizeNumericInput(value ?? '');
  if (t.isEmpty && !required) return null;
  final v = double.tryParse(t);
  return v == null ||
          !v.isFinite ||
          v < 0 ||
          v > 100000000000 ||
          !RegExp(r"^\d+(\.\d{1,2})?$").hasMatch(t) ||
          (positive && v <= 0)
      ? 'اكتب مبلغ صحيح بالدينار'
      : null;
}

double amount(String text) => double.tryParse(normalizeNumericInput(text)) ?? 0;

class BudgetScreen extends ConsumerStatefulWidget {
  const BudgetScreen({super.key});
  @override
  ConsumerState<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends ConsumerState<BudgetScreen> {
  DateTime _month = baghdadNow();
  late Future<Map<String, dynamic>> _future;
  int? _ownerId;
  bool _edit = false;
  @override
  void initState() {
    super.initState();
    _ownerId = ref.read(authControllerProvider).user?.id;
    _load();
  }

  void _load() {
    _future = ref.read(budgetRecipesApiProvider).budget(monthValue(_month));
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _edit = false;
        _load();
      });
    }
  }

  void _move(int n) {
    setState(() {
      _month = DateTime(_month.year, _month.month + n);
      _edit = false;
      _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthed || _ownerId == null || auth.user?.id != _ownerId) {
      return const Scaffold(
        body: Center(child: Text("سجّل الدخول للوصول إلى مصروفي")),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('مصروفي'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'الشهر السابق',
                  onPressed: () => _move(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  monthValue(_month),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                IconButton(
                  tooltip: 'الشهر التالي',
                  onPressed: () => _move(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: FilledButton(
                      onPressed: _refresh,
                      child: const Text('تعذر تحميل مصروفي، حاول مرة ثانية'),
                    ),
                  );
                }
                final data = snapshot.data ?? {};
                final budget = asMap(data['budget']);
                if (budget.isEmpty || _edit) {
                  return BudgetEditor(
                    key: ValueKey(monthValue(_month)),
                    month: monthValue(_month),
                    budget: budget,
                    onSaved: _refresh,
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    _refresh();
                    await _future;
                  },
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      BudgetOverview(budget: budget),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => setState(() => _edit = true),
                            icon: const Icon(Icons.edit),
                            label: const Text('عدّل ميزانيتك'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (_) => ExpenseDialog(month: _month),
                              );
                              if (ok == true) _refresh();
                            },
                            icon: const Icon(Icons.add),
                            label: const Text('أضف مصروف'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SwitchListTile(
                        title: const Text('اقتراحات حسب مصروفي'),
                        value: budget['recommendationsEnabled'] == true,
                        onChanged: (value) async {
                          try {
                            await ref
                                .read(budgetRecipesApiProvider)
                                .setRecommendations(monthValue(_month), value);
                            _refresh();
                          } catch (_) {
                            if (mounted) {
                              recipeNotice(
                                this.context,
                                'تعذر تعديل الاقتراحات',
                              );
                            }
                          }
                        },
                      ),
                      if (budget['recommendationsEnabled'] == true &&
                          budget['recommendationsAdminEnabled'] == true)
                        _BudgetRecommendations(
                          month: monthValue(_month),
                          onReturn: _refresh,
                        ),
                      const SizedBox(height: 16),
                      Text(
                        'وين راحت فلوسك؟',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      ...asRows(data['entries']).map(
                        (e) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(textValue(e['description'])),
                          subtitle: Text(
                            '${budgetCategories[e['category']] ?? e['category']} • ${textValue(e['date']).split('T').first}${e['kind'] == 'reserved' ? ' • محجوز' : ''}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(iqd(e['amountIqd'])),
                              if (e['source'] == 'manual')
                                IconButton(
                                  tooltip: 'احذف المصروف',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () async {
                                    final yes = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('تحذف هذا المصروف؟'),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, false),
                                            child: const Text('لا'),
                                          ),
                                          FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(ctx, true),
                                            child: const Text('احذف'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (yes == true) {
                                      try {
                                        await ref
                                            .read(budgetRecipesApiProvider)
                                            .removeExpense(intValue(e['id']));
                                        _refresh();
                                      } catch (_) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context)
                                              .showSnackBar(
                                                const SnackBar(
                                                  content: Text('تعذر الحذف'),
                                                ),
                                              );
                                        }
                                      }
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('تحذف ميزانية هذا الشهر؟'),
                              content: const Text(
                                'يتم حذف البيانات التي أدخلتها لهذا الشهر، ولا تتأثر طلباتك.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('إلغاء'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('حذف'),
                                ),
                              ],
                            ),
                          );
                          if (yes == true) {
                            try {
                              await ref
                                  .read(budgetRecipesApiProvider)
                                  .removeBudget(monthValue(_month));
                              _refresh();
                            } catch (_) {
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  const SnackBar(content: Text('تعذر الحذف')),
                                );
                              }
                            }
                          }
                        },
                        child: const Text('حذف ميزانية الشهر'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class BudgetOverview extends StatelessWidget {
  const BudgetOverview({super.key, required this.budget});
  final Map<String, dynamic> budget;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final remaining = moneyValue(budget['remaining']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'باقيلك من دخلك',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  iqd(remaining),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: remaining < 0 ? cs.error : cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    Text('دخل: ${iqd(budget['income'])}'),
                    Text('صرفت: ${iqd(budget['spent'])}'),
                    Text('محجوز: ${iqd(budget['reserved'])}'),
                    Text('مخصص للتوفير: ${iqd(budget['savings'])}'),
                    Text('غير مخصص: ${iqd(budget['unallocated'])}'),
                  ],
                ),
                if (moneyValue(budget['unallocated']) < 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'المبالغ التي خططت لها أكبر من دخلك.',
                      style: TextStyle(color: cs.error),
                    ),
                  ),
                const Text(
                  'المحجوز يشمل الطلبات المؤكدة التي لم تكتمل بعد. المصروف الثابت المخطط لا يُحسب مدفوعاً إلا عندما تسجله.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        ...asRows(budget['lines'])
            .where(
              (e) =>
                  moneyValue(e['planned']) > 0 ||
                  moneyValue(e['spent']) > 0 ||
                  moneyValue(e['reserved']) > 0,
            )
            .map((e) {
              final planned = moneyValue(e['planned']);
              final used = moneyValue(e['spent']) + moneyValue(e['reserved']);
              final ratio = planned > 0
                  ? (used / planned).clamp(0.0, 1.0).toDouble()
                  : used > 0
                  ? 1.0
                  : 0.0;
              final limit = e['alert'] == 'limit', near = e['alert'] == 'near';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              textValue(e['label']),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text('باقي ${iqd(e['remaining'])}'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: ratio,
                        color: limit
                            ? cs.error
                            : near
                            ? Colors.orange
                            : null,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'صرفت ${iqd(e['spent'])} • محجوز ${iqd(e['reserved'])} • مخطط ${iqd(planned)}',
                      ),
                      if (limit || near)
                        Text(
                          limit
                              ? 'وصلت للحد اللي حددته'
                              : 'قربت توصل للحد اللي حددته',
                          style: TextStyle(
                            color: limit ? cs.error : Colors.orange.shade800,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }),
      ],
    );
  }
}

class BudgetEditor extends ConsumerStatefulWidget {
  const BudgetEditor({
    super.key,
    required this.month,
    required this.budget,
    required this.onSaved,
  });
  final String month;
  final Map<String, dynamic> budget;
  final VoidCallback onSaved;
  @override
  ConsumerState<BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends ConsumerState<BudgetEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController income, savings;
  late final Map<String, TextEditingController> fields;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    income = TextEditingController(text: textValue(widget.budget['income']));
    savings = TextEditingController(text: textValue(widget.budget['savings']));
    final allocations = asMap(widget.budget['allocations']);
    fields = {
      for (final k in budgetCategories.keys)
        k: TextEditingController(text: textValue(allocations[k])),
    };
  }

  @override
  void dispose() {
    income.dispose();
    savings.dispose();
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Widget field(
    TextEditingController ctrl,
    String label,
    String hint, {
    bool required = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: 'د.ع',
        border: const OutlineInputBorder(),
      ),
      validator: (t) => amountError(t, required: required),
    ),
  );
  Future<void> save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await ref.read(budgetRecipesApiProvider).saveBudget({
        'month': widget.month,
        'monthlyIncomeIqd': amount(income.text),
        'savingsGoalIqd': amount(savings.text),
        'allocations': {
          for (final entry in fields.entries)
            entry.key: amount(entry.value.text),
        },
      });
      if (mounted) widget.onSaved();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر حفظ الميزانية، تأكد من الأرقام وحاول مرة ثانية.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'خلّ فلوسك واضحة',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const Text(
          'حدد شكد يدخل إلك بالشهر وشكد تتوقع تصرف. تقدر تعدل بأي وقت.',
        ),
        const SizedBox(height: 18),
        field(
          income,
          'دخلك الشهري',
          'شكد راتبك أو دخلك بالشهر؟',
          required: true,
        ),
        field(savings, 'توفير', 'شكد تريد تخلي على جنب؟'),
        Text('مصاريف ثابتة', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        ...budgetCategories.entries
            .take(5)
            .map((e) => field(fields[e.key]!, e.value, 'شكد تدفع بالشهر؟')),
        Text('مصاريف تخطط إلها', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        ...budgetCategories.entries
            .skip(5)
            .map((e) => field(fields[e.key]!, e.value, 'شكد مخطط تصرف؟')),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'بإنشاء ميزانيتك، فإنك توافق على مشاركة بياناتها مع مسلكي لتحليل مصروفاتك واقتراح أفضل العروض التي تناسب ميزانيتك.',
          ),
        ),
        FilledButton.icon(
          onPressed: busy ? null : save,
          icon: const Icon(Icons.check),
          label: Text(busy ? 'جاري الحفظ...' : 'احفظ ميزانيتي'),
        ),
      ],
    ),
  );
}

class ExpenseDialog extends ConsumerStatefulWidget {
  const ExpenseDialog({super.key, required this.month});
  final DateTime month;
  @override
  ConsumerState<ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends ConsumerState<ExpenseDialog> {
  final form = GlobalKey<FormState>();
  final desc = TextEditingController();
  final cost = TextEditingController();
  final keyId = expenseKey();
  String category = 'other';
  bool busy = false;
  late DateTime day;
  @override
  void initState() {
    super.initState();
    final now = baghdadNow();
    day = now.year == widget.month.year && now.month == widget.month.month
        ? now
        : DateTime(widget.month.year, widget.month.month, 1);
  }

  @override
  void dispose() {
    desc.dispose();
    cost.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await ref.read(budgetRecipesApiProvider).addExpense({
        'category': category,
        'amountIqd': amount(cost.text),
        'description': desc.text,
        'expenseDate': dateValue(day),
        'clientKey': keyId,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تعذر إضافة المصروف')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('شكد صرفت خارج مسلكي؟'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: desc,
              maxLength: 160,
              decoration: const InputDecoration(
                labelText: 'على شنو؟',
                hintText: 'مثلاً اشتريت غاز',
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'اكتب السبب' : null,
            ),
            TextFormField(
              controller: cost,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'المبلغ بالدينار'),
              validator: (v) => amountError(v, required: true, positive: true),
            ),
            DropdownButtonFormField<String>(
              initialValue: category,
              items: budgetCategories.entries
                  .map(
                    (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                  )
                  .toList(),
              onChanged: (v) => setState(() => category = v ?? 'other'),
            ),
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: DateTime(
                          widget.month.year,
                          widget.month.month,
                          1,
                        ),
                        lastDate: DateTime(
                          widget.month.year,
                          widget.month.month + 1,
                          0,
                        ),
                      );
                      if (d != null && mounted) setState(() => day = d);
                    },
              icon: const Icon(Icons.calendar_today),
              label: Text(dateValue(day)),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('إلغاء'),
      ),
      FilledButton(onPressed: busy ? null : save, child: const Text('احفظ')),
    ],
  );
}

class _BudgetRecommendations extends ConsumerWidget {
  const _BudgetRecommendations({required this.month, required this.onReturn});
  final String month;
  final VoidCallback onReturn;
  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) => FutureBuilder<Map<String, dynamic>>(
    future: ref.read(budgetRecipesApiProvider).recommendations(month),
    builder: (context, snapshot) {
      if (!snapshot.hasData) return const SizedBox.shrink();
      final data = snapshot.data!;
      final recipes = asRows(data['recipes']),
          offers = asRows(data['restaurantOffers']);
      if (recipes.isEmpty && offers.isEmpty) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ميمو يقترح عليك',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'أسعار تقريبية قبل أجور الخدمة والتوصيل؛ راجع السعر النهائي بالسلة.',
              ),
              ...recipes.map(
                (r) => ListTile(
                  title: Text(textValue(r['title'])),
                  subtitle: Text(iqd(r['estimatedSubtotal'])),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            RecipeDetailScreen(recipeId: intValue(r['id'])),
                      ),
                    );
                    if (context.mounted) onReturn();
                  },
                ),
              ),
              ...offers.map(
                (o) => ListTile(
                  title: Text(textValue(o['name'])),
                  subtitle: Text(
                    '${o['merchantName']} • ${iqd(o['discountedPrice'] ?? o['price'])}',
                  ),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () async {
                    try {
                      final raw = await ref
                          .read(merchantsApiProvider)
                          .getById(intValue(o['merchantId']));
                      if (!context.mounted) return;
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MerchantProductsScreen(
                            merchant: MerchantModel.fromJson(raw),
                            initialProductId: intValue(o['productId']),
                          ),
                        ),
                      );
                      if (context.mounted) onReturn();
                    } catch (_) {
                      if (context.mounted) {
                        recipeNotice(context, 'تعذر فتح المتجر');
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
