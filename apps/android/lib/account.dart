part of 'main.dart';

extension Account on _CioState {
  String get email => db?.auth.currentUser?.email ?? '';
  Widget avatar() => IconButton(
    tooltip: 'Profile',
    onPressed: profile,
    icon: CircleAvatar(
      radius: 16,
      backgroundColor: p.green.withAlpha(26),
      child: text(
        name.isEmpty ? 'G' : name.characters.first.toUpperCase(),
        13,
        p.green,
      ),
    ),
  );
  void profile() {
    String v = name;
    sheet(
      'Profile',
      (set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(name, 20),
          text(email.isEmpty ? 'Local guest profile' : email, 13, p.sub),
          gap,
          TextFormField(
            initialValue: name,
            decoration: const InputDecoration(labelText: 'Display name'),
            onChanged: (s) => v = s.trim(),
          ),
          gap,
          FilledButton(
            onPressed: () async {
              if (v.isEmpty || v.length > 100) return;
              try {
                if (email.isEmpty) {
                  await prefs.setString('name', v);
                } else {
                  await saveProfile(v);
                }
                update(() => name = v);
                nav.currentState?.pop();
              } catch (_) {
                note('Profile update failed.');
              }
            },
            child: const Text('Save profile'),
          ),
          if (email.isEmpty)
            TextButton(
              onPressed: () {
                nav.currentState!.pop();
                account();
              },
              child: const Text('Login or sign up'),
            )
          else ...[
            TextButton(
              onPressed: () {
                nav.currentState!.pop();
                account(recover: true);
              },
              child: const Text('Change password'),
            ),
            TextButton(
              onPressed: () async {
                if (pushConfigured && prefs.getBool('push') == true)
                  await togglePush(false);
                await db!.auth.signOut();
                update(disconnect);
                nav.currentState!.pop();
              },
              child: const Text('Log out'),
            ),
          ],
        ],
      ),
    );
  }

  void policy(bool privacy) => sheet(
    privacy ? 'Privacy policy' : 'Terms & conditions',
    (_) => text(
      privacy
          ? 'Your preferences and alert history stay on this device. Signing in sends account and profile information to Supabase. Your authenticated market server manages Upstox credentials and stores recordings, alert rules and history. Account preferences sync to Supabase. Opting into Firebase sends a device registration token to Google.'
          : 'This preview is for information and testing. Sample prices and illustrative Greeks are simulated. Verify all market data with your broker before making decisions. No orders are placed.',
      14,
      p.sub,
      FontWeight.w500,
    ),
  );
  void account({bool recover = false}) {
    bool signup = false, hidden = true, busy = false;
    String address = email, password = '', message = '';
    const redirect = String.fromEnvironment(
      'AUTH_REDIRECT',
      defaultValue: 'com.tmtcio.app://auth-callback',
    );
    nav.currentState!.push(
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            Future<void> submit(String kind) async {
              if (busy || db == null) return;
              if (kind != 'google' &&
                  !recover &&
                  !RegExp(r'^[^@ ]+@[^@ ]+\.[^@ ]+$').hasMatch(address)) {
                set(() => message = 'Enter a valid email address.');
                return;
              }
              if (kind == 'submit' && password.length < 6) {
                set(() => message = 'Enter at least six characters.');
                return;
              }
              set(() {
                busy = true;
                message = '';
              });
              try {
                final auth = db!.auth;
                if (kind == 'google') {
                  await auth.signInWithOAuth(
                    OAuthProvider.google,
                    redirectTo: redirect,
                  );
                } else if (kind == 'forgot') {
                  await auth.resetPasswordForEmail(
                    address,
                    redirectTo: redirect,
                  );
                  message = 'Check your email for the reset link.';
                } else if (recover) {
                  await auth.updateUser(UserAttributes(password: password));
                } else if (signup) {
                  await auth.signUp(
                    email: address,
                    password: password,
                    emailRedirectTo: redirect,
                  );
                  message = 'Check your email to verify your account.';
                } else {
                  await auth.signInWithPassword(
                    email: address,
                    password: password,
                  );
                }
                if (kind == 'submit' &&
                    auth.currentSession != null &&
                    ctx.mounted) {
                  Navigator.pop(ctx);
                }
              } on AuthException catch (e) {
                message = e.message;
              } catch (_) {
                message = 'Unable to connect. Please try again.';
              }
              if (ctx.mounted) set(() => busy = false);
            }

            return Scaffold(
              appBar: AppBar(title: brand(p)),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    text(
                      recover
                          ? 'New password'
                          : signup
                          ? 'Create account'
                          : 'Welcome back',
                      24,
                    ),
                    gap,
                    if (db == null)
                      panel([
                        text('Account services unavailable', 15),
                        gap,
                        text(
                          'This build has no configured Supabase connection. Return to your guest workspace to explore sample data.',
                          14,
                          p.sub,
                        ),
                      ])
                    else ...[
                      if (!recover) ...[
                        segments(
                          ['Login', 'Sign up'],
                          signup ? 1 : 0,
                          (i) => set(() => signup = i == 1),
                        ),
                        gap,
                        TextFormField(
                          initialValue: email,
                          onChanged: (s) => address = s.trim(),
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Email'),
                        ),
                        gap,
                      ],
                      TextField(
                        obscureText: hidden,
                        onChanged: (s) => password = s,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          suffixIcon: IconButton(
                            tooltip: 'Show or hide password',
                            onPressed: () => set(() => hidden = !hidden),
                            icon: Icon(
                              hidden
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      gap,
                      if (message.isNotEmpty) text(message, 13, p.sub),
                      if (busy)
                        const LinearProgressIndicator()
                      else
                        FilledButton(
                          onPressed: () => submit('submit'),
                          child: Text(
                            recover
                                ? 'Update password'
                                : signup
                                ? 'Sign up'
                                : 'Login',
                          ),
                        ),
                      if (!recover) ...[
                        TextButton(
                          onPressed: () => submit('forgot'),
                          child: const Text('Forgot password?'),
                        ),
                        OutlinedButton(
                          onPressed: () => submit('google'),
                          child: const Text('Continue with Google'),
                        ),
                      ],
                    ],
                    TextButton(
                      onPressed: () => policy(true),
                      child: const Text('Privacy policy'),
                    ),
                    TextButton(
                      onPressed: () => policy(false),
                      child: const Text('Terms & conditions'),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> togglePush(bool v) async {
    try {
      await notifications(
        v,
        onAlert: (s) {
          note(s);
          syncAlerts();
        },
      );
      await prefs.setBool('push', v);
      update(() {});
      note(v ? 'Market updates enabled' : 'Notifications off');
    } catch (_) {
      note('Check notification permission and Firebase configuration.');
    }
  }

  Widget pushTile() => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: const Text('Market notifications'),
    subtitle: Text(
      pushConfigured ? 'Firebase market updates' : 'Firebase not configured',
    ),
    value: prefs.getBool('push') ?? false,
    onChanged: pushConfigured ? togglePush : null,
  );

  void access() async {
    await serviceStatus();
    if (!mounted) return;
    sheet(
      'Upstox market data',
      (_) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text(
            !configured
                ? origin.isEmpty
                      ? 'Market server not configured in this build.'
                      : 'Sign in to use market data.'
                : 'Service • $brokerStatus',
            14,
            p.sub,
          ),
          gap,
          if (configured)
            FilledButton(
              onPressed: () {
                nav.currentState!.pop();
                if (feed != null) {
                  update(disconnect);
                } else {
                  connect();
                }
              },
              child: Text(feed == null ? 'Connect' : 'Stop receiving quotes'),
            ),
          if (admin) ...[
            const Divider(),
            text('Administrator • Upstox', 16),
            gap,
            text(
              'Authorize the server in your browser. Broker secrets never enter this app.',
              12,
              p.sub,
            ),
            OutlinedButton(
              onPressed: authorize,
              child: const Text('Authorize or renew Upstox'),
            ),
            TextButton(
              onPressed: () async {
                try {
                  await requestApi('/admin/disconnect', {});
                  update(disconnect);
                  nav.currentState!.pop();
                } catch (_) {
                  note('Server disconnect failed');
                }
              },
              child: const Text('Disconnect server feed'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> settings() {
    Widget tile(
      IconData icon,
      String title,
      String value,
      VoidCallback onTap,
    ) => ListTile(
      leading: Icon(icon, size: 20),
      title: Text(title),
      subtitle: value.isEmpty ? null : Text(value),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: onTap,
    );
    Widget pref(
      IconData icon,
      String title,
      String key,
      List<String> labels,
      int current,
      ValueChanged<int> set,
    ) => tile(
      icon,
      title,
      labels[current],
      () => options(title, labels, current, (v) {
        prefs.setInt(key, v);
        persist();
        update(() => set(v));
      }),
    );
    return [
      panel([
        ListTile(
          leading: avatar(),
          title: Text(name),
          subtitle: Text(email.isEmpty ? 'Guest • Manage profile' : email),
          trailing: const Icon(Icons.chevron_right),
          onTap: profile,
        ),
        const Divider(),
        text('Appearance', 14),
        gap,
        segments(modes, theme, setTheme),
      ]),
      panel([
        text('Workspace', 12, p.sub),
        pref(
          Icons.tune,
          'Default index',
          'index',
          symbols,
          prefs.getInt('index') ?? 0,
          (i) {
            liveIndex = i;
            replayIndex = i;
          },
        ),
        pref(
          Icons.calendar_today_outlined,
          'Default expiry',
          'expiry',
          ['Nearest', 'Next'],
          prefs.getInt('expiry') ?? 0,
          changeExp,
        ),
        tile(
          Icons.percent,
          'PCR scope',
          full ? 'Full chain' : 'ATM ±5',
          () =>
              options('PCR scope', ['ATM ±5', 'Full chain'], full ? 1 : 0, (i) {
                update(() => full = i == 1);
                prefs.setBool('full', full);
                persist();
              }),
        ),
        pref(
          Icons.show_chart,
          'Chart style',
          'chart',
          ['Line', 'Candles'],
          chartType,
          (i) => chartType = i,
        ),
        tile(Icons.history, 'Replay speed', '${speeds[speed]}×', speedPicker),
      ]),
      panel([
        tile(
          Icons.sensors,
          'Upstox',
          feed == null
              ? 'Offline • Sample mode'
              : '${live.length} chains • ${quotes.length} spot feeds',
          access,
        ),
        pushTile(),
      ]),
      panel([
        tile(Icons.lock_outline, 'Privacy policy', '', () => policy(true)),
        tile(
          Icons.article_outlined,
          'Terms & conditions',
          '',
          () => policy(false),
        ),
        tile(
          Icons.info_outline,
          'About TMT CIO',
          'Version 1.2.0',
          () => sheet(
            'TMT CIO',
            (_) => text(
              'Market Intelligence • Android 1.2.0\nCIO = 100 × (put Δ − call Δ) / max(|put Δ|, |call Δ|). Based on ATM ±5.',
            ),
          ),
        ),
        tile(Icons.restart_alt, 'Restart introduction', '', () {
          prefs.setBool('ready', false);
          update(() {
            intro = true;
            tab = 0;
          });
        }),
      ]),
    ];
  }
}
