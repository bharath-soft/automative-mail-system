
import 'package:flutter/material.dart';
import '../services/google_auth_service.dart';

class GoogleConnectScreen extends StatefulWidget {
  const GoogleConnectScreen({super.key});

  @override
  State<GoogleConnectScreen> createState() =>
      _GoogleConnectScreenState();
}

class _GoogleConnectScreenState
    extends State<GoogleConnectScreen> {
  final GoogleAuthService _authService = GoogleAuthService();

  String? email;
  bool loading = false;
  String? errorMessage;

  Future<void> connectGoogle() async {
    setState(() {
      loading = true;
      errorMessage = null;
    });

    try {
      final account = await _authService.signIn();

      if (!mounted) return;

      setState(() {
        email = account?.email;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> disconnectGoogle() async {
    await _authService.signOut();

    if (!mounted) return;

    setState(() {
      email = null;
      errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connect Gmail'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.mark_email_read_rounded,
                size: 80,
                color: Colors.blue,
              ),
              const SizedBox(height: 20),
              const Text(
                'Automated Mail System',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (email == null) ...[
                const Text(
                  'Connect your Google account to get started.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: loading ? null : connectGoogle,
                  icon: const Icon(Icons.login),
                  label: Text(
                    loading ? 'Connecting...' : 'Connect Gmail',
                  ),
                ),
              ] else ...[
                const Icon(
                  Icons.check_circle,
                  color: Colors.green,
                  size: 35,
                ),
                const SizedBox(height: 12),
                const Text('Google account connected'),
                const SizedBox(height: 8),
                Text(email!),
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: disconnectGoogle,
                  child: const Text('Disconnect'),
                ),
              ],
              if (errorMessage != null) ...[
                const SizedBox(height: 16),
                Text(
                  errorMessage!,
                  style: const TextStyle(color: Colors.red),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
