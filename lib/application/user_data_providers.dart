import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/preparation_store.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final catalogLoaderProvider = Provider<Future<SeedCatalog> Function()>(
  (ref) => loadCatalog,
);

final documentaryLoaderProvider =
    Provider<Future<DocumentaryCatalog> Function()?>((ref) => null);

final catalogProvider = FutureProvider<SeedCatalog>((ref) async {
  final loader = ref.watch(catalogLoaderProvider);
  return loader();
});

final documentaryCatalogProvider = FutureProvider<DocumentaryCatalog>((
  ref,
) async {
  final loader = ref.watch(documentaryLoaderProvider);
  if (loader == null) {
    throw StateError('Cartera no disponible.');
  }
  await ref.watch(catalogProvider.future);
  return loader();
});

final userDataStoreProvider = Provider<UserDataStore>(
  (ref) => InMemoryUserDataStore(),
);

final userDataProvider =
    AsyncNotifierProvider<UserDataNotifier, UserDataSnapshot>(
      UserDataNotifier.new,
    );

final class UserDataSnapshot {
  UserDataSnapshot({
    required Map<String, int> planBatches,
    required Iterable<InventoryMovement> movements,
    required Iterable<IngredientPrice> prices,
    required Set<String> markedIngredients,
    required this.budgetMxn,
    required Iterable<RecipeVariant> variants,
    Iterable<PurchasePresentation> presentations = const [],
    UserPreferences? preferences,
  }) : planBatches = Map.unmodifiable(planBatches),
       movements = List.unmodifiable(movements),
       prices = Map.unmodifiable({
         for (final price in prices) price.ingredientId: price,
       }),
       markedIngredients = Set.unmodifiable(markedIngredients),
       variants = List.unmodifiable(variants),
       presentations = Map.unmodifiable({
         for (final presentation in presentations)
           presentation.ingredientId: presentation,
       }),
       preferences = preferences ?? UserPreferences();

  final Map<String, int> planBatches;
  final List<InventoryMovement> movements;
  final Map<String, IngredientPrice> prices;
  final Set<String> markedIngredients;
  final Decimal? budgetMxn;
  final List<RecipeVariant> variants;
  final Map<String, PurchasePresentation> presentations;
  final UserPreferences preferences;

  UserDataSnapshot copyWith({
    Map<String, int>? planBatches,
    Iterable<InventoryMovement>? movements,
    Map<String, IngredientPrice>? prices,
    Set<String>? markedIngredients,
    Decimal? budgetMxn,
    bool clearBudget = false,
    Iterable<RecipeVariant>? variants,
    Iterable<PurchasePresentation>? presentations,
    UserPreferences? preferences,
  }) {
    return UserDataSnapshot(
      planBatches: planBatches ?? this.planBatches,
      movements: movements ?? this.movements,
      prices: (prices ?? this.prices).values,
      markedIngredients: markedIngredients ?? this.markedIngredients,
      budgetMxn: clearBudget ? null : budgetMxn ?? this.budgetMxn,
      variants: variants ?? this.variants,
      presentations: presentations ?? this.presentations.values,
      preferences: preferences ?? this.preferences,
    );
  }
}

final class UserDataNotifier extends AsyncNotifier<UserDataSnapshot> {
  @override
  Future<UserDataSnapshot> build() {
    return _load(ref.watch(userDataStoreProvider));
  }

  Future<void> reload() async {
    state = AsyncData(await _load(ref.read(userDataStoreProvider)));
  }

  Future<UserDataSnapshot> _load(UserDataStore store) async {
    final plan = await store.readPlan();
    final movements = await store.readMovements();
    final prices = await store.readPrices();
    final marks = await store.readShoppingMarks();
    final budget = await store.readBudgetMxn();
    final variants = await store.readVariants();
    final presentations = await store.readPurchasePresentations();
    final preferences = await store.readPreferences();
    return UserDataSnapshot(
      planBatches: {for (final item in plan) item.recipeId: item.batches},
      movements: movements,
      prices: prices,
      markedIngredients: marks,
      budgetMxn: budget,
      variants: variants,
      presentations: presentations,
      preferences: preferences,
    );
  }

  Future<void> setPlanBatches(String recipeId, int batches) async {
    if (batches < 0) {
      throw ArgumentError.value(batches, 'batches', 'must be >= 0');
    }
    final current = state.requireValue;
    final next = Map<String, int>.from(current.planBatches);
    if (batches == 0) {
      next.remove(recipeId);
    } else {
      final item = RecipePlanItem(recipeId: recipeId, batches: batches);
      next[item.recipeId] = item.batches;
    }
    final items = [
      for (final entry in next.entries)
        RecipePlanItem(recipeId: entry.key, batches: entry.value),
    ];
    await ref.read(userDataStoreProvider).replacePlan(items);
    state = AsyncData(current.copyWith(planBatches: next));
  }

