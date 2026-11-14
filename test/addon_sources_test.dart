import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:aurabeat/sources/models/addon_source_model.dart';
import 'package:aurabeat/sources/services/addon_discovery_service.dart';
import 'package:aurabeat/sources/addon_source_registry.dart';

void main() {
  group('AuraBeat Add-on Source Ecosystem Tests', () {
    test('1. Registry initializes with exactly 6 default sources', () async {
      final registry = AddonSourceRegistry.instance;
      await registry.initialize();

      final defaultSources = registry.defaultSources;
      expect(defaultSources.length, 6);

      final names = defaultSources.map((s) => s.name).toList();
      expect(names.contains('Heisenberg'), isTrue);
      expect(names.contains('LastBabe'), isTrue);
      expect(names.contains('ElJohnzC Mono'), isTrue);
      expect(names.contains('ElJohnzC Add-on'), isTrue);
      expect(names.contains('BitChord Hi-Res Add-on'), isTrue);
      expect(names.contains('Confih Hi-Res'), isTrue);
    });

    test('2. BitChord Configh (Source 6) has correct permanent ID, URL, and manifest', () async {
      final registry = AddonSourceRegistry.instance;
      await registry.initialize();

      final confih = registry.getSourceById('app.bitchord.confih');
      expect(confih, isNotNull);
      expect(confih!.url, 'https://bitchord.confih.tech');
      expect(confih.manifestUrl, 'https://bitchord.confih.tech/manifest.json');
      expect(confih.version, '2.0.0');
      expect(confih.isDefault, isTrue);
      expect(confih.bitchordAuth, isTrue);
      expect(confih.requiresAuth, isTrue);
      expect(confih.resources, contains('search'));
      expect(confih.resources, contains('stream'));
    });

    test('3. Duplicate prevention refuses existing URLs and IDs', () async {
      final registry = AddonSourceRegistry.instance;
      await registry.initialize();

      // Duplicate by ID
      final duplicateId = AddonSourceConfig(
        id: 'app.bitchord.confih',
        name: 'Duplicate Confih',
        url: 'https://bitchord-alt.confih.tech',
        manifestUrl: 'https://bitchord-alt.confih.tech/manifest.json',
        version: '2.0.0',
      );
      expect(registry.addSource(duplicateId), isFalse);

      // Duplicate by canonical URL
      final duplicateUrl = AddonSourceConfig(
        id: 'new.bitchord.custom',
        name: 'Another Confih',
        url: 'https://bitchord.confih.tech/',
        manifestUrl: 'https://bitchord.confih.tech/manifest.json',
        version: '2.0.0',
      );
      expect(registry.addSource(duplicateUrl), isFalse);
    });

    test('4. Independent enable/disable state toggling', () async {
      final registry = AddonSourceRegistry.instance;
      await registry.initialize();

      final confihId = 'app.bitchord.confih';
      expect(registry.getSourceById(confihId)!.isEnabled, isTrue);

      // Disable Confih
      registry.setEnabled(confihId, false);
      expect(registry.getSourceById(confihId)!.isEnabled, isFalse);

      // Verify other sources are still enabled
      expect(registry.getSourceById('source.builtin.heisenberg')!.isEnabled, isTrue);
      expect(registry.getSourceById('source.builtin.lastbabe')!.isEnabled, isTrue);

      // Re-enable Confih
      registry.setEnabled(confihId, true);
      expect(registry.getSourceById(confihId)!.isEnabled, isTrue);
    });

    test('5. AddonDiscoveryService correctly parses remote manifest and handles bitchordAuth', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/manifest.json') {
          return http.Response(
            jsonEncode({
              'id': 'app.bitchord.confih',
              'name': 'Confih Hi-Res',
              'version': '2.0.0',
              'resources': ['search', 'stream'],
              'allowDownloads': 1,
              'checkValidLossless': 1,
              'bitchordAuth': true,
              'settings': [
                {
                  'key': 'quality',
                  'type': 'select',
                  'label': 'Audio quality',
                  'default': 'max',
                  'options': [
                    {'value': 'max', 'label': 'Hi-Res & Dolby Atmos (24-bit / 192 kHz FLAC)'},
                    {'value': 'lossless', 'label': 'CD Lossless (16-bit / 44.1 kHz FLAC)'},
                  ],
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path == '/') {
          return http.Response(
            jsonEncode({
              'addon': 'Confih Hi-Res',
              'version': '2.0.0',
              'manifest': '/manifest.json',
              'resources': ['search', 'stream'],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.startsWith('/search')) {
          return http.Response(
            jsonEncode({'error': 'bitchord_auth', 'code': 'missing'}),
            401,
            headers: {
              'www-authenticate': 'BitChord realm="bitchord-addons", error="missing"',
              'content-type': 'application/json',
            },
          );
        }
        return http.Response('Not Found', 404);
      });

      final discovery = AddonDiscoveryService(client: mockClient);
      final inspected = await discovery.inspectSource('https://bitchord.confih.tech');

      expect(inspected.id, 'app.bitchord.confih');
      expect(inspected.name, 'Confih Hi-Res');
      expect(inspected.version, '2.0.0');
      expect(inspected.bitchordAuth, isTrue);
      expect(inspected.requiresAuth, isTrue);
      expect(inspected.authRealm, contains('bitchord-addons'));
      expect(inspected.status, AddonConnectionStatus.authRequired);
      expect(inspected.qualityTiers.first, contains('Hi-Res & Dolby Atmos'));
    });

    test('6. Offline resilience preserves last valid configuration', () async {
      final offlineClient = MockClient((request) async {
        throw Exception('Connection refused / offline');
      });

      final discovery = AddonDiscoveryService(client: offlineClient);
      final registry = AddonSourceRegistry.withDiscovery(discovery);
      await registry.initialize();

      // Confih is present
      final before = registry.getSourceById('app.bitchord.confih');
      expect(before, isNotNull);
      final originalName = before!.name;

      // Refresh while offline
      final refreshed = await registry.refreshSource('app.bitchord.confih');
      expect(refreshed, isNotNull);
      expect(refreshed!.status, AddonConnectionStatus.offline);
      expect(refreshed.name, originalName);
      expect(refreshed.url, 'https://bitchord.confih.tech');
    });
  });
}
