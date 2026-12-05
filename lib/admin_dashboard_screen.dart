import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'role_selection_screen.dart';
import 'admin_user_search_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  static const Color adminColor = Color(0xFF8B5CF6);
  static const Color errorRed = Color(0xFFC0152F);
  static const Color vendorColor = Color(0xFF10B981);

  int? totalStudents;
  int? totalVendors;

  @override
  void initState() {
    super.initState();
    _fetchUserCounts();
  }

  Future<void> _fetchUserCounts() async {
    try {
      var studentQuery = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'student')
          .count()
          .get();
      var vendorQuery = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'vendor')
          .count()
          .get();

      if (mounted) {
        setState(() {
          totalStudents = studentQuery.count ?? 0;
          totalVendors = vendorQuery.count ?? 0;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          totalStudents = 0;
          totalVendors = 0;
        });
      }
    }
  }

  void _showUserListDialog(String role, String title, Color color) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            title,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 400,
            child: FutureBuilder<QuerySnapshot>(
              future: FirebaseFirestore.instance
                  .collection('users')
                  .where('role', isEqualTo: role)
                  .get(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(child: CircularProgressIndicator(color: color));
                }
                if (snapshot.hasError) {
                  return const Center(child: Text("Error loading data."));
                }
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(child: Text("No users found."));
                }

                var docs = snapshot.data!.docs;
                return ListView.builder(
                  shrinkWrap: true,
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    var data = docs[index].data() as Map<String, dynamic>;
                    String name = data['user_n'] ?? 'Unknown';
                    String id = data['user_id'] ?? docs[index].id;

                    return Card(
                      elevation: 0,
                      color: color.withOpacity(0.05),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: color.withOpacity(0.2),
                          child: Icon(
                            role == 'student' ? Icons.school : Icons.store,
                            color: color,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          name,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text('ID: $id'),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close', style: TextStyle(color: Colors.grey)),
            ),
          ],
        );
      },
    );
  }

  // ============================================================================
  // --- ENTERPRISE VENDOR RECONCILIATION WORKFLOW ---
  // ============================================================================

  // STEP 1: Show List of Vendors with Pending Claims
  Future<void> _showVendorReconciliationList() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          const Center(child: CircularProgressIndicator(color: vendorColor)),
    );

    try {
      var vendorTxns = await FirebaseFirestore.instance
          .collection('v_transactions')
          .where('is_settled', isEqualTo: 0)
          .get();

      if (!context.mounted) return;
      Navigator.pop(context); // Close loading

      if (vendorTxns.docs.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("No pending claims to verify!"),
            backgroundColor: Colors.green,
          ),
        );
        return;
      }

      // Group transactions by Vendor ID
      Map<String, List<QueryDocumentSnapshot>> pendingByVendor = {};
      for (var doc in vendorTxns.docs) {
        String vid = doc['v_id'] ?? 'Unknown';
        if (!pendingByVendor.containsKey(vid)) pendingByVendor[vid] = [];
        pendingByVendor[vid]!.add(doc);
      }

      showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text(
              'Select Vendor to Verify',
              style: TextStyle(color: vendorColor, fontWeight: FontWeight.bold),
            ),
            content: SizedBox(
              width: double.maxFinite,
              height: 300,
              child: ListView.builder(
                itemCount: pendingByVendor.keys.length,
                itemBuilder: (context, index) {
                  String vid = pendingByVendor.keys.elementAt(index);
                  int txnAmt = pendingByVendor[vid]!.length;

                  return Card(
                    color: vendorColor.withOpacity(0.1),
                    elevation: 0,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      leading: const Icon(Icons.store, color: vendorColor),
                      title: Text(
                        vid,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text('$txnAmt Pending Transactions'),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.pop(context); // Close list
                        _previewVendorClaim(
                          vid,
                          pendingByVendor[vid]!,
                        ); // Move to preview
                      },
                    ),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Error fetching claims."),
          backgroundColor: errorRed,
        ),
      );
    }
  }

  // STEP 2: Preview Specific Vendor Claims
  Future<void> _previewVendorClaim(
    String vendorId,
    List<QueryDocumentSnapshot> pendingTxns,
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          const Center(child: CircularProgressIndicator(color: vendorColor)),
    );

    try {
      var studentTxns = await FirebaseFirestore.instance
          .collection('s_transactions')
          .get();

      double totalCollected = 0.0;
      double matchedAmount = 0.0;
      double forcedAmount = 0.0;

      // Store processed data to pass to the next step
      List<Map<String, dynamic>> reportData = [];

      for (var vTxn in pendingTxns) {
        double amt = (vTxn['amt'] as num).toDouble();
        totalCollected += amt;
        bool matchFound = false;

        for (var sTxn in studentTxns.docs) {
          int matchScore = 0;
          if (vTxn['hash'] == sTxn['hash']) matchScore += 50;
          if (vTxn['tran_id'] == sTxn['tran_id']) matchScore += 30;
          if (vTxn['amt'] == sTxn['amt'].abs()) matchScore += 20;

          if (matchScore >= 50) {
            matchFound = true;
            break;
          }
        }

        if (matchFound) {
          matchedAmount += amt;
          reportData.add({
            'txn': vTxn,
            'status': 'MATCHED',
            'amt': amt,
            's_id': vTxn['s_id'],
          });
        } else {
          forcedAmount += amt;
          reportData.add({
            'txn': vTxn,
            'status': 'FORCED RECOVERY',
            'amt': amt,
            's_id': vTxn['s_id'],
          });
        }
      }

      if (!context.mounted) return;
      Navigator.pop(context); // Close loading

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Verify: $vendorId',
            style: const TextStyle(
              color: vendorColor,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Review the calculated settlement below before confirming.",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Text(
                "Total Pending: ₹$totalCollected",
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Divider(),
              Text(
                "Perfect Matches: ₹$matchedAmount",
                style: const TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                "Forced Deductions: ₹$forcedAmount",
                style: const TextStyle(
                  color: Colors.orange,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                "Clicking Settle will update this vendor's pending balance to ₹0.",
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: vendorColor,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(context);
                _executeVendorSettlement(
                  vendorId,
                  reportData,
                  totalCollected,
                ); // Move to execution
              },
              child: const Text('Settle & Pay Vendor'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Error calculating claim."),
          backgroundColor: errorRed,
        ),
      );
    }
  }

  // STEP 3: Execute Settlement and Offer Excel Export
  Future<void> _executeVendorSettlement(
    String vendorId,
    List<Map<String, dynamic>> reportData,
    double totalSettled,
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          const Center(child: CircularProgressIndicator(color: vendorColor)),
    );

    try {
      for (var item in reportData) {
        var vTxn = item['txn'] as QueryDocumentSnapshot;
        double amt = item['amt'];
        String status = item['status'];
        String studentId = item['s_id'];
        String txnId = vTxn['tran_id'];

        if (status == 'FORCED RECOVERY') {
          // Force deduct from student
          DocumentReference studentRef = FirebaseFirestore.instance
              .collection('users')
              .doc(studentId);
          await studentRef.update({'bal': FieldValue.increment(-amt)});

          // Create the missing student transaction log
          await FirebaseFirestore.instance
              .collection('s_transactions')
              .doc(txnId)
              .set({
                's_id': studentId,
                'v_id': vendorId,
                'tran_id': txnId,
                'amt': -amt,
                'hash': vTxn['hash'],
                'type': 'FORCED RECOVERY',
                'timestamp': vTxn['timestamp'],
                'is_synced': 1,
              });
        }

        // Mark vendor transaction as settled
        await vTxn.reference.update({'is_settled': 1});
      }

      if (!context.mounted) return;
      Navigator.pop(context); // Close loading

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Settlement Successful!',
            style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
          ),
          content: Text(
            "Vendor $vendorId's balance has been successfully updated to ₹0.\n\nTotal Paid: ₹$totalSettled",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.file_download),
              label: const Text('Export Excel Report'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(context);
                _exportSpecificVendorReport(
                  vendorId,
                  reportData,
                  totalSettled,
                ); // Export to CSV
              },
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Database Error during settlement."),
          backgroundColor: errorRed,
        ),
      );
    }
  }

  // STEP 4: Generate Excel (CSV) and Share
  Future<void> _exportSpecificVendorReport(
    String vendorId,
    List<Map<String, dynamic>> reportData,
    double totalSettled,
  ) async {
    try {
      List<List<dynamic>> rows = [];

      // Header Row
      rows.add(["EASYPAY CAMPUS WALLET - SETTLEMENT REPORT"]);
      rows.add(["Vendor ID", vendorId]);
      rows.add(["Total Settled", "Rs. $totalSettled"]);
      rows.add(["Date Generated", DateTime.now().toString().split('.')[0]]);
      rows.add([]); // Empty row for spacing

      // Data Headers
      rows.add([
        "Transaction ID",
        "Student Roll No",
        "Amount (Rs)",
        "Settlement Status",
      ]);

      // Data Rows
      for (var item in reportData) {
        var vTxn = item['txn'] as QueryDocumentSnapshot;
        rows.add([
          vTxn['tran_id'] ?? 'N/A',
          item['s_id'] ?? 'N/A',
          item['amt'],
          item['status'],
        ]);
      }

      // Convert to CSV
      String csvData = const ListToCsvConverter().convert(rows);

      // Save to Temporary Phone Directory
      final directory = await getTemporaryDirectory();
      final path =
          "${directory.path}/Settlement_${vendorId}_${DateTime.now().millisecondsSinceEpoch}.csv";
      final file = File(path);
      await file.writeAsString(csvData);

      // Trigger Android Share Menu
      await Share.shareXFiles([
        XFile(path),
      ], subject: '$vendorId Settlement Report');
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Error generating Excel file."),
          backgroundColor: errorRed,
        ),
      );
    }
  }
  // ============================================================================

  Future<void> _handleLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const RoleSelectionScreen()),
      (route) => false,
    );
  }

  void _openDirectRechargeDialog() {
    final TextEditingController idCtrl = TextEditingController();
    final TextEditingController amountCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            bool isProcessing = false;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Direct Cloud Recharge',
                style: TextStyle(
                  color: adminColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Instantly add funds to a student's online wallet.",
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: idCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Student Roll Number (e.g. 22CO01)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Amount to Add (₹)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isProcessing ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: adminColor,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isProcessing
                      ? null
                      : () async {
                          String studentId = idCtrl.text.trim().toUpperCase();
                          double amount = double.tryParse(amountCtrl.text) ?? 0;
                          if (studentId.isEmpty || amount <= 0) return;

                          setState(() => isProcessing = true);

                          try {
                            final userDoc = await FirebaseFirestore.instance
                                .collection('users')
                                .doc(studentId)
                                .get();
                            if (!userDoc.exists) {
                              setState(() => isProcessing = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text("Student ID not found!"),
                                  backgroundColor: errorRed,
                                ),
                              );
                              return;
                            }

                            await userDoc.reference.update({
                              'bal': FieldValue.increment(amount),
                            });

                            String txnId =
                                "TXN_DIR_${const Uuid().v4().substring(0, 8)}";
                            await FirebaseFirestore.instance
                                .collection('a_transactions')
                                .doc(txnId)
                                .set({
                                  'a_id': 'ADMIN1',
                                  's_id': studentId,
                                  'tran_id': txnId,
                                  'amt': amount,
                                  'type': 'direct_recharge',
                                  'timestamp': FieldValue.serverTimestamp(),
                                });

                            if (!context.mounted) return;
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "Successfully added ₹$amount to $studentId!",
                                ),
                                backgroundColor: Colors.green,
                              ),
                            );
                          } catch (e) {
                            setState(() => isProcessing = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  "Network Error. Please try again.",
                                ),
                                backgroundColor: errorRed,
                              ),
                            );
                          }
                        },
                  child: isProcessing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Send Funds'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _manageUserDialog(bool isAdding) {
    final TextEditingController idCtrl = TextEditingController();
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController pinCtrl = TextEditingController();
    String selectedRole = 'student';

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(isAdding ? 'Add New User' : 'Delete User'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: idCtrl,
                    decoration: const InputDecoration(
                      labelText: 'User/Vendor ID',
                    ),
                  ),
                  if (isAdding) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Full Name'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pinCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Initial PIN',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButton<String>(
                      value: selectedRole,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'student',
                          child: Text('Student'),
                        ),
                        DropdownMenuItem(
                          value: 'vendor',
                          child: Text('Vendor'),
                        ),
                      ],
                      onChanged: (val) => setState(() => selectedRole = val!),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isAdding ? adminColor : errorRed,
                  ),
                  onPressed: () async {
                    String id = idCtrl.text.trim().toUpperCase();
                    if (id.isEmpty) return;
                    if (isAdding) {
                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(id)
                          .set({
                            'user_id': id,
                            'user_n': nameCtrl.text.trim(),
                            'role': selectedRole,
                            'pin': pinCtrl.text.trim(),
                            'bal': 0.0,
                            'created_at': FieldValue.serverTimestamp(),
                          });
                    } else {
                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(id)
                          .delete();
                    }
                    if (mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("User database updated successfully!"),
                          backgroundColor: adminColor,
                        ),
                      );
                      _fetchUserCounts();
                    }
                  },
                  child: Text(
                    isAdding ? 'Create' : 'Delete',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showResetPinDialog() {
    final TextEditingController idCtrl = TextEditingController();
    final TextEditingController pinCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            bool isProcessing = false;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Reset User PIN',
                style: TextStyle(
                  color: Colors.orange.shade700,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Instantly overwrite a forgotten PIN for a student or vendor.",
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: idCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'User Roll Number / ID',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: pinCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'New PIN',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isProcessing ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isProcessing
                      ? null
                      : () async {
                          String userId = idCtrl.text.trim().toUpperCase();
                          String newPin = pinCtrl.text.trim();
                          if (userId.isEmpty || newPin.isEmpty) return;

                          setState(() => isProcessing = true);

                          try {
                            final userDoc = await FirebaseFirestore.instance
                                .collection('users')
                                .doc(userId)
                                .get();
                            if (!userDoc.exists) {
                              setState(() => isProcessing = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text("User ID not found!"),
                                  backgroundColor: errorRed,
                                ),
                              );
                              return;
                            }

                            await userDoc.reference.update({'pin': newPin});

                            if (!context.mounted) return;
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  "Successfully updated PIN for $userId!",
                                ),
                                backgroundColor: Colors.green,
                              ),
                            );
                          } catch (e) {
                            setState(() => isProcessing = false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  "Network Error. Please try again.",
                                ),
                                backgroundColor: errorRed,
                              ),
                            );
                          }
                        },
                  child: isProcessing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Reset PIN'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'System Administration',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: adminColor,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _handleLogout,
                          icon: const Icon(Icons.logout, size: 18),
                          label: const Text('Logout'),
                          style: TextButton.styleFrom(
                            foregroundColor: errorRed,
                            backgroundColor: errorRed.withOpacity(0.1),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _showUserListDialog(
                              'student',
                              'Registered Students',
                              Colors.blue,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.blue.withOpacity(0.3),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.school,
                                    color: Colors.blue,
                                    size: 28,
                                  ),
                                  const SizedBox(height: 8),
                                  totalStudents == null
                                      ? const SizedBox(
                                          height: 28,
                                          width: 28,
                                          child: CircularProgressIndicator(
                                            color: Colors.blue,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(
                                          '$totalStudents',
                                          style: const TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue,
                                          ),
                                        ),
                                  const Text(
                                    'Total Students',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: InkWell(
                            onTap: () => _showUserListDialog(
                              'vendor',
                              'Registered Vendors',
                              vendorColor,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: vendorColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: vendorColor.withOpacity(0.3),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.store,
                                    color: vendorColor,
                                    size: 28,
                                  ),
                                  const SizedBox(height: 8),
                                  totalVendors == null
                                      ? const SizedBox(
                                          height: 28,
                                          width: 28,
                                          child: CircularProgressIndicator(
                                            color: vendorColor,
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(
                                          '$totalVendors',
                                          style: TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.bold,
                                            color: vendorColor,
                                          ),
                                        ),
                                  const Text(
                                    'Total Vendors',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: _AdminActionCard(
                            icon: '💸',
                            title: 'Direct Recharge',
                            color: adminColor,
                            onTap: _openDirectRechargeDialog,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _AdminActionCard(
                            icon: '⚖️',
                            title: 'Verify Claims',
                            color: vendorColor,
                            onTap: _showVendorReconciliationList,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _AdminActionCard(
                            icon: '➕',
                            title: 'Add User',
                            color: Colors.blue,
                            onTap: () => _manageUserDialog(true),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _AdminActionCard(
                            icon: '🗑️',
                            title: 'Delete User',
                            color: errorRed,
                            onTap: () => _manageUserDialog(false),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.person_search),
                      label: const Text(
                        "Search User & Transaction History",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 55),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const AdminUserSearchScreen(),
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 16),

                    ElevatedButton.icon(
                      icon: const Icon(Icons.lock_reset),
                      label: const Text(
                        "Force Reset User PIN",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade700,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 55),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _showResetPinDialog,
                    ),

                    const SizedBox(height: 48),
                    const Text(
                      'Global Online Users',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('users')
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError)
                          return Container(
                            padding: const EdgeInsets.all(16),
                            color: Colors.red.shade100,
                            child: Text(
                              'Database Error: ${snapshot.error}',
                              style: const TextStyle(color: Colors.red),
                            ),
                          );
                        if (snapshot.connectionState == ConnectionState.waiting)
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        if (!snapshot.hasData || snapshot.data!.docs.isEmpty)
                          return const Text("No users found in database.");

                        return ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: snapshot.data!.docs.length,
                          itemBuilder: (context, index) {
                            var userDoc = snapshot.data!.docs[index];
                            Map<String, dynamic>? userData =
                                userDoc.data() as Map<String, dynamic>?;
                            if (userData == null) return const SizedBox();

                            String role = userData.containsKey('role')
                                ? userData['role']
                                : 'Unknown';
                            String name = userData.containsKey('user_n')
                                ? userData['user_n']
                                : 'Unknown User';
                            String id = userData.containsKey('user_id')
                                ? userData['user_id']
                                : userDoc.id;
                            double bal = userData.containsKey('bal')
                                ? (userData['bal'] as num).toDouble()
                                : 0.0;
                            bool isVendor = role == 'vendor';

                            return Card(
                              child: ListTile(
                                leading: Icon(
                                  isVendor ? Icons.store : Icons.school,
                                  color: isVendor ? vendorColor : Colors.blue,
                                ),
                                title: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text('ID: $id | Role: $role'),
                                trailing: Text(
                                  '₹${bal.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AdminActionCard extends StatelessWidget {
  final String icon;
  final String title;
  final Color color;
  final VoidCallback onTap;
  const _AdminActionCard({
    required this.icon,
    required this.title,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color, width: 2),
        ),
        child: Column(
          children: [
            Text(icon, style: const TextStyle(fontSize: 32)),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(fontWeight: FontWeight.bold, color: color),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
