import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/app_colors.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // Use the standard instance call
  final _supabase = Supabase.instance.client;

  final _nameController = TextEditingController();
  final _accNumberController = TextEditingController();
  final _accNameController = TextEditingController();

  bool _isLoading = false;
  List<dynamic> _channels = [];

  @override
  void initState() {
    super.initState();
    _fetchMyChannels();
  }

  // 1. Fetch channels belonging to the user's assigned store
  Future<void> _fetchMyChannels() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      final data = await _supabase
          .from('payment_channels')
          .select()
          .order('created_at', ascending: false);

      if (mounted) {
        setState(() => _channels = data);
      }
    } catch (e) {
      // FIX: Added logging to avoid empty catch block
      debugPrint("Error fetching channels: $e");
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // 2. Add a new E-Wallet/Bank detail
  Future<void> _addChannel() async {
    if (_nameController.text.isEmpty) return;
    if (_supabase.auth.currentUser == null) return;

    setState(() => _isLoading = true);
    try {
      // Get the store_id from the staff assignments bridge
      final staffData = await _supabase
          .from('staff_assignments')
          .select('store_id')
          .eq('profile_id', _supabase.auth.currentUser!.id)
          .maybeSingle(); // Changed single() to maybeSingle() for safety

      if (staffData == null) {
        throw Exception("You are not assigned to a store. Please contact admin.");
      }

      await _supabase.from('payment_channels').insert({
        'store_id': staffData['store_id'],
        'name': _nameController.text.trim(),
        'account_number': _accNumberController.text.trim(),
        'account_name': _accNameController.text.trim(),
      });

      _nameController.clear();
      _accNumberController.clear();
      _accNameController.clear();
      _fetchMyChannels();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Payment Method Added Successfully")),
        );
      }
    } catch (e) {
      debugPrint("Add Channel Error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Failed to add: $e")),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  // 3. Delete or Toggle a channel
  Future<void> _deleteChannel(int id) async {
    try {
      await _supabase.from('payment_channels').delete().eq('id', id);
      _fetchMyChannels();
    } catch (e) {
      debugPrint("Delete error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("System Settings"),
        backgroundColor: AppColors.background,
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: 0,
            labelType: NavigationRailLabelType.all,
            backgroundColor: AppColors.background,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.account_balance_wallet),
                label: Text('Payments'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.print),
                label: Text('Printer'),
              ),
            ],
            onDestinationSelected: (index) {
              if (index == 1) {
                Navigator.pushNamed(context, '/printer-settings');
              }
            },
          ),
          const VerticalDivider(thickness: 1, width: 1),

          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "E-Wallet & Bank Setup",
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const Text("Configure the accounts where customers send electronic payments.",
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 20),

                  _buildAddChannelForm(),

                  const SizedBox(height: 30),
                  const Text(
                    "Your Payment Channels",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),

                  Expanded(
                    child: _isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : _buildChannelList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddChannelForm() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: "Service (e.g. GCash, Maya)",
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: TextField(
              controller: _accNameController,
              decoration: const InputDecoration(
                labelText: "Account Name",
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: TextField(
              controller: _accNumberController,
              decoration: const InputDecoration(
                labelText: "Account Number",
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 15),
          ElevatedButton.icon(
            onPressed: _isLoading ? null : _addChannel,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size(0, 54),
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            icon: const Icon(Icons.add),
            label: const Text("Add"),
          ),
        ],
      ),
    );
  }

  Widget _buildChannelList() {
    if (_channels.isEmpty) {
      return const Center(
          child: Text("No payment channels set up yet.",
              style: TextStyle(color: Colors.white54))
      );
    }
    return ListView.builder(
      itemCount: _channels.length,
      itemBuilder: (context, index) {
        final ch = _channels[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          color: AppColors.cardBackground,
          child: ListTile(
            leading: const CircleAvatar(
                backgroundColor: AppColors.primary,
                child: Icon(Icons.payments, color: Colors.white)
            ),
            title: Text(ch['name'] ?? 'Unknown Service',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text("${ch['account_name'] ?? 'N/A'} • ${ch['account_number'] ?? 'N/A'}"),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: () => _deleteChannel(ch['id']),
            ),
          ),
        );
      },
    );
  }
}