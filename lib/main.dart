import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Product Manager',
      home: HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({Key? key}) : super(key: key);

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _minPriceController = TextEditingController();
  final TextEditingController _maxPriceController = TextEditingController();

  final CollectionReference _products =
      FirebaseFirestore.instance.collection('products');

  /// Prefix search on [name] (lexicographic; matches how data is stored in Firestore).
  Stream<QuerySnapshot> _searchProducts(String query) {
    return _products
        .where('name', isGreaterThanOrEqualTo: query)
        .where('name', isLessThanOrEqualTo: '$query\uf8ff')
        .snapshots();
  }

  /// Inclusive price range. Requires both bounds (as in class examples).
  Stream<QuerySnapshot> _filterProductsByPrice(double minPrice, double maxPrice) {
    return _products
        .where('price', isGreaterThanOrEqualTo: minPrice)
        .where('price', isLessThanOrEqualTo: maxPrice)
        .snapshots();
  }

  double _docPrice(DocumentSnapshot doc) {
    final v = doc['price'];
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '') ?? 0;
  }

  /// Client-side filtering when the active stream is the full collection, or when
  /// only one of name/price was queried on the server.
  List<DocumentSnapshot> _filterDocs(
    List<DocumentSnapshot> docs, {
    required bool serverNamePrefixQuery,
    required bool serverPriceRangeQuery,
  }) {
    final q = _searchController.text.trim().toLowerCase();
    final minStr = _minPriceController.text.trim();
    final maxStr = _maxPriceController.text.trim();
    final minP = minStr.isEmpty ? null : double.tryParse(minStr);
    final maxP = maxStr.isEmpty ? null : double.tryParse(maxStr);

    return docs.where((doc) {
      if (!serverNamePrefixQuery && q.isNotEmpty) {
        final name = (doc['name'] ?? '').toString().toLowerCase();
        if (!name.contains(q)) return false;
      }

      if (!serverPriceRangeQuery) {
        final price = _docPrice(doc);
        if (minP != null && price < minP) return false;
        if (maxP != null && price > maxP) return false;
      }
      return true;
    }).toList();
  }

  /// Name prefix query: only when search is set and price fields are empty.
  bool get _useServerNamePrefixQuery {
    final trimmedSearch = _searchController.text.trim();
    final minStr = _minPriceController.text.trim();
    final maxStr = _maxPriceController.text.trim();
    return trimmedSearch.isNotEmpty && minStr.isEmpty && maxStr.isEmpty;
  }

  /// Price range query: only when both bounds are valid and search is empty.
  bool get _useServerPriceRangeQuery {
    final trimmedSearch = _searchController.text.trim();
    final minStr = _minPriceController.text.trim();
    final maxStr = _maxPriceController.text.trim();
    final minP = minStr.isEmpty ? null : double.tryParse(minStr);
    final maxP = maxStr.isEmpty ? null : double.tryParse(maxStr);
    return trimmedSearch.isEmpty && minP != null && maxP != null;
  }

  /// Uses server queries when possible; otherwise the full collection. Name prefix and
  /// price range cannot be combined in a single Firestore query.
  Stream<QuerySnapshot> _productsStream() {
    final trimmedSearch = _searchController.text.trim();
    final minStr = _minPriceController.text.trim();
    final maxStr = _maxPriceController.text.trim();
    final minP = minStr.isEmpty ? null : double.tryParse(minStr);
    final maxP = maxStr.isEmpty ? null : double.tryParse(maxStr);

    if (_useServerNamePrefixQuery) {
      return _searchProducts(trimmedSearch);
    }
    if (_useServerPriceRangeQuery) {
      return _filterProductsByPrice(minP!, maxP!);
    }
    return _products.snapshots();
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _minPriceController.clear();
      _maxPriceController.clear();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _searchController.dispose();
    _minPriceController.dispose();
    _maxPriceController.dispose();
    super.dispose();
  }

  Future<void> _createOrUpdate([DocumentSnapshot? documentSnapshot]) async {
    String action = 'create';
    if (documentSnapshot != null) {
      action = 'update';
      _nameController.text = documentSnapshot['name'];
      _priceController.text = documentSnapshot['price'].toString();
    }

    await showModalBottomSheet(
      isScrollControlled: true,
      context: context,
      builder: (BuildContext ctx) {
        return Padding(
          padding: EdgeInsets.only(
            top: 20, left: 20, right: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              TextField(
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                controller: _priceController,
                decoration: const InputDecoration(labelText: 'Price'),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                child: Text(action == 'create' ? 'Create' : 'Update'),
                onPressed: () async {
                  String name = _nameController.text;
                  double price = double.parse(_priceController.text);
                  if (name.isNotEmpty) {
                    if (action == 'create') {
                      await _products.add({"name": name, "price": price});
                    }
                    if (action == 'update') {
                      await _products.doc(documentSnapshot!.id).update({
                        "name": name, "price": price,
                      });
                    }
                    _nameController.text = '';
                    _priceController.text = '';
                    Navigator.of(context).pop();
                  }
                },
              )
            ],
          ),
        );
      },
    );
  }

  Future<void> _deleteProduct(String productId) async {
    await _products.doc(productId).delete();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('You have successfully deleted a product')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CRUD Operations')),
      body: StreamBuilder(
        stream: _productsStream(),
        builder: (context, AsyncSnapshot<QuerySnapshot> streamSnapshot) {
          if (!streamSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final filtered = _filterDocs(
            streamSnapshot.data!.docs,
            serverNamePrefixQuery: _useServerNamePrefixQuery,
            serverPriceRangeQuery: _useServerPriceRangeQuery,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'Search by name…',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minPriceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Min price',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _maxPriceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Max price',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _resetFilters,
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                        child: Text('No products match your filters'),
                      )
                    : ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final DocumentSnapshot documentSnapshot =
                              filtered[index];
                          return Card(
                            margin: const EdgeInsets.all(10),
                            child: ListTile(
                              title: Text(documentSnapshot['name']),
                              subtitle: Text(
                                documentSnapshot['price'].toString(),
                              ),
                              trailing: SizedBox(
                                width: 100,
                                child: Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit),
                                      onPressed: () =>
                                          _createOrUpdate(documentSnapshot),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete),
                                      onPressed: () => _deleteProduct(
                                        documentSnapshot.id,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _createOrUpdate(),
        child: const Icon(Icons.add),
      ),
    );
  }
}