import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud/cloud_api.dart';
import 'cloud/cloud_home.dart';
import 'ui/brand_mark.dart';
import 'ui/forms.dart';
import 'ui/organization_form.dart';
import 'local_main.dart' as local;

const projectUrl = String.fromEnvironment('SUPABASE_URL');
const publicKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

bool validCloudConfig(String url, String key, {bool allowLocal = false}) {
  final uri = Uri.tryParse(url);
  final local =
      uri != null &&
      allowLocal &&
      uri.scheme == 'http' &&
      const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host) &&
      uri.port == 54321;
  if (uri == null ||
      (!local &&
          (uri.scheme != 'https' ||
              !RegExp(r'^[a-z0-9]+\.supabase\.co$').hasMatch(uri.host))) ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      key.startsWith('sb_secret_'))
    return false;
  if (key.startsWith('sb_publishable_')) return key.length > 20;
  try {
    final parts = key.split('.');
    if (parts.length != 3) return false;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    ) as Map;
    return payload['role'] == 'anon';
  } catch (_) {
    return false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('LOCAL_MODE')) {
    await local.main();
    return;
  }
  if (!validCloudConfig(
    projectUrl,
    publicKey,
    allowLocal:
        kDebugMode && const bool.fromEnvironment('ALLOW_LOCAL_SUPABASE'),
  )) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'TrackSwift needs a client workspace configuration. Ask your administrator for the configured app build.',
              ),
            ),
          ),
        ),
      ),
    );
    return;
  }
  await Supabase.initialize(
    url: projectUrl,
    publishableKey: publicKey,
    authOptions: const FlutterAuthClientOptions(
      localStorage: SecureSessionStorage(),
      detectSessionInUri: false,
    ),
  );
  runApp(
    MaterialApp(
      title: 'TrackSwift',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff176b58)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff176b58),
          brightness: Brightness.dark,
        ),
      ),
      home: const TrackSwiftCloud(),
    ),
  );
}

class TrackSwiftCloud extends StatefulWidget {
  const TrackSwiftCloud({super.key});
  @override
  State<TrackSwiftCloud> createState() => _TrackSwiftCloudState();
}

class _TrackSwiftCloudState extends State<TrackSwiftCloud> {
  final client = Supabase.instance.client;
  late final api = CloudApi(client);
  StreamSubscription<AuthState>? authSub;
  StreamSubscription<Uri>? linkSub;
  Map<String, dynamic>? member;
  bool loading = true, passwordSetup = false, inviteSetup = false, busy = false;
  String? error, lastLink, confirmationEmail;

  String authMessage(AuthException e) {
    switch (e.code) {
      case 'invalid_credentials':
        return 'Email or password is incorrect.';
      case 'email_not_confirmed':
        return 'Confirm your email first. You can enter the email code here.';
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return 'Too many attempts. Wait a little before trying again.';
      case 'signup_disabled':
        return 'New signups are disabled. Contact the workspace administrator.';
      case 'weak_password':
        return 'Choose a stronger password.';
      case 'email_address_not_authorized':
        return 'The email service cannot send to this address yet. Ask the administrator to configure SMTP.';
      case 'email_address_invalid':
        return 'Enter a valid email address.';
      case 'email_provider_disabled':
        return 'Email sign-in is disabled. Contact the administrator.';
      case 'unexpected_failure':
        return 'The authentication service could not complete the request. Check SMTP or try again later.';
      case 'otp_expired':
        return 'This code has expired. Request a new email.';
      default:
        if (e is AuthRetryableFetchException) {
          return 'Could not reach the sign-in service. Check your connection.';
        }
        return 'Authentication failed. Check your details and try again.';
    }
  }

  @override
  void initState() {
    super.initState();
    authSub = client.auth.onAuthStateChange.listen(
      (_) {
        if (!passwordSetup) refresh();
      },
      onError: (Object _) {
        if (mounted)
          setState(() => error = 'Connection interrupted. Try again.');
      },
    );
    final links = AppLinks();
    linkSub = links.uriLinkStream.listen(handleLink, onError: (Object _) {});
    links.getInitialLink().then((uri) {
      if (uri != null) handleLink(uri);
    });
    refresh();
  }

