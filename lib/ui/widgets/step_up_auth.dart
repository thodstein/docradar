import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/scope.dart';

/// Step-up confirmation for dangerous actions (E1/E4): tries Class 3
/// biometrics first when enabled, then always offers the master password.
/// Returns true only after a successful check.
Future<bool> requestStepUp(
  BuildContext context, {
  required String reason,
  String title = 'Подтверждение действия',
  String? message,
}) async {
  final controller = AppScope.read(context);
  if (controller.biometricsEnabled) {
    final ok = await controller.confirmStepUp(reason);
    if (ok) return true;
  }
  if (!context.mounted) return false;
  final password = await _askMasterPassword(
    context,
    title: title,
    message: message,
    controller: controller,
  );
  return password != null;
}

/// Asks for the master password and verifies it before closing the dialog.
/// Returns the verified password text or null when cancelled.
Future<String?> requestMasterPassword(
  BuildContext context, {
  String title = 'Мастер-пароль',
  String? message,
  bool verify = true,
}) {
  return _askMasterPassword(
    context,
    title: title,
    message: message,
    controller: AppScope.read(context),
    verify: verify,
  );
}

Future<String?> _askMasterPassword(
  BuildContext context, {
  required String title,
  required String? message,
  required AppController controller,
  bool verify = true,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MasterPasswordDialog(
      title: title,
      message: message,
      controller: controller,
      verify: verify,
    ),
  );
}

class _MasterPasswordDialog extends StatefulWidget {
  const _MasterPasswordDialog({
    required this.title,
    required this.message,
    required this.controller,
    required this.verify,
  });

  final String title;
  final String? message;
  final AppController controller;
  final bool verify;

  @override
  State<_MasterPasswordDialog> createState() => _MasterPasswordDialogState();
}

class _MasterPasswordDialogState extends State<_MasterPasswordDialog> {
  final _text = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final value = _text.text;
    if (value.isEmpty) {
      setState(() => _error = 'Введите мастер-пароль.');
      return;
    }
    if (!widget.verify) {
      Navigator.pop(context, value);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.controller.verifyMasterPassword(value);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, value);
    } else {
      setState(() {
        _busy = false;
        _error = 'Неверный мастер-пароль.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.message != null && widget.message!.isNotEmpty) ...[
                Text(widget.message!),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _text,
                obscureText: true,
                autofocus: true,
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Мастер-пароль',
                  errorText: _error,
                  prefixIcon: const Icon(Icons.password_rounded, size: 19),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(_busy ? 'Проверка…' : 'Подтвердить'),
        ),
      ],
    );
  }
}
