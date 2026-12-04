import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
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
    final verifying = _sentToE164 != null;

    return Scaffold(
      backgroundColor: AppBrand.surfaceBg,
      body: Column(
        children: [
          // Executive M&J Group navy hero banner
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: AppBrand.heroGradient,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 34),
                child: Column(
                  children: [
                    const MjLogoMark(size: 68, inverted: true),
                    const SizedBox(height: 16),
                    const Text(
                      'M&J GROUP',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.8,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppBrand.slogan,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.86),
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppBrand.bronze.withValues(alpha: 0.65),
                        ),
                      ),
                      child: const Text(
                        'MEAL MANAGEMENT',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Form card
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                verifying ? 'Verify OTP' : 'Sign in',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: AppBrand.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                verifying
                                    ? 'Enter the 6-digit code sent to ${displayBdPhone(_sentToE164)}'
                                    : 'Enter your registered Bangladesh mobile number to get a one-time code.',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: AppBrand.textMuted,
                                ),
                              ),
                              const SizedBox(height: 22),
                              if (!verifying)
                                Form(
                                  key: _phoneFormKey,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      TextFormField(
                                        controller: _phone,
                                        keyboardType: TextInputType.phone,
                                        autofillHints: const [
                                          AutofillHints.telephoneNumber,
                                        ],
                                        decoration: const InputDecoration(
                                          labelText: 'Mobile number',
                                          hintText: '01712345678',
                                          prefixIcon: Icon(
                                            Icons.phone_android_rounded,
                                            color: AppBrand.navy,
                                          ),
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
                                      FilledButton.icon(
                                        onPressed: _loading
                                            ? null
                                            : () => _sendOtp(),
                                        icon: _loading
                                            ? const SizedBox(
                                                height: 18,
                                                width: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(
                                                Icons.sms_outlined,
                                                size: 18,
                                              ),
                                        label: const Text('Send OTP'),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Form(
                                  key: _otpFormKey,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      TextFormField(
                                        controller: _otp,
                                        autofocus: true,
                                        keyboardType: TextInputType.number,
                                        autofillHints: const [
                                          AutofillHints.oneTimeCode,
                                        ],
                                        inputFormatters: [
                                          FilteringTextInputFormatter
                                              .digitsOnly,
                                          LengthLimitingTextInputFormatter(6),
                                        ],
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 10,
                                          color: AppBrand.navy,
                                        ),
                                        decoration: const InputDecoration(
                                          labelText: '6-digit code',
                                          hintText: '••••••',
                                        ),
                                        validator: (v) {
                                          final t = v?.trim() ?? '';
                                          if (t.length != 6) {
                                            return 'Enter the 6-digit code';
                                          }
                                          return null;
                                        },
                                        onFieldSubmitted: (_) => _verifyOtp(),
                                      ),
                                      const SizedBox(height: 20),
                                      FilledButton(
                                        onPressed: _loading ? null : _verifyOtp,
                                        child: _loading
                                            ? const SizedBox(
                                                height: 18,
                                                width: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Text('Verify & Sign in'),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          TextButton.icon(
                                            onPressed:
                                                _loading ? null : _editPhone,
                                            icon: const Icon(
                                              Icons.arrow_back,
                                              size: 16,
                                            ),
                                            label: const Text('Change number'),
                                          ),
                                          TextButton(
                                            onPressed: (_loading ||
                                                    _resendCooldown > 0)
                                                ? null
                                                : () =>
                                                    _sendOtp(isResend: true),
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
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 15,
                            color: AppBrand.textMuted.withValues(alpha: 0.8),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Pre-approved M&J Group staff only',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppBrand.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
