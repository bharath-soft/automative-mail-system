
import 'package:google_sign_in/google_sign_in.dart';

class GoogleAuthService {
  static const String webClientId =
      '300985842173-b9ftkmll9f7u7906mjjfot4tv0jrvh24.apps.googleusercontent.com';

  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;

    await _googleSignIn.initialize(
      serverClientId: webClientId,
    );

    _initialized = true;
  }

  Future<GoogleSignInAccount?> signIn() async {
    await initialize();

    if (!_googleSignIn.supportsAuthenticate()) {
      throw UnsupportedError(
        'Google authentication is not supported on this platform.',
      );
    }

    return await _googleSignIn.authenticate();
  }

  Future<void> signOut() async {
    await initialize();
    await _googleSignIn.signOut();
  }
}
