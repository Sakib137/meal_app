import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fee = TextEditingController();
  final _meals = TextEditingController();
  final _rate = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _fee.dispose();
    _meals.dispose();
    _rate.dispose();
    super.dispose();
  }

  void _populate(Map<String, String> settings) {
    if (_loaded) return;
    _fee.text = settings['monthly_fee'] ?? '2500';
    _meals.text = settings['meals_per_month'] ?? '25';
    _rate.text = settings['per_meal_rate'] ?? '100';
    _loaded = true;
  }

  void _recalcRate() {
    final fee = double.tryParse(_fee.text.trim());
    final meals = double.tryParse(_meals.text.trim());
    if (fee == null || meals == null || fee <= 0 || meals <= 0) return;
    final r = fee / meals;
    _rate.text = r == r.roundToDouble()
        ? r.toStringAsFixed(0)
        : r.toStringAsFixed(2);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final client = ref.read(supabaseProvider);
      await client.from('settings').upsert([
        {'key': 'monthly_fee', 'value': _fee.text.trim()},
        {'key': 'meals_per_month', 'value': _meals.text.trim()},
        {'key': 'per_meal_rate', 'value': _rate.text.trim()},
      ]);
      ref.invalidate(settingsMapProvider);
      ref.invalidate(monthlyFeeProvider);
      ref.invalidate(perMealRateProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settings saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _positiveNumber(String? v, String label) {
    final n = double.tryParse((v ?? '').trim());
    if (n == null || n <= 0) return 'Enter a valid positive $label';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsMapProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Meal settings')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(friendlyError(e))),
        data: (map) {
          _populate(map);
          final cutoff = map['employee_cutoff'] ?? '11:00';
          final lockTime = map['day_lock'] ?? '18:00';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: theme.colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Changing the per-meal rate applies only to days '
                          'locked afterwards. Already-locked historical days '
                          'keep their original rate.',
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _fee,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Monthly fee (Tk)',
                        helperText: 'Default starting payment per month (e.g. 2500)',
                      ),
                      validator: (v) => _positiveNumber(v, 'monthly fee'),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _meals,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Meals per month',
                        helperText: 'Working days used to calculate the rate (e.g. 25)',
                      ),
                      validator: (v) => _positiveNumber(v, 'meal count'),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _rate,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Per-meal rate (Tk)',
                              helperText: 'Applied when a taken day locks at 6:00 PM',
                            ),
                            validator: (v) => _positiveNumber(v, 'per-meal rate'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: OutlinedButton(
                            onPressed: _saving ? null : _recalcRate,
                            child: const Text('Auto'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save),
                      label: const Text('Save settings'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fixed schedule rules (Asia/Dhaka)',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Text('Employee cutoff: $cutoff (11:00 AM Dhaka)'),
                      Text('Daily lock time: $lockTime (6:00 PM Dhaka)'),
                      const Text('Weekends: Friday & Saturday'),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
