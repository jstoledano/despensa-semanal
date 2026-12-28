import 'package:despensa_semanal/application/user_data_providers.dart';
import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';
import 'package:despensa_semanal/presentation/formatting.dart';
import 'package:despensa_semanal/presentation/home/kitchen_section.dart';
import 'package:despensa_semanal/presentation/home/settings_section.dart';
import 'package:despensa_semanal/presentation/home/shopping_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

export '../../data/catalog/bundled_catalog.dart' show loadCatalog;

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    this.loader = loadCatalog,
    this.store,
    this.preparationStore,
  });

  final Future<SeedCatalog> Function() loader;
  final UserDataStore? store;
  final PreparationStore? preparationStore;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        catalogLoaderProvider.overrideWithValue(loader),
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
  int page = 0;
  String query = '';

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
      final recipesById = {
        for (final recipe in catalog.recipes) recipe.id: recipe,
      };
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
      );
      final summary = summarizeShopping(lines, budgetMxn: data.budgetMxn);
      final markedCount = lines
          .where((line) => data.markedIngredients.contains(line.ingredientId))
          .length;
      if (page == 1) {
        shoppingProgress = '$markedCount de ${lines.length}';
      }
      final recipes = catalog.recipes
          .where(
            (recipe) =>
                recipe.name.toLowerCase().contains(query) ||
                recipe.ingredients.any(
                  (item) => ingredients[item.ingredientId]!.name
                      .toLowerCase()
                      .contains(query),
                ),
          )
          .toList();
      final headerTitle = switch (page) {
        0 => '¿Qué cocinamos?',
        1 => 'Lista de compras',
        2 => 'Mi cocina',
        _ => 'Ajustes',
      };
      final headerSubtitle = switch (page) {
        0 => 'Abre una receta y ajusta las raciones.',
        1 => 'Lo que falta comprar según tu plan.',
        2 => 'Lotes preparados, porciones, calendario e inventario.',
        _ => 'Presupuesto, marcas y precios MXN.',
      };
      final header = Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xff174d3c),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headerTitle,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(headerSubtitle, style: const TextStyle(color: Colors.white)),
              if (page == 1) ...[
                const SizedBox(height: 4),
                const Text(
                  'Marca lo que ya compraste.',
                  style: TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Registrar compra lo suma a tu inventario sin duplicarlo.',
                  style: TextStyle(color: Colors.white),
                ),
              ],
            ],
          ),
        ),
      );
      content = ListView(
        key: PageStorageKey(page),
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
          if (page == 0) ...[
            TextFormField(
              initialValue: query,
              onChanged: (value) =>
                  setState(() => query = value.trim().toLowerCase()),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar receta o ingrediente',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (recipes.isEmpty) const Text('No hay coincidencias.'),
            for (final recipe in recipes)
              _RecipeCard(
                recipe: recipe,
                batches: data.planBatches[recipe.id] ?? 0,
                ingredients: ingredients,
                onChanged: (value) {
                  ref
                      .read(userDataProvider.notifier)
                      .setPlanBatches(recipe.id, value);
                },
              ),
          ] else if (page == 1) ...[
            ShoppingSection(
              ingredients: ingredients,
              lines: lines,
              summary: summary,
              markedIngredients: data.markedIngredients,
            ),
          ] else if (page == 2) ...[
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
        selectedIndex: page,
        onDestinationSelected: (value) => setState(() => page = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'Recetas',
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

final class _RecipeCard extends StatelessWidget {
  const _RecipeCard({
    required this.recipe,
    required this.batches,
    required this.ingredients,
    required this.onChanged,
  });

  final Recipe recipe;
  final int batches;
  final Map<String, Ingredient> ingredients;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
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
          batches == 0
              ? '${recipe.ingredients.length} ingredientes'
              : 'En compras · ${batches * recipe.baseServings} raciones',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          if (batches == 0)
            FilledButton(
              onPressed: () => onChanged(1),
              child: Text('Añadir a compras · ${recipe.baseServings} ración'),
            )
          else
            Row(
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
        ],
      ),
    );
  }
}
