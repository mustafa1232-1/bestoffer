import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_guard.dart';
import '../../core/files/image_picker_service.dart';
import '../../core/files/local_image_file.dart';
import '../../core/media/cached_app_image.dart';
import '../../core/utils/parsers.dart';
import '../auth/state/auth_controller.dart';
import '../orders/models/cart_item_model.dart';
import '../orders/state/cart_controller.dart';
import '../orders/ui/cart_screen.dart';
import '../products/models/product_model.dart';
import 'budget_recipes_api.dart';
import 'budget_recipe_visuals.dart';
import 'recipe_cinematic_art.dart';
import 'budget_screen.dart';

void recipeNotice(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// A standalone feature on the actual customer home. It loads the same
/// published recipe feed as the book, with today's featured recipe first.
class RecipeHomeFeature extends ConsumerStatefulWidget {
  const RecipeHomeFeature({super.key});
  @override
  ConsumerState<RecipeHomeFeature> createState() => _RecipeHomeFeatureState();
}

class _RecipeHomeFeatureState extends ConsumerState<RecipeHomeFeature> {
  late final Future<List<Map<String, dynamic>>> _today;
  @override
  void initState() {
    super.initState();
    _today = ref.read(budgetRecipesApiProvider).recipes(limit: 1);
  }

  void _browse() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const RecipeHubScreen()),
  );

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _today,
        builder: (context, snapshot) {
          final recipe = snapshot.data?.firstOrNull;
          final recipeId = intValue(recipe?['id']);
          return RecipeHomeHero(
            recipe: recipe,
            onBrowse: _browse,
            onOpen: recipeId > 0
                ? () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RecipeDetailScreen(recipeId: recipeId),
                    ),
                  )
                : _browse,
          );
        },
      );
}

/// Editorial full-width, naturally sized banner: readable with large text,
/// no image/text overlap, and every area has an obvious purpose.
class RecipeHomeHero extends StatelessWidget {
  const RecipeHomeHero({
    super.key,
    this.recipe,
    required this.onOpen,
    required this.onBrowse,
  });
  final Map<String, dynamic>? recipe;
  final VoidCallback onOpen, onBrowse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = textValue(recipe?['title']).trim();
    final imageUrl = textValue(recipe?['imageUrl']).trim();
    final effect = recipe == null ? 'none' : textValue(recipe?['animation']);
    final minutes = intValue(recipe?['minutes']);
    final servings = intValue(recipe?['servings']);
    const ink = Color(0xFFF9F6ED);
    const accent = Color(0xFFEDD092);
    const green = Color(0xFF11261F);
    final radius = BorderRadius.circular(24);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Semantics(
        container: true,
        child: Material(
          color: green,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 340;
              final photoWidth = constraints.maxWidth * (narrow ? .48 : .54);
              return Stack(
                children: [
                  const Positioned.fill(child: RecipeKitchenBackdrop()),
                  if (imageUrl.isNotEmpty)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: photoWidth,
                      child: CachedAppImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 720,
                        maxWidthDiskCache: 900,
                        placeholder: (_, _) => const RecipeKitchenBackdrop(),
                        errorWidget: (_, _, _) => const RecipeKitchenBackdrop(),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: photoWidth,
                    child: RecipeCinematicMotion(effect: effect),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerRight,
                          end: Alignment.centerLeft,
                          colors: [
                            green,
                            Color(0xF412261E),
                            Color(0xB311261F),
                            Color(0x000E1C16),
                          ],
                          stops: [0, .39, .61, 1],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(color: const Color(0x4479A58A)),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x18100000),
                            Colors.transparent,
                            Color(0x260B1810),
                          ],
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onOpen,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        15,
                        narrow ? 14 : 18,
                        12,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: narrow ? 64 : 59,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 15,
                                      color: accent,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        'وصفات اليوم',
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                              color: accent,
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  title.isEmpty ? 'شنو نطبخ اليوم؟' : title,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: ink,
                                        fontWeight: FontWeight.w900,
                                        height: 1.18,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 2,
                                  children: [
                                    if (minutes > 0)
                                      _RecipeHeroMeta(
                                        icon: Icons.schedule_rounded,
                                        label: '$minutes دقيقة',
                                      ),
                                    if (servings > 0)
                                      _RecipeHeroMeta(
                                        icon: Icons.people_outline_rounded,
                                        label: '$servings أشخاص',
                                      ),
                                    if (minutes <= 0 && servings <= 0)
                                      Text(
                                        'كل المقادير بسلة وحدة',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: const Color(0xFFD4E2D7),
                                            ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 42,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2E7CC),
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          title.isEmpty
                                              ? 'اكتشف الوصفات'
                                              : 'شوف الوصفة',
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                                color: green,
                                                fontWeight: FontWeight.w900,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 18,
                                        color: green,
                                      ),
                                    ],
                                  ),
                                ),
                                if (title.isNotEmpty)
                                  TextButton(
                                    onPressed: onBrowse,
                                    style: TextButton.styleFrom(
                                      foregroundColor: ink,
                                      minimumSize: const Size(0, 44),
                                      padding: EdgeInsets.zero,
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                    ),
                                    child: const Text('كل الوصفات'),
                                  ),
                              ],
                            ),
                          ),
                          const Spacer(flex: 39),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RecipeHeroMeta extends StatelessWidget {
  const _RecipeHeroMeta({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: const Color(0xFFC0D5C5)),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: const Color(0xFFE0EEE4)),
        ),
      ),
    ],
  );
}

