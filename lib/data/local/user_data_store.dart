import 'package:despensa_semanal/domain/domain.dart';
import 'package:despensa_semanal/domain/shopping.dart';

abstract interface class UserDataStore {
  Future<List<RecipePlanItem>> readPlan();
  Future<void> replacePlan(Iterable<RecipePlanItem> items);
  Future<List<InventoryMovement>> readMovements();
  Future<InventoryMovement> addMovement(InventoryMovement movement);
  Future<InventoryMovement?> registerPurchase({
    required String ingredientId,
    required Decimal requiredAmount,
  });
  Future<Set<String>> readShoppingMarks();
  Future<void> setShoppingMark(String ingredientId, {required bool marked});
  Future<List<IngredientPrice>> readPrices();
  Future<void> savePrice(IngredientPrice price);
  Future<void> deletePrice(String ingredientId);
  Future<List<PurchasePresentation>> readPurchasePresentations();
  Future<void> savePurchasePresentation(PurchasePresentation presentation);
  Future<Decimal?> readBudgetMxn();
  Future<void> saveBudgetMxn(Decimal? budgetMxn);
  Future<UserPreferences> readPreferences();
  Future<void> savePreferences(UserPreferences preferences);
  Future<List<RecipeVariant>> readVariants();
  Future<void> saveVariant(RecipeVariant variant);
  Future<void> deleteVariant(String variantId);
}

final class InMemoryUserDataStore implements UserDataStore {
  final List<RecipePlanItem> _plan = [];
  final List<InventoryMovement> _movements = [];
  final Set<String> _marks = {};
  final Map<String, IngredientPrice> _prices = {};
  final Map<String, PurchasePresentation> _presentations = {};
  final Map<String, RecipeVariant> _variants = {};
  Decimal? _budgetMxn;
  UserPreferences _preferences = UserPreferences();
  int _nextMovementId = 1;

  @override
  Future<List<RecipePlanItem>> readPlan() async => List.unmodifiable(_plan);

  @override
  Future<void> replacePlan(Iterable<RecipePlanItem> items) async {
    final seen = <String>{};
    for (final item in items) {
      if (!seen.add(item.recipeId)) {
        throw ArgumentError.value(item.recipeId, 'plan', 'duplicate recipe_id');
      }
    }
    _plan
      ..clear()
      ..addAll(items);
  }

  @override
  Future<List<InventoryMovement>> readMovements() async =>
      List.unmodifiable(_movements);

  @override
  Future<InventoryMovement> addMovement(InventoryMovement movement) async {
    final current = inventoryBalanceFor(movement.ingredientId, _movements);
    applyInventoryMovement(current, movement);
    final stored = movement.withId(movement.id ?? _nextMovementId++);
    _movements.add(stored);
    return stored;
  }

  @override
  Future<InventoryMovement?> registerPurchase({
    required String ingredientId,
    required Decimal requiredAmount,
  }) async {
    final available = inventoryBalanceFor(ingredientId, _movements);
    final net = netRequiredAmount(
      requiredAmount: requiredAmount,
      availableAmount: available,
    );
    if (net.isZero) {
      return null;
    }
    final purchaseQuantity = purchaseQuantityFor(
      netAmount: net,
      presentation: _presentations[ingredientId],
    );
    final stored = await addMovement(
      InventoryMovement(
        ingredientId: ingredientId,
        kind: InventoryMovementKind.entry,
        quantity: purchaseQuantity,
      ),
    );
    _marks.remove(ingredientId);
    return stored;
  }

  @override
  Future<Set<String>> readShoppingMarks() async => Set.unmodifiable(_marks);

  @override
  Future<void> setShoppingMark(
    String ingredientId, {
    required bool marked,
  }) async {
    if (marked) {
      _marks.add(ingredientId);
    } else {
      _marks.remove(ingredientId);
    }
  }

  @override
  Future<List<IngredientPrice>> readPrices() async {
    final prices = _prices.values.toList()
      ..sort((a, b) => a.ingredientId.compareTo(b.ingredientId));
    return List.unmodifiable(prices);
  }

  @override
  Future<void> savePrice(IngredientPrice price) async {
    _prices[price.ingredientId] = price;
  }

  @override
  Future<void> deletePrice(String ingredientId) async {
    _prices.remove(ingredientId);
  }

  @override
  Future<List<PurchasePresentation>> readPurchasePresentations() async {
    final presentations = _presentations.values.toList()
      ..sort((a, b) => a.ingredientId.compareTo(b.ingredientId));
    return List.unmodifiable(presentations);
  }

  @override
  Future<void> savePurchasePresentation(
    PurchasePresentation presentation,
  ) async {
    _presentations[presentation.ingredientId] = presentation;
  }

  @override
  Future<Decimal?> readBudgetMxn() async => _budgetMxn;

  @override
  Future<void> saveBudgetMxn(Decimal? budgetMxn) async {
    if (budgetMxn != null && budgetMxn.isNegative) {
      throw ArgumentError.value(
        budgetMxn.toString(),
        'budget_mxn',
        'must be >= 0',
      );
    }
    _budgetMxn = budgetMxn;
  }

  @override
  Future<UserPreferences> readPreferences() async => _preferences;

  @override
  Future<void> savePreferences(UserPreferences preferences) async {
    _preferences = preferences;
  }

  @override
  Future<List<RecipeVariant>> readVariants() async =>
      List.unmodifiable(_variants.values);

  @override
  Future<void> saveVariant(RecipeVariant variant) async {
    _variants[variant.id] = variant;
  }

  @override
  Future<void> deleteVariant(String variantId) async {
    _variants.remove(variantId);
  }
}
