import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AdminUserSearchScreen extends StatefulWidget {
  const AdminUserSearchScreen({super.key});

  @override
  State<AdminUserSearchScreen> createState() => _AdminUserSearchScreenState();
}

class _AdminUserSearchScreenState extends State<AdminUserSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  static const Color adminColor = Color(0xFF6366F1); // Indigo Admin Theme

  bool _isLoading = false;
  Map<String, dynamic>? _userData;
  List<Map<String, dynamic>> _userTransactions = [];
  String _errorMessage = '';

  Future<void> _searchUser() async {
    String searchId = _searchController.text.trim();
    if (searchId.isEmpty) return;

    setState(() {
      _isLoading = true;
      _errorMessage = '';
      _userData = null;
      _userTransactions = [];
    });

    try {
      // 1. Fetch User Details from the 'users' collection
      DocumentSnapshot userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(searchId)
          .get();

      if (!userDoc.exists) {
        setState(() {
          _errorMessage = "No user found with ID: $searchId";
          _isLoading = false;
        });
        return;
      }

      Map<String, dynamic> userData = userDoc.data() as Map<String, dynamic>;
      String role = userData['role'] ?? 'student';

      // 2. Fetch Transaction History based on Role
      QuerySnapshot txnSnapshot;
      if (role == 'student') {
        txnSnapshot = await FirebaseFirestore.instance
            .collection('s_transactions')
            .where('s_id', isEqualTo: searchId)
            .get();
      } else {
        txnSnapshot = await FirebaseFirestore.instance
            .collection('v_transactions')
            .where('v_id', isEqualTo: searchId)
            .get();
      }

      // Map and sort transactions by timestamp (Newest first)
      List<Map<String, dynamic>> txns = txnSnapshot.docs
          .map((doc) => doc.data() as Map<String, dynamic>)
          .toList();

      txns.sort((a, b) {
        String timeA = a['timestamp'] ?? '';
        String timeB = b['timestamp'] ?? '';
        return timeB.compareTo(timeA); // Descending order
      });

      setState(() {
        _userData = userData;
        _userData!['id'] = searchId; // Append ID for display
        _userTransactions = txns;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = "Cloud Error: $e";
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          "User Database Search",
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: adminColor,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // --- SEARCH BAR ---
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        labelText: "Enter Student or Vendor ID",
                        hintText: "e.g., 22CO55 or VD001",
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onSubmitted: (_) => _searchUser(),
                    ),
                  ),
                  const SizedBox(width: 16),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: adminColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 20,
                        horizontal: 24,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _searchUser,
                    child: const Text("Search"),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // --- ERROR MESSAGE ---
              if (_errorMessage.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorMessage,
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

              // --- LOADING INDICATOR ---
              if (_isLoading)
                const Center(
                  child: CircularProgressIndicator(color: adminColor),
                ),

              // --- USER PROFILE CARD ---
              if (_userData != null && !_isLoading) ...[
                Card(
                  elevation: 4,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _userData!['user_n'] ?? 'Unknown User',
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Chip(
                              label: Text(
                                (_userData!['role'] ?? 'Unknown')
                                    .toString()
                                    .toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              backgroundColor: _userData!['role'] == 'student'
                                  ? Colors.blue
                                  : Colors.green,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          "System ID: ${_userData!['id']}",
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 16,
                          ),
                        ),
                        const Divider(height: 32),
                        const Text(
                          "Current Cloud Balance",
                          style: TextStyle(color: Colors.grey),
                        ),
                        Text(
                          "₹${_userData!['bal'] ?? 0.0}",
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: adminColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),
                const Text(
                  "Transaction History",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),

                // --- TRANSACTION LIST ---
                Expanded(
                  child: _userTransactions.isEmpty
                      ? const Center(
                          child: Text("No transactions found for this user."),
                        )
                      : ListView.builder(
                          itemCount: _userTransactions.length,
                          itemBuilder: (context, index) {
                            final txn = _userTransactions[index];
                            DateTime date =
                                DateTime.tryParse(txn['timestamp'] ?? '') ??
                                DateTime.now();
                            bool isDeduction =
                                (txn['amt'] as num).toDouble() < 0;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isDeduction
                                      ? Colors.red.withOpacity(0.1)
                                      : Colors.green.withOpacity(0.1),
                                  child: Icon(
                                    isDeduction
                                        ? Icons.arrow_upward
                                        : Icons.arrow_downward,
                                    color: isDeduction
                                        ? Colors.red
                                        : Colors.green,
                                  ),
                                ),
                                title: Text(txn['tran_id'] ?? 'Unknown TXN'),
                                subtitle: Text(
                                  "${date.day}/${date.month}/${date.year} at ${date.hour}:${date.minute.toString().padLeft(2, '0')}",
                                ),
                                trailing: Text(
                                  "${isDeduction ? '' : '+'}₹${txn['amt']}",
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: isDeduction
                                        ? Colors.red
                                        : Colors.green,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
