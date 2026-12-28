import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'budget_recipes_api.dart';
import 'budget_screen.dart';
import 'recipe_screens.dart';

class AdminCustomerBudgetsScreen extends ConsumerStatefulWidget {
  const AdminCustomerBudgetsScreen({super.key});
  @override
  ConsumerState<AdminCustomerBudgetsScreen> createState() =>
      _AdminCustomerBudgetsScreenState();
}

class _AdminCustomerBudgetsScreenState
    extends ConsumerState<AdminCustomerBudgetsScreen> {
  DateTime month = baghdadNow();
  int offset = 0;
  late Future<List<Map<String, dynamic>>> future;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    future = ref
        .read(budgetRecipesApiProvider)
        .adminBudgets(monthValue(month), offset: offset);
  }

  void move(int n) {
    setState(() {
      month = DateTime(month.year, month.month + n);
      offset = 0;
      load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('ميزانيات العملاء'),
      actions: [
        IconButton(
          onPressed: () => setState(load),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              onPressed: () => move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(monthValue(month)),
            IconButton(
              onPressed: () => move(1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'البيانات خاصة؛ عرض التفاصيل مسموح للسوبر أدمن ويُسجل في سجل التدقيق.',
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: FilledButton(
                    onPressed: () => setState(load),
                    child: const Text('تعذر تحميل البيانات'),
                  ),
                );
              }
              final rows = snapshot.data ?? [];
              return ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (rows.isEmpty)
                    const Center(child: Text('لا توجد ميزانيات بهذا الشهر')),
                  ...rows.map(
                    (r) => Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                        ),
                        title: Text(textValue(r['name'])),
                        subtitle: Text('رقم العميل ${r['customerUserId']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AdminBudgetDetailScreen(
                              customerId: intValue(r['customerUserId']),
                              month: monthValue(month),
                              name: textValue(r['name']),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (offset > 0)
                        TextButton(
                          onPressed: () => setState(() {
                            offset -= 50;
                            load();
                          }),
                          child: const Text('السابق'),
                        ),
                      if (rows.length == 50)
                        TextButton(
                          onPressed: () => setState(() {
                            offset += 50;
                            load();
                          }),
                          child: const Text('التالي'),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class AdminBudgetDetailScreen extends ConsumerStatefulWidget {
  const AdminBudgetDetailScreen({
    super.key,
    required this.customerId,
    required this.month,
    required this.name,
  });
  final int customerId;
  final String month, name;
  @override
  ConsumerState<AdminBudgetDetailScreen> createState() =>
      _AdminBudgetDetailScreenState();
}

class _AdminBudgetDetailScreenState
    extends ConsumerState<AdminBudgetDetailScreen> {
  late Future<Map<String, dynamic>> future;
  @override
  void initState() {
    super.initState();
    future = ref
        .read(budgetRecipesApiProvider)
        .budget(widget.month, customerId: widget.customerId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('ميزانية ${widget.name}')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!snapshot.hasData) {
          return const Center(child: Text('تعذر عرض الميزانية'));
        }
        final data = snapshot.data!, budget = asMap(data['budget']);
        if (budget.isEmpty) return const Center(child: Text('لا توجد ميزانية'));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.month),
            BudgetOverview(budget: budget),
            SwitchListTile(
              title: const Text('تفعيل التوصيات لهذا العميل'),
              subtitle: Text(
                budget['recommendationsEnabled'] == true
                    ? 'يعتمد على المتبقي والتوفر'
                    : 'العميل أوقف التخصيص من حسابه',
              ),
              value: budget['recommendationsAdminEnabled'] == true,
              onChanged: (value) async {
                try {
                  await ref
                      .read(budgetRecipesApiProvider)
                      .setRecommendations(
                        widget.month,
                        value,
                        customerId: widget.customerId,
                      );
                  if (mounted) {
                    setState(() {
                      future = ref
                          .read(budgetRecipesApiProvider)
                          .budget(widget.month, customerId: widget.customerId);
                    });
                  }
                } catch (_) {
                  if (mounted) {
                    recipeNotice(this.context, 'تعذر تغيير التوصيات');
                  }
                }
              },
            ),
            const SizedBox(height: 14),
            Text(
              'تفاصيل المصروفات',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ...asRows(data['entries']).map(
              (e) => ListTile(
                title: Text(textValue(e['description'])),
                subtitle: Text(
                  '${budgetCategories[e['category']] ?? e['category']} • ${e['kind'] == 'reserved' ? 'محجوز' : 'مصروف'}',
                ),
                trailing: Text(iqd(e['amountIqd'])),
              ),
            ),
            const Text(
              'التوصيات للعميل تتولّد تلقائياً من ميزانيته المتبقية وأسعار المواد المتوفرة. يمكن إبراز وصفات اليوم والأسبوع من إدارة الوصفات.',
            ),
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AdminRecipesScreen()),
              ),
              child: const Text('إدارة الوصفات والعروض المقترحة'),
            ),
          ],
        );
      },
    ),
  );
}

class AdminRecipesScreen extends ConsumerStatefulWidget {
  const AdminRecipesScreen({super.key});
  @override
  ConsumerState<AdminRecipesScreen> createState() => _AdminRecipesScreenState();
}

class _AdminRecipesScreenState extends ConsumerState<AdminRecipesScreen> {
  String? status = 'pending';
  int offset = 0;
  late Future<List<Map<String, dynamic>>> future;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    future = ref
        .read(budgetRecipesApiProvider)
        .recipes(admin: true, status: status, offset: offset);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('إدارة وصفات اليوم'),
      actions: [
        IconButton(
          onPressed: () => setState(load),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const RecipeEditorScreen(admin: true),
          ),
        );
        if (mounted) setState(load);
      },
      icon: const Icon(Icons.add),
      label: const Text('أضف وصفة'),
    ),
    body: Column(
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final statusChoice in const {
              'pending': 'مراجعة',
              'published': 'منشورة',
              'rejected': 'مرفوضة',
              'archived': 'أرشيف',
            }.entries)
              ChoiceChip(
                label: Text(statusChoice.value),
                selected: status == statusChoice.key,
                onSelected: (_) => setState(() {
                  status = statusChoice.key;
                  offset = 0;
                  load();
                }),
              ),
          ],
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Center(child: Text('تعذر جلب الوصفات'));
              }
              final rows = snapshot.data ?? [];
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                children: [
                  if (rows.isEmpty)
                    const Center(child: Text('لا توجد وصفات في هذه الحالة')),
                  ...rows.map(
                    (r) => RecipeListCard(
                      recipe: r,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RecipeDetailScreen(
                              recipeId: intValue(r['id']),
                              admin: true,
                            ),
                          ),
                        );
                        if (mounted) setState(load);
                      },
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (offset > 0)
                        TextButton(
                          onPressed: () => setState(() {
                            offset -= 25;
                            load();
                          }),
                          child: const Text('السابق'),
                        ),
                      if (rows.length == 25)
                        TextButton(
                          onPressed: () => setState(() {
                            offset += 25;
                            load();
                          }),
                          child: const Text('التالي'),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}
