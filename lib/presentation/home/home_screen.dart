import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/presentation/cartera/cartera_section.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/home/kitchen_section.dart';
import 'package:despensa_semanal/presentation/home/settings_section.dart';
import 'package:despensa_semanal/presentation/home/shopping_section.dart';
import 'package:despensa_semanal/presentation/summary/summary_section.dart';
import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

export '../../data/catalog/bundled_catalog.dart' show loadCatalog;

enum _HomePage { recipes, summary, shopping, kitchen, settings }

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    this.loader = loadCatalog,
    this.documentaryLoader,
    this.store,
    this.preparationStore,
  });

  final Future<SeedCatalog> Function() loader;
  final Future<DocumentaryCatalog> Function()? documentaryLoader;
  final UserDataStore? store;
  final PreparationStore? preparationStore;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        catalogLoaderProvider.overrideWithValue(loader),
        if (documentaryLoader != null)
          documentaryLoaderProvider.overrideWithValue(documentaryLoader),
        if (store != null) userDataStoreProvider.overrideWithValue(store!),
        if (preparationStore != null)
          preparationStoreProvider.overrideWithValue(preparationStore!),
      ],
      child: const _HomeView(),
    );
  }
}

class _HomeView extends ConsumerStatefulWidget {
  const _HomeView();

