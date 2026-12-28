import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/catalog/seed_catalog.dart';
import '../../domain/domain.dart';
import '../../domain/shopping.dart';

Future<SeedCatalog> loadCatalog() async => SeedCatalog.fromJsonStrings(
  ingredientsSource: await rootBundle.loadString(
    'assets/data/ingredients.json',
  ),
  recipesSource: await rootBundle.loadString('assets/data/recipes.json'),
);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.loader = loadCatalog});
  final Future<SeedCatalog> Function() loader;
  @override
  State<HomeScreen> createState() => _HomeState();
}

String? _exactCups(Decimal milliliters) {
  final text = milliliters.toString();
  final dot = text.indexOf('.');
  final fractionDigits = dot == -1 ? 0 : text.length - dot - 1;
  final digits = fractionDigits == 0 ? text : text.replaceFirst('.', '');
  final numerator = BigInt.parse(digits);
  final denominator = BigInt.from(240) * BigInt.from(10).pow(fractionDigits);
  if (numerator % denominator != BigInt.zero) return null;
  final cups = numerator ~/ denominator;
  return cups == BigInt.one ? '1 taza' : '$cups tazas';
}

class _HomeState extends State<HomeScreen> {
  late Future<SeedCatalog> data = widget.loader();
  final plan = <Recipe, int>{};
  final done = <String>{};
  int page = 0;
  String query = '';
  void change(Recipe recipe, int n) {
    setState(() {
      plan[recipe] = n;
      done.removeAll(recipe.ingredients.map((i) => i.ingredientId));
    });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Despensa Semanal'),
        centerTitle: false,
        actions: [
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
        onDestinationSelected: (v) => setState(() => page = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            label: 'Recetas',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: 'Compras',
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder(
          future: data,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: TextButton(
                  onPressed: () => setState(() => data = widget.loader()),
                  child: const Text('No se pudo abrir el catálogo. Reintentar'),
                ),
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final catalog = snapshot.requireData;
            final ingredients = {for (final i in catalog.ingredients) i.id: i};
            String label(String id, Decimal amount) {
              final unit = ingredients[id]!.canonicalUnit;
              final base =
                  '$amount ${unit == CanonicalUnit.piece ? (amount == Decimal.fromInt(1) ? "pieza" : "piezas") : unit.code}';
              if (id == 'lettuce' && unit == CanonicalUnit.milliliter) {
                final cups = _exactCups(amount);
                if (cups != null) {
                  return '$base = $cups de lechuga rebanada';
                }
              }
              return base;
            }

            final shopping = totals(plan);
            final ids = shopping.keys.toList()
              ..sort(
                (a, b) => ingredients[a]!.name.compareTo(ingredients[b]!.name),
              );
            final recipes = catalog.recipes
                .where(
                  (r) =>
                      r.name.toLowerCase().contains(query) ||
                      r.ingredients.any(
                        (i) => ingredients[i.ingredientId]!.name
                            .toLowerCase()
                            .contains(query),
                      ),
                )
                .toList();
            return ListView(
              key: PageStorageKey(page),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xff174d3c),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        page == 0 ? '¿Qué cocinamos?' : 'Lista de compras',
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        page == 0
                            ? 'Abre una receta y ajusta las raciones.'
                            : '${done.length} de ${ids.length} ingredientes marcados',
                        style: const TextStyle(color: Colors.white),
                      ),
                      if (page == 1) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Marca lo que ya compraste.',
                          style: TextStyle(color: Colors.white),
                        ),
                      ],
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Versión de prueba · La selección se pierde al cerrar la app.',
                  ),
                ),
                if (page == 0) ...[
                  TextFormField(
                    initialValue: query,
                    onChanged: (v) =>
                        setState(() => query = v.trim().toLowerCase()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar receta o ingrediente',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (recipes.isEmpty) const Text('No hay coincidencias.'),
                  for (final r in recipes)
                    Card(
                      key: ValueKey(r.id),
                      color: Colors.white,
                      elevation: 0,
                      child: ExpansionTile(
                        key: PageStorageKey('recipe_${r.id}'),
                        title: Text(
                          r.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          (plan[r] ?? 0) == 0
                              ? '${r.ingredients.length} ingredientes'
                              : 'En compras · ${plan[r]! * r.baseServings} raciones',
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          16,
                        ),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final i in r.ingredients)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      ingredients[i.ingredientId]!.name,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      label(
                                        i.ingredientId,
                                        i.quantity.amount *
                                            Decimal.fromInt(
                                              (plan[r] ?? 0) == 0
                                                  ? 1
                                                  : plan[r]!,
                                            ),
                                      ),
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Divider(),
                          Text(r.instructions),
                          const SizedBox(height: 12),
                          if ((plan[r] ?? 0) == 0)
                            FilledButton(
                              onPressed: () => change(r, 1),
                              child: Text(
                                'Añadir a compras · ${r.baseServings} ración',
                              ),
                            )
                          else
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Reducir raciones',
                                  onPressed: () => change(r, plan[r]! - 1),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                Expanded(
                                  child: Text(
                                    'Raciones: ${plan[r]! * r.baseServings}',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Aumentar raciones',
                                  onPressed: () => change(r, plan[r]! + 1),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                ] else ...[
                  if (ids.isEmpty)
                    const Text(
                      'Añade una receta para ver aquí los ingredientes.',
                    )
                  else
                    for (final id in ids)
                      CheckboxListTile(
                        value: done.contains(id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            done.add(id);
                          } else {
                            done.remove(id);
                          }
                        }),
                        title: Text(ingredients[id]!.name),
                        subtitle: Text(label(id, shopping[id]!)),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
