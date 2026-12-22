import '../../widgets/common/brand_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_endpoints.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/validators.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_text_field.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    await auth.login(_emailController.text.trim(), _passwordController.text);
  }

  Future<void> _copySupportDetails(String details) async {
    await Clipboard.setData(ClipboardData(text: details));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Access details copied')));
  }

  Future<void> _openWebSignIn() async {
    final url = ApiEndpoints.websiteUri('/login');
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on PlatformException {
      // The displayed link is still available to open manually.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Open $url in your browser.')));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.primaryGreenDark,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/images/farmmantra-fields.png',
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xC9123B2D), Color(0xF5123B2D)],
              ),
            ),
          ),
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                constraints.maxHeight > 700 ? 48 : 24,
                24,
                24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const BrandIdentity(light: true),
                      const SizedBox(height: 36),
                      const Text(
                        'ROOTED IN PARTNERSHIP',
                        style: TextStyle(
                          color: AppColors.accentGold,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Growing together.\nEvery day.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 37,
                          height: 1.12,
                          letterSpacing: -1.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Your network, your business, one connected workspace.',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          height: 1.8,
                        ),
                      ),
                      const SizedBox(height: 30),
                      Container(
                        padding: const EdgeInsets.all(26),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Consumer<AuthProvider>(
                          builder: (context, auth, _) => Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Welcome back.',
                                  style: TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.7,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Sign in to your account',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 26),
                                AppTextField(
                                  controller: _emailController,
                                  label: 'Email Address',
                                  hint: 'you@farmmantra.co.ug',
                                  keyboardType: TextInputType.emailAddress,
                                  validator: Validators.email,
                                  prefixIcon: Icons.mail_outline_rounded,
                                ),
                                const SizedBox(height: 18),
                                AppTextField(
                                  controller: _passwordController,
                                  label: 'Password',
                                  hint: 'Enter your password',
                                  obscureText: _obscurePassword,
                                  validator: (value) =>
                                      value == null || value.isEmpty
                                      ? 'Password is required'
                                      : null,
                                  prefixIcon: Icons.lock_outline_rounded,
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 19,
                                    ),
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 22),
                                AppButton(
                                  label: 'Sign In',
                                  isLoading: auth.isLoading,
                                  onPressed: _handleLogin,
                                ),
                                if (auth.error case final error?)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        error,
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.error,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (auth.canRetrySavedSession)
                                  TextButton(
                                    onPressed: auth.isLoading
                                        ? null
                                        : auth.retrySavedSession,
                                    child: const Text('Retry saved sign-in'),
                                  ),
                                if (auth.accessSupportDetails
                                    case final details?)
                                  Wrap(
                                    children: [
                                      TextButton(
                                        onPressed: () =>
                                            _copySupportDetails(details),
                                        child: const Text(
                                          'Copy access details',
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _openWebSignIn,
                                        child: const Text('Open web sign-in'),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 12),
                                Center(
                                  child: TextButton(
                                    onPressed: () => showDialog<void>(
                                      context: context,
                                      builder: (context) => AlertDialog(
                                        title: const Text('Help signing in'),
                                        content: const Text(
                                          'Contact your Farmmantra administrator to request access or securely reset your password.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.of(context).pop(),
                                            child: const Text('Got it'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    child: const Text(
                                      'Need help signing in?',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Center(
                        child: Text(
                          'Your account is provided by your Farmmantra administrator.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
