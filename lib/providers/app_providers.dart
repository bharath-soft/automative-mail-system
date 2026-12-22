import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_services.dart';

/// Overridden in [ProviderScope] by [AutomatedMailApp] with the real or
/// in-memory service container.
final Provider<AppServices> appServicesProvider = Provider<AppServices>(
  (Ref ref) => throw StateError('appServicesProvider must be overridden'),
);