  Future<void> handleLink(Uri uri) async {
    if (uri.scheme != 'trackswift' ||
        uri.host != 'auth' ||
        !['/accept', '/recover', '/confirm'].contains(uri.path))
      return;
    final token = uri.queryParameters['token_hash'];
    if (token == null || lastLink == token) return;
    lastLink = token;
    if (mounted)
      setState(() {
        passwordSetup = uri.path != '/confirm';
        inviteSetup = uri.path == '/accept';
        busy = true;
        error = null;
      });
    try {
      await client.auth.verifyOTP(
        tokenHash: token,
        type: uri.path == '/recover'
            ? OtpType.recovery
            : uri.path == '/confirm'
            ? OtpType.signup
            : OtpType.invite,
      );
      if (uri.path == '/confirm') await refresh();
    } on AuthException catch (e) {
      if (mounted)
        setState(() {
          passwordSetup = false;
          inviteSetup = false;
          error = authMessage(e);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          passwordSetup = false;
          error = 'This invitation is invalid or expired. Ask your owner for another invite.';
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    if (passwordSetup) return;
    try {
      Map<String, dynamic>? m;
      if (client.auth.currentSession != null) {
        await api.accept();
        m = await api.membership();
      }
      if (mounted && !passwordSetup)
        setState(() {
          member = m;
          loading = false;
        });
    } on PostgrestException catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error =
              'Workspace access failed (' +
              (e.code ?? 'unknown') +
              '). Contact your administrator.';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          error = 'Could not reach your workspace. Check your connection.';
        });
    }
  }

