import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nat_player/core/models/jellyfin_models.dart';
import 'package:nat_player/core/models/seerr_models.dart';
import 'package:nat_player/core/models/server_config.dart';
import 'package:nat_player/core/services/update_service.dart';
import 'package:nat_player/features/auth/login_screen.dart';

void main() {
  test('JellyfinItem extracts 4K, DV, and Atmos quality badges', () {
    final item = JellyfinItem.fromJson({
      'Id': 'movie-1',
      'Name': 'Dune: Part Two',
      'Type': 'Movie',
      'ProductionYear': 2024,
      'MediaSources': [
        {
          'Id': 'src-1',
          'MediaStreams': [
            {
              'Index': 0,
              'Type': 'Video',
              'Width': 3840,
              'Height': 2160,
              'VideoRangeType': 'DOVIWithHDR10',
            },
            {
              'Index': 1,
              'Type': 'Audio',
              'DisplayTitle': 'English TrueHD Atmos 7.1',
              'Channels': 8,
              'IsDefault': true,
            },
          ],
        },
      ],
    });

    expect(item.qualityBadges, containsAll(['4K', 'DV', 'ATMOS']));
  });

  test('SeerrMediaItem maps availability status and jellyfinMediaId', () {
    final item = SeerrMediaItem.fromJson({
      'id': 693134,
      'mediaType': 'movie',
      'title': 'Dune: Part Two',
      'releaseDate': '2024-02-27',
      'mediaInfo': {
        'status': 5,
        'jellyfinMediaId': 'jf-abc-123',
      },
    });

    expect(item.status, SeerrMediaStatus.available);
    expect(item.status.isPlayable, isTrue);
    expect(item.jellyfinMediaId, 'jf-abc-123');
    expect(item.year, '2024');
  });

  test('ServerConfig round-trips JSON serialization', () {
    const config = ServerConfig(
      jellyfinUrl: 'https://jf.example.com/',
      jellyfinAccessToken: 'tok-123',
      jellyfinUserId: 'user-1',
      jellyfinUsername: 'charlie',
      deviceId: 'dev-1',
      seerrUrl: 'https://seerr.example.com/',
      seerrApiKey: 'key-xyz',
    );

    final decoded = ServerConfig.decode(config.encode());
    expect(decoded, isNotNull);
    expect(decoded!.normalizedJellyfinUrl, 'https://jf.example.com');
    expect(decoded.normalizedSeerrUrl, 'https://seerr.example.com');
    expect(decoded.isJellyfinConnected, isTrue);
    expect(decoded.isSeerrConfigured, isTrue);
  });

  testWidgets('LoginScreen renders NAT Player branding and sign-in actions',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LoginScreen()),
      ),
    );

    expect(find.text('NAT Player'), findsOneWidget);
    expect(find.text('Connect & Sign In'), findsOneWidget);
    expect(find.text('Sign in with Quick Connect'), findsOneWidget);
  });

  test('UpdateService compares semver and build numbers accurately', () {
    expect(
      UpdateService.isNewerVersion(
        currentVersion: '1.0.0',
        currentBuild: 2,
        latestVersion: '1.0.0',
        latestBuild: 3,
      ),
      isTrue,
    );
    expect(
      UpdateService.isNewerVersion(
        currentVersion: '1.0.0',
        currentBuild: 3,
        latestVersion: '1.0.0',
        latestBuild: 3,
      ),
      isFalse,
    );
    expect(
      UpdateService.isNewerVersion(
        currentVersion: '1.0.0',
        currentBuild: 10,
        latestVersion: '1.1.0',
        latestBuild: 1,
      ),
      isTrue,
    );
  });
}
