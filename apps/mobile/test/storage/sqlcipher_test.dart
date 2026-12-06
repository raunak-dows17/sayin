import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/storage.dart';
import 'package:raw_lib/storage_sqlite.dart';

void main() {
  test('opens an encrypted SQLCipher database', () async {
    final store = await RawSqliteDocumentStore.open(
      ':memory:',
      sqliteOptions: RawSqliteOptions(cipherKey: RawStorageKey.generate()),
    );
    final notes = store.collection<Map<String, dynamic>>(
      'notes',
      codec: rawJsonCodec,
    );
    await notes.put('a', <String, dynamic>{'body': 'secret'});
    expect((await notes.get('a'))!.value['body'], 'secret');
    await store.close();
  });
}
