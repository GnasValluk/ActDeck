import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:actdeck/src/state/session_store.dart';

void main() {
  late Directory dir;
  late SessionStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('actdeck-session-test');
    store = SessionStore(
      path: '${dir.path}${Platform.pathSeparator}session.json',
    );
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('round-trips the open show path', () async {
    await store.save(r'D:\Shows\Xuân 2027.actdeck');
    expect(await store.load(), r'D:\Shows\Xuân 2027.actdeck');
  });

  test('overwrites the previous session', () async {
    await store.save('first.actdeck');
    await store.save('second.actdeck');
    expect(await store.load(), 'second.actdeck');
    expect(File('${store.path}.tmp').existsSync(), isFalse);
  });

  test('clear removes the session', () async {
    await store.save('show.actdeck');
    await store.clear();
    expect(await store.load(), isNull);
    await store.clear();
  });

  test('ignores missing, blank and corrupt files', () async {
    expect(await store.load(), isNull);

    await File(store.path).writeAsString('not json');
    expect(await store.load(), isNull);

    await File(store.path).writeAsString('{"show":"  "}');
    expect(await store.load(), isNull);
  });

  test('default path sits under the platform config directory', () {
    final path = SessionStore.defaultPath();
    expect(path, endsWith('session.json'));
    expect(path, contains('ActDeck'));
  });
}
