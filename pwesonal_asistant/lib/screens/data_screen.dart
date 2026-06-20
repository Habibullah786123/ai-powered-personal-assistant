import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/local_db_service.dart';
import '../core/constants.dart';

class DataScreen extends StatefulWidget {
  const DataScreen({super.key});

  @override
  State<DataScreen> createState() => DataScreenState();
}

class DataScreenState extends State<DataScreen> {
  final LocalDbService _db = LocalDbService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _summaries = [];
  List<Map<String, dynamic>> _transactions = [];
  Map<String, double> _monthlyStats = {'spent': 0, 'earned': 0, 'profit': 0};

  String _searchQuery = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  // Filtered Getters
  List<Map<String, dynamic>> get _filteredSummaries {
    if (_searchQuery.isEmpty) return _summaries;
    return _summaries.where((s) {
      final name = (s['itemName'] as String).toLowerCase();
      return name.contains(_searchQuery.toLowerCase());
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredTransactions {
    if (_searchQuery.isEmpty) return _transactions;
    return _transactions.where((t) {
      final name = (t['itemName'] as String).toLowerCase();
      final action = (t['action'] as String).toLowerCase();
      final query = _searchQuery.toLowerCase();
      return name.contains(query) || action.contains(query);
    }).toList();
  }

  void refresh() {
    _loadData();
  }

  Future<void> _loadData() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;

    // 1. Get Monthly Stats
    final mStats = await _db.getMonthlyStats(userId);

    // 2. Get all unique items and their summaries
    final items = await _db.getUniqueItems(userId);
    final summaries = <Map<String, dynamic>>[];
    for (final item in items) {
      final summary = await _db.calculateItemSummary(userId, item);
      if ((summary['remaining'] as double) > 0 ||
          (summary['totalBought'] as double) > 0) {
        summaries.add(summary);
      }
    }

    // 3. Get recent transactions
    final transactions = await _db.getTransactions(userId);

    if (mounted) {
      setState(() {
        _monthlyStats = mStats;
        _summaries = summaries;
        // Take top 20 transactions
        _transactions = transactions.take(20).toList();
        _loading = false;
      });
    }
  }

  void _showAddTransactionDialog([Map<String, dynamic>? existing]) {
    final isEdit = existing != null;
    final itemCtrl = TextEditingController(text: existing?['itemName'] ?? '');
    final qtyCtrl = TextEditingController(
      text: existing?['quantity']?.toString() ?? '1',
    );
    final priceCtrl = TextEditingController(
      text: existing?['totalPrice']?.toString() ?? '0',
    );
    String action = existing?['action']?.toString().toLowerCase() ?? 'buy';

    showDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setDialogState) => AlertDialog(
                  title: Text(isEdit ? 'Edit Transaction' : 'Add Transaction'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Action toggle
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('BUY'),
                              selected: action == 'buy',
                              selectedColor: Colors.green.shade100,
                              onSelected:
                                  (s) => setDialogState(() => action = 'buy'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('SELL'),
                              selected: action == 'sell',
                              selectedColor: Colors.orange.shade100,
                              onSelected:
                                  (s) => setDialogState(() => action = 'sell'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: itemCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Item Name',
                        ),
                      ),
                      TextField(
                        controller: qtyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Quantity',
                        ),
                        keyboardType: TextInputType.number,
                      ),
                      TextField(
                        controller: priceCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Total Price (PKR)',
                        ),
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        final userId = FirebaseAuth.instance.currentUser?.uid;
                        if (userId == null) return;

                        if (isEdit) {
                          // Update existing transaction
                          await _db.updateTransaction(existing['id'], {
                            'itemName': itemCtrl.text,
                            'action': action,
                            'quantity': double.tryParse(qtyCtrl.text) ?? 1,
                            'totalPrice': double.tryParse(priceCtrl.text) ?? 0,
                          });
                        } else {
                          // Insert new transaction
                          await _db.insertTransaction({
                            'itemName': itemCtrl.text,
                            'action': action,
                            'quantity': double.tryParse(qtyCtrl.text) ?? 1,
                            'totalPrice': double.tryParse(priceCtrl.text) ?? 0,
                            'userId': userId,
                          });
                        }
                        Navigator.pop(ctx);
                        _loadData();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            action == 'buy' ? Colors.green : Colors.orange,
                      ),
                      child: Text(
                        isEdit
                            ? 'Save Changes'
                            : (action == 'buy'
                                ? 'Record Purchase'
                                : 'Record Sale'),
                      ),
                    ),
                  ],
                ),
          ),
    );
  }

  // Helper for Pie Chart Colors
  final List<Color> _chartColors = [
    Colors.blue,
    Colors.red,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.teal,
    Colors.pink,
    Colors.indigo,
  ];

  List<PieChartSectionData> _generatePieSections() {
    final spendingItems =
        _summaries.where((s) => (s['totalCost'] as double) > 0).toList();

    final totalSpending = spendingItems.fold<double>(
      0,
      (sum, item) => sum + (item['totalCost'] as double),
    );

    if (totalSpending == 0) return [];

    return List.generate(spendingItems.length, (i) {
      final item = spendingItems[i];
      final cost = item['totalCost'] as double;
      final percentage = (cost / totalSpending) * 100;
      final color = _chartColors[i % _chartColors.length];

      return PieChartSectionData(
        color: color,
        value: cost,
        title: '${percentage.toStringAsFixed(0)}%',
        radius: 50,
        titleStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      );
    });
  }

  List<Widget> _generateLegendItems() {
    final spendingItems =
        _summaries.where((s) => (s['totalCost'] as double) > 0).toList();

    return List.generate(spendingItems.length, (i) {
      final item = spendingItems[i];
      final color = _chartColors[i % _chartColors.length];

      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(item['itemName'] ?? 'Unknown'),
        ],
      );
    });
  }

  String _formatDate(String? isoDate) {
    if (isoDate == null) return '';
    try {
      final dt = DateTime.parse(isoDate);
      return '${dt.day}/${dt.month} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventory Ledger'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                children: [
                  // === SEARCH BAR ===
                  Container(
                    padding: const EdgeInsets.all(16),
                    color: Colors.white,
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Search items, buys, sells...',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon:
                            _searchQuery.isNotEmpty
                                ? IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                                : null,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        filled: true,
                        fillColor: Colors.grey.shade50,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                      ),
                      onChanged: (val) {
                        setState(() => _searchQuery = val);
                      },
                    ),
                  ),

                  // === CONTENT ===
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async => _loadData(),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        children: [
                          // Only show Monthly & Pie Charts if NOT searching
                          if (_searchQuery.isEmpty) ...[
                            // === MONTHLY SNAPSHOT ===
                            Card(
                              elevation: 2,
                              margin: const EdgeInsets.only(bottom: 20),
                              color: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Text(
                                      'This Month',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall?.copyWith(
                                        color: Colors.grey[600],
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceAround,
                                      children: [
                                        _buildStatItem(
                                          'Spent',
                                          _monthlyStats['spent']!,
                                          Colors.redAccent,
                                        ),
                                        _buildVertLine(),
                                        _buildStatItem(
                                          'Earned',
                                          _monthlyStats['earned']!,
                                          Colors.green,
                                        ),
                                        _buildVertLine(),
                                        _buildStatItem(
                                          'Net Flow',
                                          _monthlyStats['profit']!,
                                          Colors.blueGrey,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // === EXPENSE VISUALIZATION ===
                            if (_summaries.any(
                              (s) => (s['totalCost'] as double) > 0,
                            )) ...[
                              Text(
                                'Spending Analysis',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                height: 200,
                                child: PieChart(
                                  PieChartData(
                                    sectionsSpace: 0,
                                    centerSpaceRadius: 40,
                                    sections: _generatePieSections(),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              // Legend
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 16,
                                runSpacing: 8,
                                children: _generateLegendItems(),
                              ),
                              const Divider(height: 32),
                            ],
                          ],

                          // === SUMMARIES (Filtered) ===
                          if (_filteredSummaries.isNotEmpty) ...[
                            Text(
                              _searchQuery.isEmpty
                                  ? 'Current Stock'
                                  : 'Matching Items',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            ..._filteredSummaries.map(
                              (s) => Card(
                                color: Colors.blue.shade50,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.inventory_2,
                                    color: Colors.blue,
                                  ),
                                  title: Text(s['itemName'] ?? 'Unknown'),
                                  subtitle: Text(
                                    'Remaining: ${(s['remaining'] as double).toStringAsFixed(0)} • Avg Cost: ${(s['avgCostPerUnit'] as double).toStringAsFixed(1)}/unit',
                                  ),
                                  trailing: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        'Bought: ${(s['totalBought'] as double).toStringAsFixed(0)}',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      Text(
                                        'Sold: ${(s['totalSold'] as double).toStringAsFixed(0)}',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // === TRANSACTIONS (Filtered) ===
                          Text(
                            _searchQuery.isEmpty
                                ? 'Recent Transactions'
                                : 'Matching Transactions',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          if (_filteredTransactions.isEmpty)
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.all(32.0),
                                child: Text(
                                  'No matching transactions found.',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ),
                            )
                          else
                            ..._filteredTransactions.map((t) {
                              final isBuy =
                                  (t['action'] as String).toLowerCase() ==
                                  'buy';
                              return Card(
                                child: ListTile(
                                  onTap: () => _showAddTransactionDialog(t),
                                  leading: Icon(
                                    isBuy
                                        ? Icons.add_circle
                                        : Icons.remove_circle,
                                    color: isBuy ? Colors.green : Colors.orange,
                                  ),
                                  title: Text(
                                    '${t['itemName']} (${isBuy ? '+' : '-'}${t['quantity']})',
                                  ),
                                  subtitle: Text(
                                    '${isBuy ? 'Bought' : 'Sold'} for PKR ${t['totalPrice']} • ${_formatDate(t['createdAt'])}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.edit,
                                          color: AppColors.primary,
                                          size: 20,
                                        ),
                                        onPressed:
                                            () => _showAddTransactionDialog(t),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete,
                                          color: Colors.red,
                                          size: 20,
                                        ),
                                        onPressed: () async {
                                          await _db.deleteTransaction(t['id']);
                                          _loadData();
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddTransactionDialog,
        backgroundColor: AppColors.primary,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  // Helper for Stats
  Widget _buildStatItem(String label, double amount, Color color) {
    return Column(
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          amount.toStringAsFixed(0),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildVertLine() {
    return Container(height: 30, width: 1, color: Colors.grey.shade300);
  }
}
