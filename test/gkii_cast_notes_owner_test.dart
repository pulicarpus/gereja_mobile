// GKII Cast reads the Alkitab notes of the account that uses the Alkitab on
// this tablet (SermonNotesProvider, read-only). The pointer must follow the
// account and be cleared when the account changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:gereja_mobile/bible_local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('owner pointer follows the account using the Alkitab', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(BibleLocalStore.castOwnerKey), isNull);

    await BibleLocalStore(prefs, 'akunA').markCastOwner();
    expect(prefs.getString(BibleLocalStore.castOwnerKey), 'user_akunA');
    // Same prefix as the account's notes, so the provider reads exactly those.
    final a = BibleLocalStore(prefs, 'akunA');
    await a.saveNote('Note_1', '{"format":"bible-note-v2","nas":"Wahyu 21:4","title":"T","date":"d","content":"c"}');
    expect(prefs.getStringList('BIBLE_V2_user_akunA_notes'), ['Note_1']);
    expect(prefs.getString('BIBLE_V2_user_akunA_note_Note_1'), isNotNull);

    await BibleLocalStore(prefs, null).markCastOwner();
    expect(prefs.getString(BibleLocalStore.castOwnerKey), 'guest');

    await BibleLocalStore.clearCastOwner(prefs);
    expect(prefs.getString(BibleLocalStore.castOwnerKey), isNull);
    expect(prefs.getStringList('BIBLE_V2_user_akunA_notes'), ['Note_1'], reason: 'notes themselves are untouched');
  });
}
