import 'package:flutter_test/flutter_test.dart';
import 'package:bnb_wallet_gui/rpc_service.dart';
import 'package:bnb_wallet_gui/rpc_story.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('connection story', () {
    test(
      'note() budget: 30 lines per second, window resets, cap respected',
      () async {
        final rpc = RpcService();
        rpc.clearStory();
        for (var i = 0; i < 70; i++) {
          rpc.note('line $i');
        }
        // The one-second budget (round-5 freeze fix) passes at most 30 lines,
        // then breaks the cycle with a plain-words marker.
        expect(rpc.story.where((l) => l.text.startsWith('line ')).length, 30);
        expect(
          rpc.story.any((l) => l.text.contains('story cycle was detected')),
          isTrue,
        );
        expect(rpc.story.length, lessThanOrEqualTo(RpcService.storyCap + 1));
        // A new second resets the window.
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        for (var i = 0; i < 5; i++) {
          rpc.note('second window $i');
        }
        expect(
          rpc.story.where((l) => l.text.startsWith('second window')).length,
          5,
        );
      },
    );

    test('https gate: http doors are refused with a story line', () async {
      final rpc = RpcService();
      rpc.clearStory();
      final result = await rpc.probeNode('http://bad.example');
      expect(result.ok, isFalse);
      expect(result.reason, 'Unsupported URL.');
      expect(rpc.story.where((l) => l.text.contains('HTTPS')), isNotEmpty);
    });

    test('story line formatting is child-simple: stamp, symbol, words', () {
      final line = RpcStoryLine(
        'The door opened.',
        kind: RpcStoryKind.ok,
        detail: 'in 123 ms',
      );
      final text = storyTextToString(line);
      expect(
        text,
        matches(
          RegExp(r'^\d{2}:\d{2}:\d{2}\s+✅\s+The door opened\. — in 123 ms$'),
        ),
      );
    });

    test('story notify bursts collapse into one listener call', () async {
      final rpc = RpcService();
      rpc.clearStory();
      var calls = 0;
      void listener() => calls++;
      rpc.addListener(listener);
      for (var i = 0; i < 10; i++) {
        rpc.note('burst line $i');
      }
      // Nothing fired synchronously — the burst is batched.
      expect(calls, 0);
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      rpc.removeListener(listener);
      rpc.clearStory();
    });

    test(
      'story cascade: a listener that narrates back is cut, not chained',
      () async {
        final rpc = RpcService();
        rpc.clearStory();
        var saw = 0;
        void Function() listener = () {};
        rpc.addListener(
          listener = () {
            saw++;
            if (saw < 60) {
              rpc.note('reentrant story $saw'); // the freeze's shape
            }
          },
        );
        rpc.note('seed line');
        await Future<void>.delayed(Duration.zero);
        // The one-second budget passes 30 accepted lines, then the breaker
        // stops the chain — long before frame #83000 of the real freeze.
        expect(saw, lessThan(33));
        expect(
          rpc.story.any((l) => l.text.contains('story cycle was detected')),
          isTrue,
        );
        rpc.removeListener(listener);
        rpc.clearStory();
      },
    );

    test('one-second budget kills timer/microtask loop shapes too', () {
      final rpc = RpcService();
      rpc.clearStory();
      for (var i = 0; i < 40; i++) {
        rpc.note('flood line $i');
      }
      final lines = rpc.story
          .where((l) => l.text.startsWith('flood line'))
          .length;
      expect(lines, lessThan(35));
      expect(
        rpc.story.where((l) => l.text.contains('story cycle was detected')),
        isNotEmpty,
      );
      rpc.clearStory();
    });

    test('unavailable network settings are not described as direct HTTPS', () {
      AppStorage.resetPreferencesForTest();
      final rpc = RpcService();
      expect(rpc.routeDescription, 'Network configuration unavailable');
      rpc.dispose();
    });

    test('an incomplete selected proxy is reported as blocked', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      AppStorage.resetPreferencesForTest();
      final rpc = RpcService();
      SharedPreferences.setMockInitialValues({
        'proxy_type': 'socks5h',
        'proxy_host': '',
        'proxy_port': 1080,
        'tor_enabled': true,
      });
      await AppStorage.init();
      expect(rpc.routeDescription, contains('incomplete'));
      expect(rpc.routeDescription, contains('blocked'));
      rpc.dispose();
      AppStorage.resetPreferencesForTest();
    });

    test(
      'a configured direct node is described as direct before connecting',
      () {
        AppStorage.resetPreferencesForTest();
        final rpc = RpcService();
        const url = 'https://node.example';
        rpc.setConfiguredRpc(url);
        rpc.setNodePool(const [
          RpcNode(label: 'direct', url: url, transport: NodeTransport.direct),
        ]);
        expect(rpc.routeDescription, contains('Direct HTTPS'));
        rpc.dispose();
      },
    );

    test('HTTP nodes are not described as encrypted', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      AppStorage.resetPreferencesForTest();
      SharedPreferences.setMockInitialValues({});
      await AppStorage.init();
      final rpc = RpcService();
      rpc.setConfiguredRpc('http://127.0.0.1:8545');
      expect(rpc.routeDescription, contains('not encrypted'));
      rpc.dispose();
      AppStorage.resetPreferencesForTest();
    });
  });
}