  @override
  ConsumerState<_HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<_HomeView> {
  _HomePage page = _HomePage.recipes;
  String query = '';
  bool _showCartera = false;

  Future<void> _addRecipeToPlan(Recipe recipe) async {
    final current = ref.read(userDataProvider).value;
    final batches = current?.planBatches[recipe.id] ?? 0;
    if (batches > 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${recipe.name} ya está en tu plan.')),
      );
      return;
    }
    try {
      await ref.read(userDataProvider.notifier).setPlanBatches(recipe.id, 1);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Añadido al plan: ${recipe.name}')),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo añadir al plan: ${_uiError(error)}'),
        ),
      );
    }
  }

  void showMeasures(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Medidas y equivalencias'),
        scrollable: true,
        content: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Las cantidades en ml son volumen, no peso. '
              'No se muestran equivalencias en gramos.',
            ),
            SizedBox(height: 12),
            Text('1 taza = 240 ml'),
            Text('1 cucharada = 15 ml'),
            Text('1 cucharadita = 5 ml'),
            SizedBox(height: 12),
            Text(
              'Ejemplo: 200 ml de lechuga rebanada = '
              '¾ de taza + 1 cucharada + 1 cucharadita.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _createVariant(
    BuildContext context,
    Recipe baseRecipe,
    SeedCatalog catalog,
  ) async {
    final input = await showDialog<_VariantInput>(
      context: context,
      builder: (context) => _VariantDialog(
        recipe: baseRecipe,
        ingredients: {
          for (final ingredient in catalog.ingredients)
            ingredient.id: ingredient,
        },
      ),
    );
    if (input == null || !context.mounted) return;
    try {
      final variant = await ref
          .read(userDataProvider.notifier)
          .createVariant(
            baseRecipeId: baseRecipe.id,
            name: input.name,
            replacements: input.replacements,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Variante guardada: ${variant.name}')),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo guardar la variante: ${_uiError(error)}'),
        ),
      );
    }
  }

  Future<void> _deleteVariant(
    BuildContext context,
    RecipeVariant variant,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar variante'),
        content: Text(
          '¿Eliminar "${variant.name}"? También se quitará del plan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(userDataProvider.notifier).deleteVariant(variant.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Variante eliminada: ${variant.name}')),
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo eliminar la variante: ${_uiError(error)}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogAsync = ref.watch(catalogProvider);
    final userDataAsync = ref.watch(userDataProvider);
    final catalog = catalogAsync.value;
    final data = userDataAsync.value;
    String? shoppingProgress;
    Widget content;
    if (catalogAsync.hasError) {
      content = Center(
        child: TextButton(
          onPressed: () => ref.invalidate(catalogProvider),
          child: const Text('No se pudo abrir el catálogo. Reintentar'),
        ),
      );
    } else if (userDataAsync.hasError) {
      content = Center(
        child: TextButton(
          onPressed: () => ref.invalidate(userDataProvider),
          child: const Text('No se pudieron abrir tus datos. Reintentar'),
        ),
      );
    } else if (catalog == null || data == null) {
      content = const Center(child: CircularProgressIndicator());
    } else {
      final ingredients = {
        for (final ingredient in catalog.ingredients) ingredient.id: ingredient,
      };
      final baseRecipesById = {
        for (final recipe in catalog.recipes) recipe.id: recipe,
      };
      final effectiveVariants = <({RecipeVariant variant, Recipe recipe})>[];
      for (final variant in data.variants) {
        final base = baseRecipesById[variant.baseRecipeId];
        if (base == null) {
          continue;
        }
        try {
          effectiveVariants.add((
            variant: variant,
            recipe: variant.applyTo(
              baseRecipe: base,
              ingredients: catalog.ingredients,
            ),
          ));
        } on ArgumentError {
          continue;
        }
      }
      final recipesById = <String, Recipe>{
        ...baseRecipesById,
        for (final entry in effectiveVariants) entry.recipe.id: entry.recipe,
      };
      if (_showCartera) {
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              key: const ValueKey('cartera_back'),
              tooltip: 'Volver a Recetas',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _showCartera = false),
            ),
            title: const Text('Cartera'),
          ),
          body: SafeArea(
            child: CarteraSection(
              ingredients: ingredients,
              recipes: recipesById,
              planBatches: data.planBatches,
              onAddToPlan: _addRecipeToPlan,
            ),
          ),
        );
      }
      final planByRecipe = <Recipe, int>{};
      for (final entry in data.planBatches.entries) {
        final recipe = recipesById[entry.key];
        if (recipe != null && entry.value > 0) {
          planByRecipe[recipe] = entry.value;
        }
      }
      final requiredAmounts = totals(planByRecipe);
      final lines = buildShoppingLines(
        requiredAmounts: requiredAmounts,
        units: {
          for (final ingredient in catalog.ingredients)
            ingredient.id: ingredient.canonicalUnit,
        },
        availableAmounts: inventoryBalances(data.movements),
        prices: data.prices,
        presentations: data.presentations,
      );
      final summary = summarizeShopping(lines, budgetMxn: data.budgetMxn);
      final markedCount = lines
          .where((line) => data.markedIngredients.contains(line.ingredientId))
          .length;
      if (page == _HomePage.shopping) {
        shoppingProgress = '$markedCount de ${lines.length}';
      }
      final queryTerms = foldDocumentarySearchText(query)
          .split(RegExp(r'\s+'))
          .where((term) => term.isNotEmpty)
          .toList();
      bool matchesQuery(Recipe recipe) {
        if (queryTerms.isEmpty) {
          return true;
        }
        final searchText = foldDocumentarySearchText(
          [
            recipe.name,
            for (final item in recipe.ingredients) ...[
              ingredients[item.ingredientId]?.name ?? '',
              ...(ingredients[item.ingredientId]?.aliases ?? const <String>[]),
            ],
          ].join('\n'),
        );
        return queryTerms.every(searchText.contains);
      }

      final recipeCards =
          <({Recipe recipe, RecipeVariant? variant, String? baseName})>[];
      for (final base in catalog.recipes) {
        if (matchesQuery(base)) {
          recipeCards.add((recipe: base, variant: null, baseName: null));
        }
        for (final entry in effectiveVariants) {
          if (entry.variant.baseRecipeId == base.id &&
              matchesQuery(entry.recipe)) {
            recipeCards.add((
              recipe: entry.recipe,
              variant: entry.variant,
              baseName: base.name,
            ));
          }
        }
      }
      final headerTitle = switch (page) {
        _HomePage.recipes => '¿Qué cocinamos?',
        _HomePage.summary => 'Resumen',
        _HomePage.shopping => 'Lista de compras',
        _HomePage.kitchen => 'Mi cocina',
        _HomePage.settings => 'Ajustes',
      };
      final headerSubtitle = switch (page) {
        _HomePage.recipes => 'Abre una receta y ajusta las raciones.',
        _HomePage.summary => 'Compras, existencias, calendario y sugerencias.',
        _HomePage.shopping => 'Lo que falta comprar según tu plan.',
        _HomePage.kitchen =>
          'Lotes preparados, porciones, calendario e inventario.',
        _HomePage.settings => 'Presupuesto, marcas y precios MXN.',
      };
      final scheme = Theme.of(context).colorScheme;
      final header = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headerTitle,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                headerSubtitle,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onPrimary),
              ),
              if (page == _HomePage.shopping) ...[
                const SizedBox(height: 4),
                Text(
                  'Marca lo que ya compraste.',
                  style: TextStyle(color: scheme.onPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  'Registrar compra lo suma a tu inventario sin duplicarlo.',
                  style: TextStyle(color: scheme.onPrimary),
                ),
              ],
            ],
          ),
        ),
      );
      content = ListView(
        key: PageStorageKey(page.name),
        scrollCacheExtent: const ScrollCacheExtent.pixels(3000),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
        children: [
          header,
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Datos guardados en tu dispositivo · Funciona sin conexión.',
            ),
          ),
          if (page == _HomePage.recipes) ...[
            TextFormField(
              key: const ValueKey('recipes_search'),
              initialValue: query,
              onChanged: (value) => setState(() => query = value.trim()),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar receta o ingrediente',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            _CarteraEntryCard(
              onTap: () {
                FocusScope.of(context).unfocus();
                setState(() => _showCartera = true);
              },
            ),
            if (recipeCards.isEmpty) const Text('No hay coincidencias.'),
            for (final card in recipeCards)
              _RecipeCard(
                recipe: card.recipe,
                variant: card.variant,
                baseRecipeName: card.baseName,
                batches: data.planBatches[card.recipe.id] ?? 0,
                ingredients: ingredients,
                onChanged: (value) {
                  ref
                      .read(userDataProvider.notifier)
                      .setPlanBatches(card.recipe.id, value);
                },
                onCreateVariant: card.variant == null
                    ? () => _createVariant(context, card.recipe, catalog)
                    : null,
                onDeleteVariant: card.variant == null
                    ? null
                    : () => _deleteVariant(context, card.variant!),
              ),
          ] else if (page == _HomePage.summary) ...[
            SummarySection(
              ingredients: ingredients,
              recipes: recipesById,
              snapshot: data,
              shoppingSummary: summary,
              onOpenKitchen: () => setState(() => page = _HomePage.kitchen),
            ),
          ] else if (page == _HomePage.shopping) ...[
            ShoppingSection(
              ingredients: ingredients,
              lines: lines,
              summary: summary,
              markedIngredients: data.markedIngredients,
            ),
          ] else if (page == _HomePage.kitchen) ...[
            KitchenSection(
              ingredients: ingredients,
              recipes: recipesById,
              snapshot: data,
            ),
          ] else ...[
            SettingsSection(ingredients: catalog.ingredients, snapshot: data),
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Despensa Semanal'),
        centerTitle: false,
        actions: [
          if (shoppingProgress != null)
            Center(
              child: Text(
                shoppingProgress,
                key: const ValueKey('shopping_progress'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton(
              onPressed: () => showMeasures(context),
              child: const Text('Medidas'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page.index,
        onDestinationSelected: (value) {
          setState(() => page = _HomePage.values[value]);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'Recetas',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            label: 'Resumen',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: 'Compras',
          ),
          NavigationDestination(
            icon: Icon(Icons.kitchen_outlined),
            label: 'Mi cocina',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            label: 'Ajustes',
          ),
        ],
      ),
      body: SafeArea(child: content),
    );
  }
}

final class _CarteraEntryCard extends StatelessWidget {
  const _CarteraEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const ValueKey('open_cartera'),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.deepGreen, AppColors.green],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.creamSurface.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.auto_stories_outlined,
                    color: AppColors.creamSurface,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cartera',
                        style: TextStyle(
                          color: AppColors.creamSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Todas las fichas de la guía',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.creamSurface.withValues(alpha: 0.88),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.creamSurface,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _RecipeCard extends StatelessWidget {
  const _RecipeCard({
    required this.recipe,
    required this.batches,
    required this.ingredients,
    required this.onChanged,
    this.variant,
    this.baseRecipeName,
    this.onCreateVariant,
    this.onDeleteVariant,
  });

  final Recipe recipe;
  final int batches;
  final Map<String, Ingredient> ingredients;
  final ValueChanged<int> onChanged;
  final RecipeVariant? variant;
  final String? baseRecipeName;
  final VoidCallback? onCreateVariant;
  final VoidCallback? onDeleteVariant;

  @override
  Widget build(BuildContext context) {
    final variantNote = variant == null
        ? null
        : 'Variante de ${baseRecipeName ?? variant!.baseRecipeId}';
    final planStatus = batches == 0
        ? ingredientCountLabel(recipe.ingredients.length)
        : 'En compras · ${servingCountLabel(batches * recipe.baseServings)}';
    return Card(
      key: ValueKey(recipe.id),
      color: Colors.white,
      elevation: 0,
      child: ExpansionTile(
        key: PageStorageKey('recipe_${recipe.id}'),
        title: Text(
          recipe.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          variantNote == null ? planStatus : '$variantNote · $planStatus',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (variant != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Text(
                'Sustitución manual sin equivalencia culinaria verificada.',
              ),
            ),
          for (final item in recipe.ingredients)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text(ingredients[item.ingredientId]!.name)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      quantityLabel(
                        ingredients[item.ingredientId]!,
                        item.quantity.amount *
                            Decimal.fromInt(batches == 0 ? 1 : batches),
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ),
          const Divider(),
          Text(recipe.instructions),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: batches == 0
                    ? FilledButton(
                        onPressed: () => onChanged(1),
                        child: Text(
                          'Añadir a compras · '
                          '${servingCountLabel(recipe.baseServings)}',
                        ),
                      )
                    : Row(
                        children: [
                          IconButton(
                            tooltip: 'Reducir raciones',
                            onPressed: () => onChanged(batches - 1),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Expanded(
                            child: Text(
                              'Raciones: ${batches * recipe.baseServings}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Aumentar raciones',
                            onPressed: () => onChanged(batches + 1),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
              ),
              if (variant == null && onCreateVariant != null)
                IconButton(
                  key: ValueKey('create_variant_${recipe.id}'),
                  tooltip: 'Crear variante',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: onCreateVariant,
                  icon: const Icon(Icons.swap_horiz),
                ),
              if (variant != null && onDeleteVariant != null)
                IconButton(
                  key: ValueKey('delete_variant_${recipe.id}'),
                  tooltip: 'Eliminar variante',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: onDeleteVariant,
                  icon: const Icon(Icons.delete_outline),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

final class _VariantInput {
  const _VariantInput(this.name, this.replacements);

  final String name;
  final List<RecipeReplacement> replacements;
}

final class _VariantDialog extends StatefulWidget {
  const _VariantDialog({required this.recipe, required this.ingredients});

  final Recipe recipe;
  final Map<String, Ingredient> ingredients;

  @override
  State<_VariantDialog> createState() => _VariantDialogState();
}

final class _VariantDialogState extends State<_VariantDialog> {
  final TextEditingController _name = TextEditingController();
  final Map<String, String> _targets = {};
  final Map<String, TextEditingController> _quantities = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final item in widget.recipe.ingredients) {
      _targets[item.ingredientId] = '';
      _quantities[item.ingredientId] = TextEditingController();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<Ingredient> _targetOptions(String sourceId) {
    final recipeIds = {
      for (final item in widget.recipe.ingredients) item.ingredientId,
    };
    final options = [
      for (final ingredient in widget.ingredients.values)
        if (ingredient.id != sourceId && !recipeIds.contains(ingredient.id))
          ingredient,
    ];
    options.sort((a, b) => a.name.compareTo(b.name));
    return options;
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Escribe un nombre para la variante.');
      return;
    }
    final replacements = <RecipeReplacement>[];
    final usedTargets = <String>{};
    for (final item in widget.recipe.ingredients) {
      final sourceId = item.ingredientId;
      final targetId = _targets[sourceId] ?? '';
      if (targetId.isEmpty) {
        continue;
      }
      final target = widget.ingredients[targetId];
      if (target == null) {
        setState(() => _error = 'Elige un ingrediente válido del catálogo.');
        return;
      }
      if (!usedTargets.add(targetId)) {
        setState(
          () =>
              _error = 'No puedes usar el mismo ingrediente destino dos veces.',
        );
        return;
      }
      final Decimal amount;
      try {
        amount = Decimal.parse(_quantities[sourceId]!.text.trim());
      } on FormatException {
        setState(
          () => _error = 'Escribe una cantidad exacta para ${target.name}.',
        );
        return;
      }
      if (!amount.isPositive) {
        setState(
          () => _error = 'La cantidad de ${target.name} debe ser mayor a cero.',
        );
        return;
      }
      try {
        replacements.add(
          RecipeReplacement(
            sourceIngredientId: sourceId,
            targetIngredientId: targetId,
            quantity: Quantity(amount: amount, unit: target.canonicalUnit),
          ),
        );
      } on ArgumentError {
        setState(() => _error = 'Revisa el reemplazo seleccionado.');
        return;
      }
    }
    if (replacements.isEmpty) {
      setState(() => _error = 'Elige al menos un ingrediente de reemplazo.');
      return;
    }
    final candidate = RecipeVariant(
      id: 'variant_validation',
      baseRecipeId: widget.recipe.id,
      name: name,
      replacements: replacements,
    );
    try {
      candidate.applyTo(
        baseRecipe: widget.recipe,
        ingredients: widget.ingredients.values,
      );
    } on ArgumentError {
      setState(
        () => _error =
            'La sustitución no es válida; revisa ingredientes y cantidades.',
      );
      return;
    }
    Navigator.pop(context, _VariantInput(name, replacements));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Nueva variante de ${widget.recipe.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sustitución manual: no hay equivalencia culinaria verificada ni '
            'conversión automática entre ingredientes. Escribe la cantidad '
            'exacta en la unidad explícita del ingrediente nuevo.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('variant_name'),
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Nombre de la variante',
            ),
          ),
          const SizedBox(height: 12),
          for (final item in widget.recipe.ingredients) _ingredientRow(item),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Guardar variante')),
      ],
    );
  }

  Widget _ingredientRow(RecipeIngredient item) {
    final sourceId = item.ingredientId;
    final source = widget.ingredients[sourceId];
    final sourceName = source?.name ?? sourceId;
    final originalLabel = source == null
        ? item.quantity.toString()
        : quantityLabel(source, item.quantity.amount);
    final targetId = _targets[sourceId] ?? '';
    final target = targetId.isEmpty ? null : widget.ingredients[targetId];
    return Padding(
      key: ValueKey('variant_row_$sourceId'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$sourceName · original $originalLabel',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            key: ValueKey('variant_target_$sourceId'),
            initialValue: targetId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Reemplazar por'),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Mantener original'),
              ),
              for (final option in _targetOptions(sourceId))
                DropdownMenuItem(
                  value: option.id,
                  child: Text(
                    '${option.name} (${_unitInputLabel(option.canonicalUnit)})',
                  ),
                ),
            ],
            onChanged: (value) {
              setState(() {
                _targets[sourceId] = value ?? '';
                _quantities[sourceId]!.clear();
                _error = null;
              });
            },
          ),
          if (target != null) ...[
            const SizedBox(height: 4),
            TextField(
              key: ValueKey('variant_quantity_$sourceId'),
              controller: _quantities[sourceId],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText:
                    'Cantidad exacta en ${_unitInputLabel(target.canonicalUnit)}',
                helperText:
                    'Unidad explícita de ${target.name}; no se convierten unidades.',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _unitInputLabel(CanonicalUnit unit) => switch (unit) {
  CanonicalUnit.gram => 'g',
  CanonicalUnit.milliliter => 'ml',
  CanonicalUnit.piece => 'piezas',
};

String _uiError(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) return '${error.message ?? error}';
  if (error is FormatException) return error.message;
  return error.toString();
}
