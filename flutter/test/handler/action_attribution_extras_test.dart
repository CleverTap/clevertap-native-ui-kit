import 'package:clevertap_native_display/clevertap_native_display.dart';
import 'package:clevertap_native_display/src/internal/nd_sdk_version.dart';
import 'package:flutter_test/flutter_test.dart';

// Mirrors android/sdk .../handler/ActionAttributionExtrasTest.kt and the iOS
// equivalent — the flattening keys must match key-for-key for dashboard parity.
void main() {
  group('ActionAttributionExtras.from', () {
    test('null action returns empty map', () {
      expect(ActionAttributionExtras.from(null), isEmpty);
    });

    test('open_url emits url and browser flag and spreads metadata', () {
      final action = NDAction.fromJson(const {
        'type': 'open_url',
        'url': 'https://example.com',
        'openInBrowser': true,
        'metadata': {'wzrk_c2a': 'Buy Now'},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['action_type'], 'open_url');
      expect(extras['action_url'], 'https://example.com');
      expect(extras['action_open_in_browser'], true);
      expect(extras['wzrk_c2a'], 'Buy Now');
    });

    test('custom spreads JsonObject value entries verbatim', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'kv',
        'value': {'sku': 'SKU-123', 'qty': 2},
        'metadata': {'campaign': 'summer', 'tier': 'gold'},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['action_type'], 'custom');
      expect(extras['action_key'], 'kv');
      expect(extras.containsKey('action_value'), isFalse);
      expect(extras['sku'], 'SKU-123');
      expect(extras['qty'], 2);
      // metadata entries spread verbatim alongside value entries
      expect(extras['campaign'], 'summer');
      expect(extras['tier'], 'gold');
    });

    test('custom metadata wins on key collision with value entries', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'kv',
        'value': {'user_id': 'from-value', 'only_in_value': 'v'},
        'metadata': {'user_id': 'from-meta', 'only_in_meta': 'm'},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['user_id'], 'from-meta');
      expect(extras['only_in_value'], 'v');
      expect(extras['only_in_meta'], 'm');
    });

    test('custom with empty JsonObject value emits no spread entries', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'kv',
        'value': <String, dynamic>{},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras.containsKey('action_value'), isFalse);
      expect(extras.keys.toSet(), {'action_type', 'action_key'});
    });

    test('custom scalar value round-trips as native type under action_value', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'amount',
        'value': 42,
      });
      final extras = ActionAttributionExtras.from(action);
      expect(extras['action_value'], 42);
    });

    test('custom serializes non-map value collections to JSON string', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'list',
        'value': [1, 2, 3],
      });
      final extras = ActionAttributionExtras.from(action);
      expect(extras['action_value'], '[1,2,3]');
    });

    test('custom metadata spreads BE-injected wzrk attribution fields', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'kv',
        'value': <String, dynamic>{},
        'metadata': {
          'wzrk_element_id': 'btn_hero',
          'wzrk_c2a': 'Buy Now',
          'wzrk_act': 'click',
        },
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['wzrk_element_id'], 'btn_hero');
      expect(extras['wzrk_c2a'], 'Buy Now');
      expect(extras['wzrk_act'], 'click');
    });

    test('navigate emits destination and spreads params', () {
      final action = NDAction.fromJson(const {
        'type': 'navigate',
        'destination': 'profile',
        'params': {'user_id': 'u-1'},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['action_type'], 'navigate');
      expect(extras['action_destination'], 'profile');
      expect(extras['user_id'], 'u-1');
    });

    test('event emits name and spreads properties as scalars', () {
      final action = NDAction.fromJson(const {
        'type': 'event',
        'eventName': 'Banner Tapped',
        'properties': {'position': 3, 'is_hero': true},
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['action_type'], 'event');
      expect(extras['action_event_name'], 'Banner Tapped');
      expect(extras['position'], 3);
      expect(extras['is_hero'], true);
    });

    test('composite emits count and mode', () {
      final action = NDAction.fromJson(const {
        'type': 'composite',
        'executionMode': 'parallel',
        'actions': [
          {'type': 'open_url', 'url': 'https://a'},
          {'type': 'navigate', 'destination': 'home'},
        ],
      });
      final extras = ActionAttributionExtras.from(action);

      expect(extras['action_type'], 'composite');
      expect(extras['action_count'], 2);
      expect(extras['action_mode'], 'parallel');
    });

    test('client never injects wzrk_ keys — only present when in metadata', () {
      final action = NDAction.fromJson(const {
        'type': 'open_url',
        'url': 'https://example.com',
      });
      final extras = ActionAttributionExtras.from(action);
      expect(extras.keys.any((k) => k.startsWith('wzrk_')), isFalse);
    });
  });

  group('ActionAttributionExtras.sanitize', () {
    test('null input returns only the ND lib version stamp', () {
      final out = ActionAttributionExtras.sanitize(null);
      expect(out['nd_lib_v_name'], NDSdkVersion.name);
      expect(out['nd_lib_v_code'], NDSdkVersion.code);
      expect(out.keys.toSet(), {'nd_lib_v_name', 'nd_lib_v_code'});
    });

    test('empty input returns only the ND lib version stamp', () {
      final out = ActionAttributionExtras.sanitize(const {});
      expect(out.keys.toSet(), {'nd_lib_v_name', 'nd_lib_v_code'});
    });

    test('keeps scalars/collections and drops nulls and empty keys', () {
      final out = ActionAttributionExtras.sanitize({
        's': 'x',
        'i': 1,
        'b': true,
        'n': null,
        '': 'ignored',
        'arr': [1, 2, 3],
        'obj': {'k': 'v'},
      });

      expect(out['s'], 'x');
      expect(out['i'], 1);
      expect(out['b'], true);
      expect(out.containsKey('n'), isFalse);
      expect(out.containsKey(''), isFalse);
      expect(out['arr'], [1, 2, 3]);
      expect(out['obj'], {'k': 'v'});
      expect(out['nd_lib_v_name'], NDSdkVersion.name);
      expect(out['nd_lib_v_code'], NDSdkVersion.code);
    });

    test('does not overwrite caller-supplied version keys', () {
      final out = ActionAttributionExtras.sanitize({
        'nd_lib_v_name': 'caller-wins',
        'nd_lib_v_code': 999999,
      });
      expect(out['nd_lib_v_name'], 'caller-wins');
      expect(out['nd_lib_v_code'], 999999);
    });
  });

  group('ActionAttributionExtras.versionStamp', () {
    test('returns exactly the ND lib version keys', () {
      final out = ActionAttributionExtras.versionStamp();
      expect(out['nd_lib_v_name'], NDSdkVersion.name);
      expect(out['nd_lib_v_code'], NDSdkVersion.code);
      expect(out.keys.toSet(), {'nd_lib_v_name', 'nd_lib_v_code'});
    });
  });

  // slideViewedExtras (FR8 per-slide impression payload) — built the SAME way
  // element clicks are: spread the slide action's BE wzrk_* metadata, or fall back
  // to id + index basics. NO action_* click mechanics. The version stamp is NOT
  // added here (the bridge adds it via sanitize, exactly like the clicked path).
  // Mirrors android .../ActionAttributionExtrasTest.kt and the iOS equivalent.
  group('ActionAttributionExtras.slideViewedExtras', () {
    test('with no action falls back to wzrk_element_id and wzrk_index', () {
      final out = ActionAttributionExtras.slideViewedExtras(null, 'slide_2', 2);

      expect(out['wzrk_element_id'], 'slide_2');
      expect(out['wzrk_index'], 2);
      // Version stamp is added later by sanitize — the helper emits only basics.
      expect(out.keys.toSet(), {'wzrk_element_id', 'wzrk_index'});
      expect(out.containsKey('nd_lib_v_name'), isFalse);
      expect(out.containsKey('nd_lib_v_code'), isFalse);
    });

    test('fallback types are Core-SDK-friendly scalars (String id, int index)', () {
      final out = ActionAttributionExtras.slideViewedExtras(null, 'hero', 0);

      expect(out['wzrk_element_id'], isA<String>());
      expect(out['wzrk_index'], isA<int>());
      expect(out['wzrk_index'], 0);
    });

    test('with an action spreads ONLY the BE wzrk metadata and drops mechanics',
        () {
      final action = NDAction.fromJson(const {
        'type': 'open_url',
        'url': 'https://example.com/slide',
        'openInBrowser': true,
        'customTabsEnabled': false,
        'metadata': {
          'wzrk_element_id': 'promo_slide',
          'wzrk_index': '3',
          'wzrk_act': 'open_url',
          'wzrk_c2a': 'Shop',
        },
      });
      final out =
          ActionAttributionExtras.slideViewedExtras(action, 'fallback_id', 99);

      // BE-injected metadata is spread verbatim; its own ids win over fallback.
      expect(out['wzrk_element_id'], 'promo_slide');
      expect(out['wzrk_index'], '3');
      expect(out['wzrk_act'], 'open_url');
      expect(out['wzrk_c2a'], 'Shop');

      // NONE of the action_* click mechanics may leak onto the impression.
      expect(out.containsKey('action_type'), isFalse);
      expect(out.containsKey('action_url'), isFalse);
      expect(out.containsKey('action_open_in_browser'), isFalse);
      expect(out.keys.any((k) => k.startsWith('action_')), isFalse);
      expect(out.containsKey('nd_lib_v_name'), isFalse);
      // Every emitted key is wzrk_* metadata.
      expect(out.keys.every((k) => k.startsWith('wzrk_')), isTrue);
    });

    test('gap-fills wzrk_element_id and wzrk_index when metadata omits them', () {
      final action = NDAction.fromJson(const {
        'type': 'custom',
        'key': 'kv',
        'value': 'noop',
        'metadata': {'wzrk_c2a': 'Buy'},
      });
      final out = ActionAttributionExtras.slideViewedExtras(action, 'slide_7', 7);

      expect(out['wzrk_c2a'], 'Buy');
      // Gap-filled from the node id / settled index.
      expect(out['wzrk_element_id'], 'slide_7');
      expect(out['wzrk_index'], 7);
      expect(out.keys.any((k) => k.startsWith('action_')), isFalse);
    });

    test('an action with no metadata map falls back to basics', () {
      // Navigate exposes no metadata field — fall back to id + index.
      final action = NDAction.fromJson(const {
        'type': 'navigate',
        'destination': 'profile',
      });
      final out = ActionAttributionExtras.slideViewedExtras(action, 'slide_4', 4);

      expect(out['wzrk_element_id'], 'slide_4');
      expect(out['wzrk_index'], 4);
      expect(out.keys.toSet(), {'wzrk_element_id', 'wzrk_index'});
      expect(out.keys.any((k) => k.startsWith('action_')), isFalse);
    });

    test('sanitized for the bridge gains the version stamp', () {
      // Mirrors the host boundary: sanitize(slideViewedExtras(...)).
      final payload = ActionAttributionExtras.sanitize(
        ActionAttributionExtras.slideViewedExtras(null, 'slide_9', 9),
      );
      expect(payload['wzrk_element_id'], 'slide_9');
      expect(payload['wzrk_index'], 9);
      expect(payload['nd_lib_v_name'], NDSdkVersion.name);
      expect(payload['nd_lib_v_code'], NDSdkVersion.code);
    });
  });
}
