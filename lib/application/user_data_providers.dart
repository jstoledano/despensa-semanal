import 'package:despensa_semanal/data/catalog/bundled_catalog.dart';
import 'package:despensa_semanal/data/catalog/seed_catalog.dart';
import 'package:despensa_semanal/data/local/user_data_store.dart';
import 'package:despensa_semanal/domain/domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final catalogLoaderProvider = Provider<Future<SeedCatalog> Function()>(
  (ref) => loadCatalog,
);

final catalogProvider = FutureProvider<SeedCatalog>((ref) async {
  final loader = ref.watch(catalogLoaderProvider);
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
  }) : planBatches = Map.unmodifiable(planBatches),
       movements = List.unmodifiable(movements),
       prices = Map.unmodifiable({
         for (final price in prices) price.ingredientId: price,
       }),
       markedIngredients = Set.unmodifiable(markedIngredients);

  final Map<String, int> planBatches;
  final List<InventoryMovement> movements;
  final Map<String, IngredientPrice> prices;
  final Set<String> markedIngredients;
  final Decimal? budgetMxn;

  UserDataSnapshot copyWith({
    Map<String, int>? planBatches,
    Iterable<InventoryMovement>? movements,
    Map<String, IngredientPrice>? prices,
    Set<String>? markedIngredients,
    Decimal? budgetMxn,
    bool clearBudget = false,
  }) {
    return UserDataSnapshot(
      planBatches: planBatches ?? this.planBatches,
      movements: movements ?? this.movements,
      prices: (prices ?? this.prices).values,
      markedIngredients: markedIngredients ?? this.markedIngredients,
      budgetMxn: clearBudget ? null : budgetMxn ?? this.budgetMxn,
    );
  }
}

final class UserDataNotifier extends AsyncNotifier<UserDataSnapshot> {
  @override
  Future<UserDataSnapshot> build() async {
    final store = ref.watch(userDataStoreProvider);
    final plan = await store.readPlan();
    final movements = await store.readMovements();
    final prices = await store.readPrices();
    final marks = await store.readShoppingMarks();
    final budget = await store.readBudgetMxn();
    return UserDataSnapshot(
      planBatches: {for (final item in plan) item.recipeId: item.batches},
      movements: movements,
      prices: prices,
      markedIngredients: marks,
      budgetMxn: budget,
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

  Future<void> saveBudgetMxn(Decimal? budgetMxn) async {
    final current = state.requireValue;
    await ref.read(userDataStoreProvider).saveBudgetMxn(budgetMxn);
    state = AsyncData(
      current.copyWith(budgetMxn: budgetMxn, clearBudget: budgetMxn == null),
    );
  }
}