/// Budget remains an independent shortcut elsewhere in the home, not attached
/// to the culinary hero or inserted inside the recipe book.
class BudgetHomeShortcut extends StatelessWidget {
  const BudgetHomeShortcut({super.key});
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      leading: const FeatureIcon(
        icon: Icons.account_balance_wallet_outlined,
        size: 52,
      ),
      title: const Text(
        'مصروفي',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: const Text('شكد عندك، شكد صرفت، وشكد بقى؟'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        if (await requireAuthBeforeAction(
              context,
              featureArabic: 'مصروفي',
              featureEnglish: 'My budget',
            ) &&
            context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const BudgetScreen()),
          );
        }
      },
    ),
  );
}

class RecipeVisual extends StatelessWidget {
  const RecipeVisual({
    super.key,
    required this.recipe,
    required this.width,
    required this.height,
    this.animated = false,
  });
  final Map<String, dynamic> recipe;
  final double width, height;
  final bool animated;
  @override
  Widget build(BuildContext context) {
    final url = textValue(recipe['imageUrl']);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url.isNotEmpty)
              CachedAppImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: 720,
                maxWidthDiskCache: 900,
                placeholder: (_, _) => const RecipeKitchenBackdrop(),
                errorWidget: (_, _, _) => const RecipeKitchenBackdrop(),
              )
            else
              const RecipeKitchenBackdrop(),
            if (animated)
              RecipeCinematicMotion(effect: textValue(recipe['animation'])),
          ],
        ),
      ),
    );
  }
}

class RecipeHubScreen extends ConsumerStatefulWidget {
  const RecipeHubScreen({super.key});
  @override
  ConsumerState<RecipeHubScreen> createState() => _RecipeHubScreenState();
}

