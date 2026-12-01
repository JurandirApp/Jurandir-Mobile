import 'package:flutter/material.dart';

/// Tela da parte da conta dividida (`/pagar/<code>`). Placeholder até a Task 6.
class SharePayScreen extends StatelessWidget {
  const SharePayScreen({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: Text(code)));
}
