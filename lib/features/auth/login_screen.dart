import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/phone.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phoneFormKey = GlobalKey<FormState>();
  final _otpFormKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _otp = TextEditingController();

  String? _sentToE164;
  bool _loading = false;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _resendCooldown = 30);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        t.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sendOtp({bool isResend = false}) async {
    String? e164;
    if (isResend) {
      e164 = _sentToE164;
    } else {
      if (!(_phoneFormKey.currentState?.validate() ?? false)) return;
      e164 = normalizeBdPhone(_phone.text);
    }
    if (e164 == null) return;

    setState(() => _loading = true);
    try {
      // shouldCreateUser: false ensures only pre-approved employees added by
      // the manager can request an OTP (blocks strangers & protects SMS cost).
      await ref.read(supabaseProvider).auth.signInWithOtp(
            phone: e164,
            shouldCreateUser: false,
          );
      if (!mounted) return;
      setState(() {
        _sentToE164 = e164;
        if (!isResend) _otp.clear();
      });
      _startCooldown();
      _toast(
        isResend
            ? 'OTP re-sent to ${displayBdPhone(e164)}'
            : '6-digit OTP sent to ${displayBdPhone(e164)}',
      );
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (!(_otpFormKey.currentState?.validate() ?? false)) return;
    final e164 = _sentToE164;
    if (e164 == null) return;

    setState(() => _loading = true);
    try {
      await ref.read(supabaseProvider).auth.verifyOTP(
            phone: e164,
            token: _otp.text.trim(),
            type: OtpType.sms,
          );
      // On success AuthGate swaps this screen out automatically.
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _editPhone() {
    _cooldownTimer?.cancel();
    setState(() {
      _sentToE164 = null;
      _resendCooldown = 0;
      _otp.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verifying = _sentToE164 != null;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.restaurant, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  'Meal Manager',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  verifying
                      ? 'Enter the 6-digit code sent to ${displayBdPhone(_sentToE164)}'
                      : 'Enter your registered mobile number to receive a one-time code',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),
                if (!verifying)
                  Form(
                    key: _phoneFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          autofillHints: const [AutofillHints.telephoneNumber],
                          decoration: const InputDecoration(
                            labelText: 'Mobile number',
                            hintText: '01712345678',
                            prefixIcon: Icon(Icons.phone_android),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Enter your mobile number';
                            }
                            if (normalizeBdPhone(v) == null) {
                              return 'Enter a valid Bangladesh number (01XXXXXXXXX)';
                            }
                            return null;
                          },
                          onFieldSubmitted: (_) => _sendOtp(),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _loading ? null : () => _sendOtp(),
                          child: _loading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Send OTP'),
                        ),
                      ],
                    ),
                  )
                else
                  Form(
                    key: _otpFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _otp,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(6),
                          ],
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            letterSpacing: 8,
                          ),
                          decoration: const InputDecoration(
                            labelText: '6-digit OTP',
                            hintText: '123456',
                          ),
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.length != 6) return 'Enter the 6-digit code';
                            return null;
                          },
                          onFieldSubmitted: (_) => _verifyOtp(),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _loading ? null : _verifyOtp,
                          child: _loading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Verify & Sign in'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: _loading ? null : _editPhone,
                              child: const Text('Change number'),
                            ),
                            TextButton(
                              onPressed: (_loading || _resendCooldown > 0)
                                  ? null
                                  : () => _sendOtp(isResend: true),
                              child: Text(
                                _resendCooldown > 0
                                    ? 'Resend in ${_resendCooldown}s'
                                    : 'Resend OTP',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
