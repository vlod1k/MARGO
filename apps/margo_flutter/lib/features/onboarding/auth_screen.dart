import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/widgets.dart';
import '../../data/repository.dart';
import '../../sync/controller.dart';
import 'account_access_dialog.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(text: 'Исследователь');
  bool register = false, busy = false, hidden = true;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .authenticate(
            email.text,
            password.text,
            name: register ? name.text : null,
          );
      if (mounted) {
        final completed =
            ref.read(sessionProvider).asData?.value.profile?['onboarded'] ==
            true;
        context.go(completed ? '/' : '/onboarding');
      }
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> tryDemo() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).enterDemo();
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Scaffold's available height shrinks when the keyboard opens. Changing
    // Row/Column at that point recreates the fields and dismisses the keyboard.
    // Use the full viewport for layout decisions; let the scroll view resize.
    final compactHeight = MediaQuery.sizeOf(context).height <= 520;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) => Row(
            children: [
              Expanded(
                flex: 3,
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(
                      size.maxWidth <= 360 || compactHeight ? 16 : 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 470),
                      child: Card(
                        margin: EdgeInsets.zero,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff283641)
                            : const Color(0xfff2ede1),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(
                            size.maxWidth <= 360 || compactHeight ? 16 : 26,
                          ),
                          child: Form(
                            key: form,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Brand(compact: true),
                                const SizedBox(height: 8),
                                Text(
                                  register ? 'Создать аккаунт' : 'Вход в MARGO',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineLarge,
                                ),
                                const SizedBox(height: 16),
                                if (ref
                                        .watch(sessionProvider)
                                        .asData
                                        ?.value
                                        .message !=
                                    null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Text(
                                      ref
                                          .watch(sessionProvider)
                                          .asData!
                                          .value
                                          .message!,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                if (register) ...[
                                  TextFormField(
                                    controller: name,
                                    decoration: const InputDecoration(
                                      labelText: 'Ваше имя',
                                    ),
                                    validator: (v) =>
                                        v == null || v.trim().isEmpty
                                        ? 'Укажите имя'
                                        : null,
                                  ),
                                  const SizedBox(height: 17),
                                ],
                                LayoutBuilder(
                                  builder: (context, fields) {
                                    final emailField = TextFormField(
                                      controller: email,
                                      keyboardType: TextInputType.emailAddress,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      decoration: const InputDecoration(
                                        labelText: 'Электронная почта',
                                        floatingLabelBehavior:
                                            FloatingLabelBehavior.always,
                                      ),
                                      validator: (v) =>
                                          v == null || !v.contains('@')
                                          ? 'Проверьте email'
                                          : null,
                                    );
                                    final passwordField = TextFormField(
                                      controller: password,
                                      obscureText: hidden,
                                      autofillHints: [
                                        register
                                            ? AutofillHints.newPassword
                                            : AutofillHints.password,
                                      ],
                                      decoration: InputDecoration(
                                        labelText: 'Пароль',
                                        floatingLabelBehavior:
                                            FloatingLabelBehavior.always,
                                        helperText: register
                                            ? 'Не менее 8 символов'
                                            : null,
                                        suffixIcon: IconButton(
                                          tooltip: hidden
                                              ? 'Показать пароль'
                                              : 'Скрыть пароль',
                                          onPressed: () =>
                                              setState(() => hidden = !hidden),
                                          icon: Icon(
                                            hidden
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                          ),
                                        ),
                                      ),
                                      validator: (v) => (v?.length ?? 0) < 8
                                          ? 'Не менее 8 символов'
                                          : null,
                                      onFieldSubmitted: (_) => submit(),
                                    );
                                    if (compactHeight &&
                                        fields.maxWidth >= 340) {
                                      return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(child: emailField),
                                          const SizedBox(width: 12),
                                          Expanded(child: passwordField),
                                        ],
                                      );
                                    }
                                    return Column(
                                      children: [
                                        emailField,
                                        const SizedBox(height: 16),
                                        passwordField,
                                      ],
                                    );
                                  },
                                ),
                                if (error != null)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 14,
                                    ),
                                    child: Text(
                                      error!,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 20),
                                LayoutBuilder(
                                  builder: (context, actions) {
                                    final signIn = SizedBox(
                                      width: double.infinity,
                                      child: FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? const Color(0xffe3c794)
                                              : const Color(0xff192638),
                                          foregroundColor:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? const Color(0xff172e2a)
                                              : Colors.white,
                                        ),
                                        onPressed: busy ? null : submit,
                                        child: busy
                                            ? const SizedBox(
                                                height: 20,
                                                width: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : Text(
                                                register
                                                    ? 'Создать аккаунт'
                                                    : 'Войти',
                                              ),
                                      ),
                                    );
                                    final demo = SizedBox(
                                      width: double.infinity,
                                      child: OutlinedButton(
                                        onPressed: busy ? null : tryDemo,
                                        child: const Text(
                                          'Попробовать без аккаунта',
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    );
                                    if (actions.maxWidth >= 365 &&
                                        MediaQuery.textScalerOf(context)
                                                .scale(14) <
                                            18) {
                                      return Row(
                                        children: [
                                          Expanded(child: signIn),
                                          const SizedBox(width: 8),
                                          Expanded(flex: 2, child: demo),
                                        ],
                                      );
                                    }
                                    return Column(
                                      children: [
                                        signIn,
                                        const SizedBox(height: 8),
                                        demo,
                                      ],
                                    );
                                  },
                                ),
                                if (!register)
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => showDialog<void>(
                                            context: context,
                                            barrierDismissible: false,
                                            builder: (_) =>
                                                const AccountAccessDialog(),
                                          ),
                                    child: const Text('Забыли пароль?'),
                                  ),
                                const SizedBox(height: 17),
                                Center(
                                  child: TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => setState(() {
                                            register = !register;
                                            error = null;
                                          }),
                                    child: Text(
                                      register
                                          ? 'Уже есть аккаунт? Войти'
                                          : 'Первое открытие? Создать аккаунт',
                                    ),
                                  ),
                                ),
                                if (size.maxWidth < 760)
                                  const SizedBox(
                                    height: 90,
                                    width: double.infinity,
                                    child: _PaperLayers(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (size.maxWidth >= 760)
                const Expanded(flex: 2, child: _PaperLayers()),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaperLayers extends StatelessWidget {
  const _PaperLayers();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.expand(
      child: CustomPaint(
        painter: _OrbitalPaper(Theme.of(context).brightness == Brightness.dark),
        child: const Center(
          child: SizedBox(
            width: 45,
            height: 55,
            child: CustomPaint(painter: CrownPainter()),
          ),
        ),
      ),
    ),
  );
}

class _OrbitalPaper extends CustomPainter {
  const _OrbitalPaper(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final edge = 5.0 + i * 11;
      final cut = Path()
        ..moveTo(edge, size.height * .12)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(edge + 16, size.height)
        ..close();
      canvas.drawPath(
        cut,
        Paint()
          ..color = [
            dark ? const Color(0xff34444c) : const Color(0xffe3daca),
            dark ? const Color(0xff283641) : const Color(0xffbdad95),
            dark ? const Color(0xff111b2a) : const Color(0xff172436),
          ][i],
      );
    }
    final radius = size.shortestSide * .44;
    final pen = Paint()
      ..color = const Color(0xffba9b5d)
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-.32);
    for (final scale in [.52, .77, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: radius * 2 * scale,
          height: radius * scale,
        ),
        pen,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbitalPaper oldDelegate) => oldDelegate.dark != dark;
}