class _RecipeHubScreenState extends ConsumerState<RecipeHubScreen> {
  String mode = 'all';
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
        .recipes(mode: mode, offset: offset);
  }

  void refresh() {
    setState(load);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('وصفات اليوم'),
        actions: [
          IconButton(onPressed: refresh, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (!await requireAuthBeforeAction(
                context,
                featureArabic: 'إضافة وصفة',
              ) ||
              !context.mounted) {
            return;
          }
          final ok = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => const RecipeEditorScreen()),
          );
          if (ok == true && mounted) refresh();
        },
        icon: const Icon(Icons.add),
        label: const Text('أضف وصفة'),
      ),
      body: Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final entry in const {
                'all': 'كل الوصفات',
                'week': 'طبخات الأسبوع',
                'saved': 'المحفوظات',
              }.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: mode == entry.key,
                  onSelected: (_) async {
                    if (entry.key == 'saved' &&
                        !await requireAuthBeforeAction(
                          context,
                          featureArabic: 'وصفاتك المحفوظة',
                        )) {
                      return;
                    }
                    if (!mounted) return;
                    setState(() {
                      mode = entry.key;
                      offset = 0;
                      load();
                    });
                  },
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
                  return Center(
                    child: FilledButton(
                      onPressed: refresh,
                      child: const Text('حاول مرة ثانية'),
                    ),
                  );
                }
                final rows = snapshot.data ?? [];
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                  children: [
                    if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('بعد ماكو وصفات هنا')),
                      ),
                    ...rows.map(
                      (r) => RecipeListCard(
                        recipe: r,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RecipeDetailScreen(
                                recipeId: intValue(r['id']),
                              ),
                            ),
                          );
                          if (mounted) refresh();
                        },
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (offset > 0)
                          TextButton(
                            onPressed: () => setState(() {
                              offset = (offset - 25).clamp(0, 100000).toInt();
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
}

class RecipeListCard extends StatelessWidget {
  const RecipeListCard({super.key, required this.recipe, required this.onTap});
  final Map<String, dynamic> recipe;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            RecipeVisual(recipe: recipe, width: 98, height: 112),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    textValue(recipe['title']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${recipe['servings']} أشخاص • ${recipe['minutes']} دقيقة',
                  ),
                  Text(
                    '⭐ ${recipe['rating']} • انطلبت ${recipe['completedCount']} مرة',
                  ),
                  Text(
                    textValue(recipe['authorName']),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}

class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({
    super.key,
    required this.recipeId,
    this.admin = false,
  });
  final int recipeId;
  final bool admin;
  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  late Future<Map<String, dynamic>> future;
  final excluded = <int>{};
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    final auth = ref.read(authControllerProvider);
    future = ref
        .read(budgetRecipesApiProvider)
        .recipe(
          widget.recipeId,
          admin: widget.admin,
          authenticated: auth.isAuthed && auth.isCustomer,
        );
  }

  void refresh() {
    if (mounted) setState(load);
  }

  Future<bool> missingConfirm(List<Map<String, dynamic>> rows) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('بعض المقادير غير متوفرة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...rows.map(
                  (r) => ListTile(
                    title: Text(textValue(r['ingredientText'])),
                    subtitle: Text(textValue(r['amountText'])),
                    leading: const Icon(Icons.warning_amber),
                  ),
                ),
                const Text('تحب تتابع وتضيف المقادير المتوفرة فقط؟'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إي، تابع'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> add() async {
    if (busy ||
        !await requireAuthBeforeAction(
          context,
          featureArabic: 'ضيف المقادير للسلة',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final api = ref.read(budgetRecipesApiProvider);
      var quote = await api.prepare(widget.recipeId, excluded.toList());
      if (!mounted) return;
      final missing = asRows(quote['missing']);
      if (asRows(quote['lines']).isEmpty) {
        recipeNotice(
          context,
          'ماكو مقادير متوفرة للإضافة. تقدر تقرأ طريقة الطبخ.',
        );
        refresh();
        return;
      }
      if (missing.isNotEmpty) {
        if (!await missingConfirm(missing) || !mounted) return;
        quote = await api.prepare(
          widget.recipeId,
          excluded.toList(),
          acceptMissing: true,
        );
        if (!mounted) return;
        final initial = missing.map((r) => intValue(r['ingredientId'])).toSet();
        final changed = asRows(quote['missing'])
            .where((r) => !initial.contains(intValue(r['ingredientId'])))
            .toList();
        if (changed.isNotEmpty &&
            (!await missingConfirm(changed) || !mounted)) {
          return;
        }
      }
      final selection = textValue(quote['selectionId']);
      final items = asRows(quote['lines'])
          .map((r) {
            final variantId = intValue(r['variantId']);
            return CartItemModel(
              product: ProductModel.fromJson(asMap(r['product'])),
              quantity: intValue(r['quantity']),
              merchantId: intValue(r['merchantId']),
              merchantName: textValue(r['merchantName']),
              selectedVariantId: variantId > 0 ? variantId : null,
              selectedVariantSelections: asRows(r['variantSelections']),
            );
          })
          .toList();
      final result = ref
          .read(cartControllerProvider.notifier)
          .addRecipeItems(items, selection);
      if (result != RecipeCartStatus.added) {
        recipeNotice(
          context,
          result == RecipeCartStatus.storeLimitExceeded
              ? 'السلة تسمح بحد أقصى ٦ متاجر. ما ضفنا أي مادة.'
              : 'الكمية أو التوفر تغيّر، ما ضفنا أي مادة. حاول مرة ثانية.',
        );
        return;
      }
      recipeNotice(
        context,
        'ضفنا المقادير للسلة. راجع السعر النهائي قبل الطلب.',
      );
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
      refresh();
    } catch (_) {
      if (mounted) {
        recipeNotice(context, 'تعذر إضافة المقادير، حاول مرة ثانية.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> react(
    Map<String, dynamic> recipe, {
    bool toggleLike = false,
    bool toggleSave = false,
  }) async {
    if (!await requireAuthBeforeAction(
          context,
          featureArabic: 'التفاعل مع الوصفات',
        ) ||
        !mounted) {
      return;
    }
    final r = asMap(recipe['reaction']);
    try {
      await ref
          .read(budgetRecipesApiProvider)
          .react(
            widget.recipeId,
            toggleLike ? r['liked'] != true : r['liked'] == true,
            toggleSave ? r['saved'] != true : r['saved'] == true,
          );
      refresh();
    } catch (_) {
      if (mounted) recipeNotice(context, 'تعذر حفظ التفاعل');
    }
  }

  Future<void> addReview() async {
    if (!await requireAuthBeforeAction(context, featureArabic: 'تقييم وصفة') ||
        !mounted) {
      return;
    }
    int rating = 5;
    final comment = TextEditingController();
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('شلون كانت الوصفة؟'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                children: List.generate(
                  5,
                  (i) => IconButton(
                    onPressed: () => setDialog(() => rating = i + 1),
                    icon: Icon(
                      i < rating ? Icons.star : Icons.star_border,
                      color: Colors.amber,
                    ),
                  ),
                ),
              ),
              TextField(
                controller: comment,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: 'اكتب تجربتك (اختياري)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('انشر التقييم'),
            ),
          ],
        ),
      ),
    );
    final msg = comment.text;
    comment.dispose();
    if (yes == true && mounted) {
      try {
        await ref
            .read(budgetRecipesApiProvider)
            .review(widget.recipeId, rating, msg);
        refresh();
      } catch (_) {
        if (mounted) recipeNotice(context, 'تعذر إرسال التقييم');
      }
    }
  }

  Future<void> moderate(Map<String, dynamic> r) async {
    String status = textValue(r['status']);
    if (status.isEmpty) status = 'pending';
    DateTime? day = DateTime.tryParse(textValue(r['featuredDay'])),
        week = DateTime.tryParse(textValue(r['featuredWeek']));
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('مراجعة الوصفة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: status,
                  items:
                      const {
                            'pending': 'قيد المراجعة',
                            'published': 'منشورة',
                            'rejected': 'مرفوضة',
                            'archived': 'مؤرشفة',
                          }.entries
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setDialog(() => status = v!),
                ),
                ListTile(
                  title: Text(day == null ? 'حدد وصفة اليوم' : dateValue(day!)),
                  trailing: IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => setDialog(() => day = null),
                  ),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: day ?? DateTime.now(),
                      firstDate: DateTime(2025),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) setDialog(() => day = d);
                  },
                ),
                ListTile(
                  title: Text(
                    week == null ? 'حدد أسبوع الوصفة' : dateValue(week!),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () => setDialog(() => week = null),
                  ),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: week ?? DateTime.now(),
                      firstDate: DateTime(2025),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) {
                      setDialog(
                        () => week = d.subtract(Duration(days: d.weekday - 1)),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('احفظ'),
            ),
          ],
        ),
      ),
    );
    if (yes == true && mounted) {
      try {
        await ref.read(budgetRecipesApiProvider).moderateRecipe(
          widget.recipeId,
          {
            'status': status,
            'featuredDay': day == null ? null : dateValue(day!),
            'featuredWeek': week == null ? null : dateValue(week!),
          },
        );
        refresh();
      } catch (_) {
        if (mounted) recipeNotice(context, 'تعذر حفظ المراجعة');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('كتاب الوصفات')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || snapshot.data == null) {
          return Center(
            child: FilledButton(
              onPressed: refresh,
              child: const Text('تعذر تحميل الوصفة، حاول مرة ثانية'),
            ),
          );
        }
        final recipe = snapshot.data!, quote = asMap(recipe['quote']);
        final missing = asRows(quote['missing'])
            .map((r) => intValue(r['ingredientId']))
            .toSet();
        final reaction = asMap(recipe['reaction']);
        final lines = asRows(quote['lines']);
        final ingredients = asRows(recipe['ingredients']);
        var estimate = 0.0;
        for (final i in ingredients) {
          if (excluded.contains(intValue(i['id'])) ||
              missing.contains(intValue(i['id']))) {
            continue;
          }
          final line = lines
              .where(
                (l) => intValue(l['productId']) == intValue(i['productId']),
              )
              .firstOrNull;
          if (line != null && intValue(line['quantity']) > 0) {
            estimate +=
                moneyValue(line['estimatedLineTotal']) /
                intValue(line['quantity']) *
                intValue(i['packageQuantity']);
          }
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            RecipeVisual(
              recipe: recipe,
              width: double.infinity,
              height: 224,
              animated: true,
            ),
            const SizedBox(height: 12),
            Text(
              textValue(recipe['title']),
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  avatar: const Icon(Icons.people_outline, size: 18),
                  label: Text('${recipe['servings']} أشخاص'),
                ),
                Chip(
                  avatar: const Icon(Icons.schedule, size: 18),
                  label: Text('${recipe['minutes']} دقيقة'),
                ),
                Chip(
                  avatar: const Icon(Icons.shopping_bag_outlined, size: 18),
                  label: Text('انطلبت ${recipe['completedCount']} مرة'),
                ),
              ],
            ),
            Text(textValue(recipe['description'])),
            if (widget.admin)
              FilledButton(
                onPressed: () => moderate(recipe),
                child: const Text('مراجعة ونشر / تحديد وصفة اليوم والأسبوع'),
              ),
            if (!widget.admin)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => react(recipe, toggleLike: true),
                    icon: Icon(
                      reaction['liked'] == true
                          ? Icons.favorite
                          : Icons.favorite_border,
                    ),
                    label: Text('${recipe['likeCount']}'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => react(recipe, toggleSave: true),
                    icon: Icon(
                      reaction['saved'] == true
                          ? Icons.bookmark
                          : Icons.bookmark_border,
                    ),
                    label: const Text('احفظ'),
                  ),
                ],
              ),
            const SizedBox(height: 15),
            Text('المقادير', style: Theme.of(context).textTheme.titleLarge),
            const Text('شيل علامة الصح من المواد الموجودة عندك بالبيت.'),
            if (missing.isNotEmpty)
              Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: ListTile(
                  leading: Icon(
                    Icons.info_outline,
                    color: Theme.of(context).colorScheme.onTertiaryContainer,
                  ),
                  title: Text(
                    'بعض المقادير غير متوفرة حالياً',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                  ),
                  subtitle: Text(
                    'تقدر تكمل بالمواد المتوفرة بعد ما تأكد اختيارك.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                  ),
                ),
              ),
            ...ingredients.map((i) {
              final line = lines
                  .where(
                    (l) => intValue(l['productId']) == intValue(i['productId']),
                  )
                  .firstOrNull;
              final option = line == null
                  ? ''
                  : textValue(line['variantLabel']).trim();
              final linked = line == null
                  ? ''
                  : ' • ${asMap(line['product'])['name']}${option.isEmpty ? '' : ' ($option)'} من ${line['merchantName']} (${i['packageQuantity']} عبوة)';
              return Card(
                elevation: 0,
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: CheckboxListTile(
                  value: !excluded.contains(intValue(i['id'])),
                  title: Text(textValue(i['ingredientText'])),
                  subtitle: Text(
                    '${i['amountText']}$linked${missing.contains(intValue(i['id'])) ? ' • غير متوفر حالياً' : ''}',
                  ),
                  onChanged: widget.admin
                      ? null
                      : (v) => setState(() {
                          final id = intValue(i['id']);
                          if (v == true) {
                            excluded.remove(id);
                          } else {
                            excluded.add(id);
                          }
                        }),
                ),
              );
            }),
            Text(
              'السعر التقريبي للمقادير: ${iqd(estimate)}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'قبل أجور التوصيل والخدمة. السعر والتوفر النهائيان بالسلة.',
            ),
            if (!widget.admin)
              FilledButton.icon(
                onPressed: busy ? null : add,
                icon: const Icon(Icons.shopping_basket),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                label: Text(busy ? 'جاري التحقق...' : 'ضيف المقادير للسلة'),
              ),
            const SizedBox(height: 20),
            Text('طريقة الطبخ', style: Theme.of(context).textTheme.titleLarge),
            ...((recipe['steps'] as List?) ?? []).asMap().entries.map(
              (e) => Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    foregroundColor: Theme.of(context)
                        .colorScheme
                        .onPrimaryContainer,
                    child: Text('${e.key + 1}'),
                  ),
                  title: Text(textValue(e.value)),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'تقييمات الناس ⭐ ${recipe['rating']}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (!widget.admin)
              OutlinedButton(
                onPressed: addReview,
                child: const Text('اكتب تقييمك'),
              ),
            ...asRows(recipe['reviews']).map(
              (r) => Card(
                child: ListTile(
                  title: Text('${r['name']} • ⭐ ${r['rating']}'),
                  subtitle: Text(textValue(r['comment'])),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _Ingredient {
  final name = TextEditingController(),
      amount = TextEditingController(),
      packs = TextEditingController(text: '1');
  Map<String, dynamic>? product;
  void dispose() {
    name.dispose();
    amount.dispose();
    packs.dispose();
  }
}

class RecipeEditorScreen extends ConsumerStatefulWidget {
  const RecipeEditorScreen({super.key, this.admin = false});
  final bool admin;
  @override
  ConsumerState<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

class _RecipeEditorScreenState extends ConsumerState<RecipeEditorScreen> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(),
      desc = TextEditingController(),
      servings = TextEditingController(text: '4'),
      minutes = TextEditingController(text: '30'),
      steps = TextEditingController();
  final ingredients = <_Ingredient>[_Ingredient()];
  String animation = 'none';
  LocalImageFile? photo;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [title, desc, servings, minutes, steps]) {
      c.dispose();
    }
    for (final i in ingredients) {
      i.dispose();
    }
    super.dispose();
  }

  Future<void> pickProduct(_Ingredient ing) async {
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          ProductPickerDialog(admin: widget.admin, initial: ing.name.text),
    );
    if (selected != null && mounted) {
      setState(() {
        ing.product = selected;
        if (ing.name.text.trim().isEmpty) {
          ing.name.text = textValue(selected['name']);
        }
      });
    }
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final api = ref.read(budgetRecipesApiProvider);
      final image = photo == null
          ? null
          : await api.uploadRecipeImage(photo!, admin: widget.admin);
      await api.createRecipe({
        'title': title.text,
        'description': desc.text,
        'servings': tryParseLocalizedInt(servings.text),
        'minutes': tryParseLocalizedInt(minutes.text),
        'animation': animation,
        'imageUrl': image,
        'steps': steps.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        'ingredients': ingredients
            .map(
              (i) => {
                'ingredientText': i.name.text,
                'amountText': i.amount.text,
                'productId': i.product?['productId'],
                'packageQuantity': tryParseLocalizedInt(i.packs.text) ?? 1,
              },
            )
            .toList(),
      }, admin: widget.admin);
      if (mounted) {
        recipeNotice(
          context,
          widget.admin ? 'تم نشر الوصفة' : 'وصلت وصفتك للمراجعة!',
        );
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        recipeNotice(
          context,
          'ما قدرنا نحفظ الوصفة، راجع المقادير وحاول ثانية.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? requiredText(String? v) =>
      v == null || v.trim().isEmpty ? 'اكتب هذا الحقل' : null;
  String? number(String? v, int min, int max) {
    final n = tryParseLocalizedInt(v);
    return n == null || n < min || n > max ? 'اكتب رقم من $min إلى $max' : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.admin ? 'أضف وصفة رسمية' : 'شارك وصفتك')),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: title,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'اسم الأكلة'),
            validator: requiredText,
          ),
          TextFormField(
            controller: desc,
            maxLength: 1000,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'وصف مختصر'),
          ),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: servings,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'عدد الأشخاص'),
                  validator: (v) => number(v, 1, 50),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: minutes,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'مدة الطبخ / دقيقة',
                  ),
                  validator: (v) => number(v, 1, 1440),
                ),
              ),
            ],
          ),
          DropdownButtonFormField<String>(
            initialValue: animation,
            decoration: const InputDecoration(labelText: 'حركة البطاقة'),
            items:
                const {
                      'none': 'بدون حركة',
                      'steam': 'بخار ♨️',
                      'fire': 'نار 🔥',
                      'ice': 'ثلج ❄️',
                    }.entries
                    .map(
                      (e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                    )
                    .toList(),
            onChanged: (v) => setState(() => animation = v ?? 'none'),
          ),
          const SizedBox(height: 12),
          RecipeVisual(
            recipe: {'animation': animation},
            width: double.infinity,
            height: 108,
            animated: true,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () async {
                    final file = await pickImageFromDevice();
                    if (file != null && mounted) setState(() => photo = file);
                  },
            icon: const Icon(Icons.photo_camera),
            label: Text(photo == null ? 'أضف صورة' : photo!.name),
          ),
          const SizedBox(height: 15),
          Text('المقادير', style: Theme.of(context).textTheme.titleLarge),
          const Text(
            'اكتب اسم المادة وابحث عنها بمتاجر مسلكي. إذا مو موجودة، خلها مكتوبة فقط.',
          ),
          ...ingredients.asMap().entries.map((entry) {
            final i = entry.value;
            return Card(
              key: ObjectKey(i),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('مكون ${entry.key + 1}')),
                        if (ingredients.length > 1)
                          IconButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    ingredients.remove(i);
                                    i.dispose();
                                  }),
                            icon: const Icon(Icons.delete_outline),
                          ),
                      ],
                    ),
                    TextFormField(
                      controller: i.name,
                      maxLength: 180,
                      decoration: const InputDecoration(
                        labelText: 'اسم المادة',
                        hintText: 'مثلاً تمن',
                      ),
                      validator: requiredText,
                    ),
                    TextFormField(
                      controller: i.amount,
                      maxLength: 100,
                      decoration: const InputDecoration(
                        labelText: 'الكمية بالوصفة',
                        hintText: 'كيلو أو كوب أو ملعقة',
                      ),
                      validator: requiredText,
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => pickProduct(i),
                      icon: const Icon(Icons.search),
                      label: Text(
                        i.product == null
                            ? 'ابحث عن المادة داخل مسلكي'
                            : '${i.product!['name']} • ${i.product!['merchantName']}',
                      ),
                    ),
                    if (i.product != null) ...[
                      TextFormField(
                        controller: i.packs,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'عدد العبوات التي ستضاف للسلة',
                          helperText:
                              'مثلاً عبوة ٥٠٠ غرام: تحتاج عبوتين لكل كيلو',
                        ),
                        validator: (v) => number(v, 1, 100),
                      ),
                      TextButton(
                        onPressed: () => setState(() => i.product = null),
                        child: const Text('اتركها كتابة فقط'),
                      ),
                    ] else
                      const Text(
                        'مادة مكتوبة، لن تضاف للسلة إن لم تكن مرتبطة بمنتج.',
                      ),
                  ],
                ),
              ),
            );
          }),
          OutlinedButton.icon(
            onPressed: ingredients.length >= 30 || busy
                ? null
                : () => setState(() => ingredients.add(_Ingredient())),
            icon: const Icon(Icons.add),
            label: const Text('أضف مقدار'),
          ),
          TextFormField(
            controller: steps,
            minLines: 4,
            maxLines: 10,
            decoration: const InputDecoration(
              labelText: 'طريقة الطبخ',
              hintText: 'اكتب كل خطوة بسطر منفصل',
            ),
            validator: (v) {
              if (requiredText(v) != null) return requiredText(v);
              final rows = v!
                  .split('\n')
                  .where((e) => e.trim().isNotEmpty)
                  .toList();
              return rows.length > 30 || rows.any((e) => e.trim().length > 1000)
                  ? 'بحد أقصى ٣٠ خطوة، كل خطوة أقل من ١٠٠٠ حرف'
                  : null;
            },
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(
              busy
                  ? 'جاري الحفظ...'
                  : widget.admin
                  ? 'انشر الوصفة'
                  : 'أرسل للمراجعة',
            ),
          ),
        ],
      ),
    ),
  );
}

