import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/api/minipos_service.dart';

void main() {
  test('reuses fresh status and force refreshes on demand', () async {
    final cache = MiniPosStatusCache(ttl: const Duration(minutes: 1));
    var calls = 0;

    Future<Map<String, dynamic>> fetch() async => {'call': ++calls};

    expect(
      await cache.load(accountKey: 'owner-a', fetch: fetch),
      {'call': 1},
    );
    expect(
      await cache.load(accountKey: 'owner-a', fetch: fetch),
      {'call': 1},
    );
    expect(calls, 1);

    expect(
      await cache.load(
        accountKey: 'owner-a',
        fetch: fetch,
        forceRefresh: true,
      ),
      {'call': 2},
    );
    expect(calls, 2);
  });

  test('deduplicates simultaneous status requests for the same account',
      () async {
    final cache = MiniPosStatusCache();
    final response = Completer<Map<String, dynamic>>();
    var calls = 0;

    Future<Map<String, dynamic>> fetch() {
      calls++;
      return response.future;
    }

    final first = cache.load(accountKey: 'owner-a', fetch: fetch);
    final second = cache.load(accountKey: 'owner-a', fetch: fetch);
    expect(calls, 1);

    response.complete({'enabled': true});
    expect(await first, {'enabled': true});
    expect(await second, {'enabled': true});
  });

  test('never shares cached vendor status between accounts', () async {
    final cache = MiniPosStatusCache();
    var calls = 0;

    Future<Map<String, dynamic>> fetch() async => {'call': ++calls};

    expect(
      await cache.load(accountKey: 'owner-a', fetch: fetch),
      {'call': 1},
    );
    expect(
      await cache.load(accountKey: 'owner-b', fetch: fetch),
      {'call': 2},
    );
    expect(calls, 2);
  });
}