  Future<void> replacePlan(Map<String, int> planBatches) async {
    final next = <String, int>{};
    for (final entry in planBatches.entries) {
      final item = RecipePlanItem(recipeId: entry.key, batches: entry.value);
      next[item.recipeId] = item.batches;
    }
    final sortedIds = next.keys.toList()..sort();
    final items = [
      for (final id in sortedIds)
        RecipePlanItem(recipeId: id, batches: next[id]!),
    ];
    await ref.read(userDataStoreProvider).replacePlan(items);
    final current = state.requireValue;
    state = AsyncData(current.copyWith(planBatches: next));
  }

  Future<void> savePreferences(UserPreferences preferences) async {
    await ref.read(userDataStoreProvider).savePreferences(preferences);
    final current = state.requireValue;
    state = AsyncData(current.copyWith(preferences: preferences));
  }

  Future<InventoryMovement> addMovement(InventoryMovement movement) async {
    final current = state.requireValue;
    final stored = await ref.read(userDataStoreProvider).addMovement(movement);
    state = AsyncData(
      current.copyWith(movements: [...current.movements, stored]),
    );
    return stored;
  }

  Future<InventoryMovement?> registerPurchase({
    required String ingredientId,
    required Decimal requiredAmount,
  }) async {
    final stored = await ref
        .read(userDataStoreProvider)
        .registerPurchase(
          ingredientId: ingredientId,
          requiredAmount: requiredAmount,
        );
    if (stored == null) {
      return null;
    }
    final current = state.requireValue;
    state = AsyncData(
      current.copyWith(
        movements: [...current.movements, stored],
        markedIngredients: Set<String>.from(current.markedIngredients)
          ..remove(ingredientId),
      ),
    );
    return stored;
  }

  Future<void> setShoppingMark(String ingredientId, bool marked) async {
    final current = state.requireValue;
    await ref
        .read(userDataStoreProvider)
        .setShoppingMark(ingredientId, marked: marked);
    final nextMarks = Set<String>.from(current.markedIngredients);
    if (marked) {
      nextMarks.add(ingredientId);
    } else {
      nextMarks.remove(ingredientId);
    }
    state = AsyncData(current.copyWith(markedIngredients: nextMarks));
  }

  Future<void> savePrice(IngredientPrice price) async {
    final current = state.requireValue;
    await ref.read(userDataStoreProvider).savePrice(price);
    final nextPrices = Map<String, IngredientPrice>.from(current.prices)
      ..[price.ingredientId] = price;
    state = AsyncData(current.copyWith(prices: nextPrices));
  }

  Future<void> deletePrice(String ingredientId) async {
    final current = state.requireValue;
    await ref.read(userDataStoreProvider).deletePrice(ingredientId);
    final nextPrices = Map<String, IngredientPrice>.from(current.prices)
      ..remove(ingredientId);
    state = AsyncData(current.copyWith(prices: nextPrices));
  }

  Future<void> savePurchasePresentation(
    PurchasePresentation presentation,
  ) async {
    final current = state.requireValue;
    await ref
        .read(userDataStoreProvider)
        .savePurchasePresentation(presentation);
    final nextPresentations = Map<String, PurchasePresentation>.from(
      current.presentations,
    )..[presentation.ingredientId] = presentation;
    state = AsyncData(
      current.copyWith(presentations: nextPresentations.values),
    );
  }

  Future<void> saveBudgetMxn(Decimal? budgetMxn) async {
    final current = state.requireValue;
    await ref.read(userDataStoreProvider).saveBudgetMxn(budgetMxn);
    state = AsyncData(
      current.copyWith(budgetMxn: budgetMxn, clearBudget: budgetMxn == null),
    );
  }

  Future<RecipeVariant> createVariant({
    required String baseRecipeId,
    required String name,
    required Iterable<RecipeReplacement> replacements,
  }) async {
    final current = state.requireValue;
    final variant = RecipeVariant(
      id: _nextVariantId(baseRecipeId, current.variants),
      baseRecipeId: baseRecipeId,
      name: name.trim(),
      replacements: replacements,
    );
    await ref.read(userDataStoreProvider).saveVariant(variant);
    state = AsyncData(
      current.copyWith(variants: [...current.variants, variant]),
    );
    return variant;
  }