class ProductPickerDialog extends ConsumerStatefulWidget {
  const ProductPickerDialog({
    super.key,
    required this.admin,
    required this.initial,
  });
  final bool admin;
  final String initial;
  @override
  ConsumerState<ProductPickerDialog> createState() =>
      _ProductPickerDialogState();
}

class _ProductPickerDialogState extends ConsumerState<ProductPickerDialog> {
  late final TextEditingController ctrl;
  Future<List<Map<String, dynamic>>>? future;
  @override
  void initState() {
    super.initState();
    ctrl = TextEditingController(text: widget.initial);
    if (ctrl.text.trim().isNotEmpty) search();
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void search() {
    final term = ctrl.text.trim();
    if (term.isEmpty) return;
    setState(
      () => future = ref
          .read(budgetRecipesApiProvider)
          .searchProducts(term, admin: widget.admin),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('المواد المتوفرة بمسلكي'),
    content: SizedBox(
      width: 400,
      height: 360,
      child: Column(
        children: [
          TextField(
            controller: ctrl,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              hintText: 'مثلاً رز أو تمن',
              suffixIcon: IconButton(
                onPressed: search,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: future == null
                ? const Center(child: Text('اكتب اسم المادة'))
                : FutureBuilder<List<Map<String, dynamic>>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return const Center(child: Text('تعذر البحث'));
                      }
                      final rows = snapshot.data ?? [];
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text('ماكو مادة مطابقة؛ تقدر تكتبها يدوياً.'),
                        );
                      }
                      return ListView(
                        children: rows
                            .map(
                              (p) => ListTile(
                                title: Text(textValue(p['name'])),
                                subtitle: Text(
                                  '${p['merchantName']} • ${iqd(p['discountedPrice'] ?? p['price'])}',
                                ),
                                onTap: () => Navigator.pop(context, p),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('رجوع'),
      ),
    ],
  );
}
