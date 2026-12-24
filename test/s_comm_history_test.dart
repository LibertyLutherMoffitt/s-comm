// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/keys/history.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SCommVisits visits;
  void page(String uri, {bool pushed = false}) =>
      visits.onPage(Uri.parse(uri), pushed: pushed);
  String? step(int delta, {Set<String> left = const {}}) {
    final visit = visits.step(delta, (id) => !left.contains(id));
    return visit == null ? null : '${visit.page} ${visit.space}';
  }

  setUp(() => visits = SCommVisits());

  test('goes back and forward, and a new visit drops what followed', () {
    page('/home');
    page('/rooms');
    page('/rooms/!a:x');
    page('/rooms/!b:x');
    expect(step(-1), '/rooms/!a:x null');
    // The router reports the page that was just gone back to.
    page('/rooms/!a:x');
    expect(step(1), '/rooms/!b:x null');
    expect(step(1), null);
    expect(step(-1), '/rooms/!a:x null');
    page('/rooms/!c:x');
    expect(step(1), null);
    expect(step(-1), '/rooms/!a:x null');
    expect(step(-1), '/rooms null');
    expect(step(-1), null);
  });

  test('spaces are visits too', () {
    page('/rooms/!a:x');
    visits.onSpace('!s:x');
    page('/rooms/!b:x');
    page('/rooms?spaceId=!t:x');
    visits.onSpace('!t:x');
    expect(step(-1), '/rooms/!b:x !s:x');
    expect(step(-1), '/rooms/!a:x !s:x');
    expect(step(-1), '/rooms/!a:x null');
    expect(step(-1), null);
  });

  test('skips rooms and spaces that were left', () {
    page('/rooms/!a:x');
    page('/rooms/!b:x');
    visits.onSpace('!s:x');
    visits.onSpace(null);
    page('/rooms/!c:x');
    expect(step(-1, left: {'!b:x', '!s:x'}), '/rooms/!a:x null');
  });

  test('closing a page on top of a room is going back', () {
    page('/rooms/!a:x');
    page('/rooms/!a:x/details', pushed: true);
    page('/rooms/!a:x');
    expect(step(1), '/rooms/!a:x/details null');
    expect(step(-1), '/rooms/!a:x null');
    expect(step(-1), null);
  });

  test('searches are visits, also on the same page', () {
    final uri = Uri.parse('/rooms/!a:x/search');
    visits.onPage(uri);
    visits.onPage(uri, search: 'from:me');
    visits.onSpace('!s:x');
    visits.onPage(uri, search: 'cats');
    expect(visits.step(-1, (_) => true)?.search, 'from:me');
    expect(visits.step(-1, (_) => true)?.space, null);
    expect(visits.current?.search, 'from:me');
    expect(visits.step(-1, (_) => true)?.search, '');
  });

  test('does not repeat a call or a share', () {
    page('/rooms/!a:x?action=call&event=e');
    page('/rooms/!b:x?body=hi');
    page('/rooms');
    expect(step(-1), '/rooms/!b:x null');
    expect(step(-1), '/rooms/!a:x?event=e null');
  });
}