  Future<void> login() async {
    final f = await showFields(
      context,
      passwordSetup ? 'Set your password' : 'Sign in',
      [
        if (!passwordSetup) const FieldSpec('email', 'Email'),
        const FieldSpec('password', 'Password', password: true),
        if (passwordSetup)
          const FieldSpec('confirm', 'Confirm password', password: true),
        if (passwordSetup && inviteSetup)
          const FieldSpec('username', 'Your username'),
      ],
    );
    if (f == null || !mounted) return;
    if ((passwordSetup && f['password']!.length < 8) ||
        (passwordSetup && f['password'] != f['confirm'])) {
      setState(
        () => error = 'Use at least 8 characters and match both passwords.',
      );
      return;
    }
    if (inviteSetup &&
        !RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(f['username']!.toLowerCase())) {
      setState(
        () => error =
            'Use 3–32 letters, numbers or underscores for your username.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (passwordSetup) {
        await client.auth.updateUser(UserAttributes(password: f['password']));
        if (inviteSetup) {
          await api.accept();
          await client.rpc<dynamic>(
            'set_username',
            params: {'uname': f['username']!.toLowerCase()},
          );
        }
        passwordSetup = false;
        inviteSetup = false;
      } else {
        await client.auth.signInWithPassword(
          email: f['email']!,
          password: f['password']!,
        );
      }
      await refresh();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authMessage(e));
    } on PostgrestException catch (e) {
      if (mounted)
        setState(
          () => error = e.code == '23505'
              ? 'That username is already taken in this organization.'
              : 'Could not finish workspace setup. Contact your owner.',
        );
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Could not sign in. Check your details and connection.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> logout() async {
    await client.auth.signOut();
    if (mounted)
      setState(() {
        member = null;
        passwordSetup = false;
        error = null;
      });
  }

  Future<void> recover() async {
    final f = await showFields(context, 'Reset password', [
      const FieldSpec('email', 'Email'),
    ]);
    if (f == null) return;
    try {
      await client.auth.resetPasswordForEmail(f['email']!);
      if (mounted)
        setState(
          () => error = 'If this account exists, a reset email has been sent.',
        );
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not request a reset. Try again later.');
    }
  }

  Future<void> verifyEmailCode() async {
    final f = await showFields(context, 'Enter email code', [
      FieldSpec('email', 'Email', value: confirmationEmail ?? ''),
      const FieldSpec(
        'purpose',
        'Code type',
        options: ['Signup', 'Invitation', 'Password reset'],
      ),
      const FieldSpec('code', '6-digit code', number: true),
    ]);
    if (f == null || !mounted) return;
    if (!RegExp(r'^\d{6}$').hasMatch(f['code']!)) {
      setState(() => error = 'Enter the six-digit code from your email.');
      return;
    }
    final type = switch (f['purpose']) {
      'Invitation' => OtpType.invite,
      'Password reset' => OtpType.recovery,
      _ => OtpType.signup,
    };
    setState(() {
      busy = true;
      error = null;
      passwordSetup = type != OtpType.signup;
      inviteSetup = type == OtpType.invite;
    });
    try {
      await client.auth.verifyOTP(
        email: f['email'],
        token: f['code'],
        type: type,
      );
      confirmationEmail = null;
      if (type == OtpType.signup) await refresh();
    } on AuthException catch (e) {
      if (mounted)
        setState(() {
          passwordSetup = false;
          inviteSetup = false;
          error = authMessage(e);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          passwordSetup = false;
          inviteSetup = false;
          error =
              'Could not verify the code. Check your connection and try again.';
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resendSignupCode() async {
    final f = await showFields(context, 'Resend signup code', [
      FieldSpec('email', 'Email', value: confirmationEmail ?? ''),
    ]);
    if (f == null || !mounted) return;
    try {
      await client.auth.resend(type: OtpType.signup, email: f['email']);
      if (mounted)
        setState(() {
          confirmationEmail = f['email'];
          error = 'If the account is awaiting confirmation, a new code has been sent.';
        });
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authMessage(e));
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not resend the code. Try again later.');
    }
  }

  Future<Map<String, String>?> organizationForm({bool workspaceOnly = false}) {
    final meta = client.auth.currentUser?.userMetadata ?? {};
    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => OrganizationForm(
        workspaceOnly: workspaceOnly,
        initialName: workspaceOnly
            ? meta['organization_name'] as String? ?? ''
            : '',
        initialHandle: workspaceOnly
            ? meta['organization_handle'] as String? ?? ''
            : '',
        initialUsername: workspaceOnly ? meta['username'] as String? ?? '' : '',
        suggest: (name) => client.rpc<String?>(
          'suggest_organization_handle',
          params: {'company_name': name},
        ),
        available: (handle) => client.rpc<bool>(
          'organization_handle_available',
          params: {'handle': handle},
        ),
      ),
    );
  }

  Future<void> signup() async {
    final f = await organizationForm();
    if (f == null || !mounted) return;
    final slug = f['slug']!.toLowerCase();
    final username = f['username']!.toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{2,39}$').hasMatch(slug) ||
        !RegExp(r'^[a-z0-9_]{3,32}$').hasMatch(username)) {
      setState(
        () => error = 'Use 3–40 lowercase letters, numbers or underscores for the organization handle, starting with a letter. Usernames need 3–32 letters, numbers or underscores.',
      );
      return;
    }
    if (f['password']!.length < 8 || f['password'] != f['confirm']) {
      setState(
        () => error = 'Use at least 8 characters and match both passwords.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await client.auth.signUp(
        email: f['email']!,
        password: f['password']!,
        data: {
          'trackswift_owner_signup': true,
          'organization_name': f['name'],
          'organization_handle': slug,
          'username': username,
        },
      );
      if (result.session != null) {
        await refresh();
      } else if (mounted) {
        setState(() {
          confirmationEmail = f['email'];
          error = 'Check your email and enter the six-digit confirmation code.';
        });
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = authMessage(e));
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Could not create the account. Check your details or sign in if you already have one.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> createWorkspace() async {
    final f = await organizationForm(workspaceOnly: true);
    if (f == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await client.rpc<dynamic>(
        'create_workspace',
        params: {
          'org_name': f['name'],
          'org_slug': f['slug']!.toLowerCase(),
          'uname': f['username']!.toLowerCase(),
        },
      );
      await refresh();
    } on PostgrestException catch (e) {
      if (mounted)
        setState(
          () => error = e.code == '23505'
              ? 'That company ID is already taken. Choose another.'
              : 'Check the organization handle and username, then try again.',
        );
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not create the organization. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    authSub?.cancel();
    linkSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => loading || busy
      ? const Scaffold(body: Center(child: CircularProgressIndicator()))
      : member != null && !passwordSetup
      ? CloudHome(api: api, member: member!, onLogout: logout)
      : Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: BrandMark(size: 72),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'TrackSwift',
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                      const Text('Your company workspace'),
                      const SizedBox(height: 24),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Text(error!),
                        ),
                      if (client.auth.currentSession != null &&
                          !passwordSetup) ...[
                        Text(
                          client
                                      .auth
                                      .currentUser
                                      ?.userMetadata?['trackswift_owner_signup'] ==
                                  true
                              ? 'Finish setting up your organization.'
                              : 'This account has no active workspace access.',
                        ),
                        if (client
                                .auth
                                .currentUser
                                ?.userMetadata?['trackswift_owner_signup'] ==
                            true)
                          FilledButton(
                            onPressed: createWorkspace,
                            child: const Text('Set up organization'),
                          ),
                        TextButton(
                          onPressed: refresh,
                          child: const Text('Retry'),
                        ),
                        OutlinedButton(
                          onPressed: logout,
                          child: const Text('Sign out'),
                        ),
                      ] else ...[
                        FilledButton(
                          onPressed: login,
                          child: Text(
                            passwordSetup ? 'Set password' : 'Sign in',
                          ),
                        ),
                        if (!passwordSetup)
                          OutlinedButton(
                            onPressed: signup,
                            child: const Text('Create organization'),
                          ),
                        if (!passwordSetup)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'New here? Open the invitation email from your owner.',
                            ),
                          ),
                        if (!passwordSetup)
                          TextButton(
                            onPressed: recover,
                            child: const Text('Forgot password?'),
                          ),
                        if (!passwordSetup)
                          TextButton(
                            onPressed: verifyEmailCode,
                            child: const Text('Enter email code'),
                          ),
                        if (!passwordSetup)
                          TextButton(
                            onPressed: resendSignupCode,
                            child: const Text('Resend signup code'),
                          ),
                        if (passwordSetup)
                          TextButton(
                            onPressed: logout,
                            child: const Text('Cancel'),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
}
