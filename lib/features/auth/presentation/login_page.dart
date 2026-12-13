import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/storage/app_storage.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_widgets.dart';
import '../data/mock_auth_repository.dart';
import '../domain/entities/app_user.dart';
import '../providers/auth_providers.dart';
import '../providers/auth_state.dart';

/// 账号密码登录。
///
/// 登录成功后不在此处跳转：由路由守卫根据 [authProvider] 状态统一重定向。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _accountController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();

  bool _obscurePassword = true;
  bool _rememberAccount = false;

  @override
  void initState() {
    super.initState();
    final String? remembered = ref
        .read(settingsStoreProvider)
        .rememberedAccount;
    if (remembered != null && remembered.isNotEmpty) {
      _accountController.text = remembered;
      _rememberAccount = true;
    }
  }

  @override
  void dispose() {
    _accountController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    final String account = _accountController.text.trim();
    final bool ok = await ref
        .read(authProvider.notifier)
        .login(account: account, password: _passwordController.text);

    if (!mounted) return;

    if (!ok) {
      final String? message = ref.read(authProvider).errorMessage;
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }

    // 记住账号：只存账号，不存密码
    ref.read(settingsStoreProvider).rememberedAccount = _rememberAccount
        ? account
        : null;
  }

  void _fillDemo(DemoAccount demo) {
    setState(() {
      _accountController.text = demo.account;
      _passwordController.text = demo.password;
    });
    ref.read(authProvider.notifier).clearError();
  }

  void _showForgotPassword() {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('忘记密码'),
        content: const Text('App 不提供自助改密。请联系所属运维管理员或平台值班人员，由后台重置后使用新密码登录。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('我知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AuthState auth = ref.watch(authProvider);
    final ThemeData theme = Theme.of(context);
    final double topInset = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // 登录页顶部是深色渐变，状态栏图标必须用亮色，否则看不清
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusScope.of(context).unfocus(),
          child: Stack(
            children: <Widget>[
              // 品牌渐变底
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: 300 + topInset,
                  decoration: const BoxDecoration(
                    gradient: AppColors.brandGradient,
                  ),
                ),
              ),
              // 渐变底部柔化：避免硬边横切过登录卡片
              Positioned(
                top: 186 + topInset,
                left: 0,
                right: 0,
                child: Container(
                  height: 132,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        theme.scaffoldBackgroundColor.withValues(alpha: 0),
                        theme.scaffoldBackgroundColor,
                      ],
                    ),
                  ),
                ),
              ),
              // 装饰光斑（视觉锚点，非语义色）
              Positioned(
                top: -70,
                right: -50,
                child: Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.05),
                  ),
                ),
              ),
              Positioned(
                top: 120,
                left: -60,
                child: Container(
                  width: 160,
                  height: 160,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.accent.withValues(alpha: 0.16),
                  ),
                ),
              ),
              SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 36, 18, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildBrand(),
                      const SizedBox(height: 30),
                      _buildFormCard(auth),
                      if (AppConfig.useMockApi) ...<Widget>[
                        const SizedBox(height: 14),
                        _buildDemoHint(),
                      ],
                      const SizedBox(height: 26),
                      _buildFooter(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBrand() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
          ),
          child: const Icon(
            Icons.water_drop_outlined,
            color: Colors.white,
            size: 28,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          AppConfig.appName,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w600,
            letterSpacing: 2,
            height: 1.2,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          AppConfig.appSlogan,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            letterSpacing: 0.6,
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
      ],
    );
  }

  Widget _buildFormCard(AuthState auth) {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppTheme.borderRadius,
        border: Border.all(color: theme.colorScheme.outline),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1210243D),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('账号登录', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text('使用运维账号登录，站点工单与提醒将同步到本机', style: theme.textTheme.bodySmall),
              const SizedBox(height: 20),
              AppTextField(
                controller: _accountController,
                hintText: '请输入运维账号',
                prefixIcon: Icons.person_outline,
                textInputAction: TextInputAction.next,
                autofillHints: const <String>[AutofillHints.username],
                validator: Validators.account,
                onChanged: (_) => ref.read(authProvider.notifier).clearError(),
                onSubmitted: (_) => _passwordFocus.requestFocus(),
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _passwordController,
                focusNode: _passwordFocus,
                hintText: '请输入登录密码',
                prefixIcon: Icons.lock_outline,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const <String>[AutofillHints.password],
                validator: Validators.password,
                onChanged: (_) => ref.read(authProvider.notifier).clearError(),
                onSubmitted: (_) => _submit(),
                suffix: IconButton(
                  tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 19,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Checkbox(
                    value: _rememberAccount,
                    onChanged: (bool? value) =>
                        setState(() => _rememberAccount = value ?? false),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () =>
                        setState(() => _rememberAccount = !_rememberAccount),
                    child: Text(
                      '记住账号',
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _showForgotPassword,
                    child: const Text('忘记密码'),
                  ),
                ],
              ),
              if (auth.errorMessage != null) ...<Widget>[
                const SizedBox(height: 6),
                _ErrorBanner(message: auth.errorMessage!),
              ],
              const SizedBox(height: 16),
              AppPrimaryButton(
                label: '登 录',
                loading: auth.isSubmitting,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDemoHint() {
    final ThemeData theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: AppTheme.borderRadius,
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.science_outlined,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text('演示账号（点击自动填充）', style: theme.textTheme.labelSmall),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final DemoAccount demo in MockAuthRepository.demoAccounts)
                _DemoAccountChip(demo: demo, onTap: () => _fillDemo(demo)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    final ThemeData theme = Theme.of(context);

    return Column(
      children: <Widget>[
        Text('版本 v${AppConfig.version}', style: theme.textTheme.labelSmall),
        if (kDebugMode) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '接口地址 ${AppConfig.apiBaseUrl}',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall!.copyWith(fontSize: 10),
          ),
        ],
      ],
    );
  }
}

class _DemoAccountChip extends StatelessWidget {
  const _DemoAccountChip({required this.demo, required this.onTap});

  final DemoAccount demo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isAdmin = demo.user.isAdmin;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(100),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
            color: theme.colorScheme.primary.withValues(alpha: 0.18),
          ),
        ),
        child: Text(
          '${isAdmin ? '管理员' : '运维'} ${demo.account}',
          style: theme.textTheme.labelSmall!.copyWith(
            color: theme.colorScheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: AppTheme.borderRadius,
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline, size: 15, color: AppColors.danger),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