  Future<void> deleteVariant(String variantId) async {
    final current = state.requireValue;
    final store = ref.read(userDataStoreProvider);
    await store.deleteVariant(variantId);
    final nextPlan = Map<String, int>.from(current.planBatches)
      ..remove(variantId);
    if (current.planBatches.containsKey(variantId)) {
      await store.replacePlan([
        for (final entry in nextPlan.entries)
          RecipePlanItem(recipeId: entry.key, batches: entry.value),
      ]);
    }
    state = AsyncData(
      current.copyWith(
        variants: [
          for (final variant in current.variants)
            if (variant.id != variantId) variant,
        ],
        planBatches: nextPlan,
      ),
    );
  }
}

String _nextVariantId(String baseRecipeId, Iterable<RecipeVariant> variants) {
  final prefix = 'variant_${baseRecipeId}_';
  var maxSuffix = 0;
  for (final variant in variants) {
    if (!variant.id.startsWith(prefix)) {
      continue;
    }
    final suffix = variant.id.substring(prefix.length);
    final value = int.tryParse(suffix);
    if (value != null && value > maxSuffix) {
      maxSuffix = value;
    }
  }
  return '$prefix${maxSuffix + 1}';
}

final preparationStoreProvider = Provider<PreparationStore>((ref) {
  return InMemoryPreparationStore(ref.watch(userDataStoreProvider));
});

final preparationProvider =
    AsyncNotifierProvider<PreparationNotifier, PreparationSnapshot>(
      PreparationNotifier.new,
    );

final class PreparationNotifier extends AsyncNotifier<PreparationSnapshot> {
  @override
  Future<PreparationSnapshot> build() {
    return _load(ref.watch(preparationStoreProvider));
  }

  Future<void> reload() async {
    state = AsyncData(await _load(ref.read(preparationStoreProvider)));
  }

  Future<PreparationSnapshot> _load(PreparationStore store) {
    return store.readPreparation();
  }

  Future<PreparedBatch> cookFromPlan({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
  }) async {
    final batch = await ref
        .read(preparationStoreProvider)
        .cookFromPlan(
          recipe: recipe,
          batches: batches,
          cookedAt: cookedAt,
          location: location,
        );
    await reload();
    await ref.read(userDataProvider.notifier).reload();
    return batch;
  }

  Future<PreparedBatch> reuseIntoNewBatch({
    required Recipe recipe,
    required int batches,
    required DateTime cookedAt,
    required BatchLocation location,
    required int sourceBatchId,
    required Decimal sourcePortions,
  }) async {
    final batch = await ref
        .read(preparationStoreProvider)
        .reuseIntoNewBatch(
          recipe: recipe,
          batches: batches,
          cookedAt: cookedAt,
          location: location,
          sourceBatchId: sourceBatchId,
          sourcePortions: sourcePortions,
        );
    await reload();
    await ref.read(userDataProvider.notifier).reload();
    return batch;
  }

  Future<MealAssignment> assignPortions({
    required int batchId,
    required DateTime date,
    String? mealLabel,
    required Decimal portions,
    int? diners,
  }) async {
    final assignment = await ref
        .read(preparationStoreProvider)
        .assignPortions(
          batchId: batchId,
          date: date,
          mealLabel: mealLabel,
          portions: portions,
          diners: diners,
        );
    await reload();
    return assignment;
  }

  Future<MealAssignment> updateAssignment({
    required int assignmentId,
    required DateTime date,
    String? mealLabel,
  }) async {
    final assignment = await ref
        .read(preparationStoreProvider)
        .updateAssignment(
          assignmentId: assignmentId,
          date: date,
          mealLabel: mealLabel,
        );
    await reload();
    return assignment;
  }

  Future<MealAssignment> consumeAssignment({
    required int assignmentId,
    required DateTime date,
  }) async {
    final assignment = await ref
        .read(preparationStoreProvider)
        .consumeAssignment(assignmentId: assignmentId, date: date);
    await reload();
    return assignment;
  }

  Future<MealAssignment> cancelAssignment(int assignmentId) async {
    final assignment = await ref
        .read(preparationStoreProvider)
        .cancelAssignment(assignmentId);
    await reload();
    return assignment;
  }

  Future<BatchMovement> consumePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) async {
    final movement = await ref
        .read(preparationStoreProvider)
        .consumePortions(batchId: batchId, portions: portions, date: date);
    await reload();
    return movement;
  }

  Future<BatchMovement> wastePortions({
    required int batchId,
    required Decimal portions,
    required DateTime date,
  }) async {
    final movement = await ref
        .read(preparationStoreProvider)
        .wastePortions(batchId: batchId, portions: portions, date: date);
    await reload();
    return movement;
  }

  Future<BatchMovement> transferBatch({
    required int batchId,
    required BatchLocation toLocation,
    required DateTime date,
  }) async {
    final movement = await ref
        .read(preparationStoreProvider)
        .transferBatch(batchId: batchId, toLocation: toLocation, date: date);
    await reload();
    return movement;
  }
}
