// lib/ui/auth/sign_in_screen.dart
// Sign in online to the cloud or LAN server (docs/handoff/screens/auth.md,
// Sign in (online)). The "Server settings" dropdown sets up a new device
// before anyone can sign in; it opens by itself while the chosen server has
// no URL. A version refusal is shown with VersionRefusalCard; every other
// refusal is AuthViewModel's text, as is.
import 'package:flutter/material.dart';

import '../../viewmodels/server_config_viewmodel.dart';
import '../basa_scope.dart';
import '../common/basa_brand.dart';
import '../common/error_display.dart';
import '../common/version_notice.dart';
import '../theme/colours_screen.dart';
import 'server_settings_form.dart';
import 'sign_in_offline_screen.dart';

enum _Target { cloud, lan }

class SignInScreen extends StatefulWidget {
  /// "BASA" or "BASA Tutor".
  final String appTitle;

  /// Called after a sign-in that went through.
  final VoidCallback onSignedIn;

  const SignInScreen({super.key, required this.appTitle, required this.onSignedIn});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _formKey = GlobalKey<FormState>();

  _Target _target = _Target.cloud;
  ServerConfigView? _servers;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _servers ??= BasaScope.of(context).serverConfig.show();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  String _urlOf(_Target t) => switch (t) {
    _Target.cloud => _servers?.cloudUrl ?? '',
    _Target.lan => _servers?.lanUrl ?? '',
  };

  Future<void> _signIn() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final auth = BasaScope.of(context).auth;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? refusal;
    try {
      refusal = await auth.signIn(target: _target.name, email: _email.text.trim(), password: _password.text);
    } catch (e) {
      refusal = errorMessageFor(e, where: 'SignInScreen');
    }
    if (!mounted) return;
    if (refusal != null) {
      setState(() {
        _busy = false;
        _error = refusal;
      });
      return;
    }
    // Signed in. The notices outlive this screen, so they go to the app's
    // messenger (captured before the await).
    for (final note in [auth.versionWarning, auth.offlineWarning]) {
      if (note != null && note.isNotEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(note), duration: const Duration(seconds: 8)));
      }
    }
    widget.onSignedIn();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, bounds) {
                final wide = bounds.maxWidth >= 880;
                final panel = _signInPanel(context);
                return Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(wide ? 36 : 18, 52, wide ? 36 : 18, 26),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: wide ? 1080 : 480),
                      child: wide
                          ? Row(
                              children: [
                                Expanded(flex: 6, child: _SignInCover(title: widget.appTitle)),
                                const SizedBox(width: 36),
                                Expanded(flex: 5, child: panel),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _SignInCover(title: widget.appTitle, compact: true),
                                const SizedBox(height: 12),
                                panel,
                              ],
                            ),
                    ),
                  ),
                );
              },
            ),
            Positioned(
              top: 4,
              right: 12,
              child: IconButton(
                tooltip: 'Colours',
                icon: const Icon(Icons.palette_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ColoursScreen())),
              ),
            ),
            if (_busy) ...[
              ModalBarrier(dismissible: false, color: colors.primary),
              BasaLoadingScreen(title: widget.appTitle, message: 'Signing in and opening your workspace…'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _signInPanel(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final noUrl = _urlOf(_target).isEmpty;
    final error = _error;
    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Sign in', style: text.headlineSmall),
                    const SizedBox(height: 6),
                    Text('The first sign-in on this device needs a connection.',
                      style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                    const SizedBox(height: 20),
                    SegmentedButton<_Target>(
                      segments: const [
                        ButtonSegment(value: _Target.cloud, icon: Icon(Icons.cloud_outlined), label: Text('Cloud')),
                        ButtonSegment(value: _Target.lan, icon: Icon(Icons.lan_outlined), label: Text('School LAN')),
                      ],
                      selected: {_target},
                      onSelectionChanged: _busy ? null : (s) => setState(() {
                        _target = s.first;
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                      decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.alternate_email)),
                      validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your email.' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      focusNode: _passwordFocus,
                      enabled: !_busy,
                      obscureText: !_showPassword,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _signIn(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _showPassword ? 'Hide password' : 'Show password',
                          icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      validator: (v) => (v ?? '').isEmpty ? 'Enter your password.' : null,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 16),
                      versionRefusalKind(error) != null ? VersionRefusalCard(message: error) : ErrorMessage(message: error),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy || noUrl ? null : _signIn,
                      child: const Text('Sign in'),
                    ),
                    if (noUrl) ...[
                      const SizedBox(height: 10),
                      Text('Set up a server below before signing in.',
                        style: text.bodySmall?.copyWith(color: colors.secondary)),
                    ],
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _busy ? null : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => SignInOfflineScreen(onSignedIn: widget.onSignedIn),
                      )),
                      icon: const Icon(Icons.cloud_off),
                      label: const Text('Sign in offline'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                key: ValueKey('servers-${_target.name}'),
                initiallyExpanded: noUrl,
                leading: const Icon(Icons.settings_ethernet),
                title: const Text('Server settings'),
                subtitle: Text(noUrl ? 'Needed before the first sign-in' : _urlOf(_target),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [ServerSettingsForm(onSaved: (v) => setState(() => _servers = v))],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignInCover extends StatelessWidget {
  final String title;
  final bool compact;
  const _SignInCover({required this.title, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: colors.primary, borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: EdgeInsets.all(compact ? 20 : 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800, color: colors.onPrimary, letterSpacing: 1.4)),
            if (!compact) ...[
              const AspectRatio(aspectRatio: 1.75, child: BasaReadingArtwork()),
              const SizedBox(height: 10),
            ] else
              const SizedBox(height: 6),
            Text('Reading assessment\nand learner progress',
              style: (compact ? theme.textTheme.titleMedium : theme.textTheme.displaySmall)?.copyWith(
                fontFamily: compact ? null : 'Georgia',
                height: 1.12,
                color: colors.onPrimary,
              )),
            if (!compact) ...[
              const SizedBox(height: 14),
              Text('CRLA, Phil-IRI and ARAL-Reading',
                style: theme.textTheme.bodyLarge?.copyWith(color: colors.onPrimary)),
            ],
          ],
        ),
      ),
    );
  }
}
