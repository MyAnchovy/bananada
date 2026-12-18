import 'package:bananada/app.dart';
import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_map_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SupabaseClient? supabaseClient;
  if (AppEnv.isSupabaseConfigured) {
    try {
      await Supabase.initialize(
        url: AppEnv.supabaseUrl,
        publishableKey: AppEnv.supabasePublishableKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      supabaseClient = Supabase.instance.client;
    } catch (_) {
      // Fall back gracefully to local demo mode when cloud init is unavailable.
      supabaseClient = null;
    }
  }

  final mapRepository = DefaultMapRepository(
    remoteService: SupabaseMapService(client: supabaseClient),
  );
  final pointRepository = DefaultPointRepository(
    service: SupabasePointService(client: supabaseClient),
  );
  final authService = SupabaseAuthService(client: supabaseClient);
  final photoUploadService = DefaultPhotoUploadService();
  const locationService = GeolocatorLocationService();

  runApp(
    BananadaApp(
      mapRepository: mapRepository,
      pointRepository: pointRepository,
      authService: authService,
      photoUploadService: photoUploadService,
      locationService: locationService,
    ),
  );
}
