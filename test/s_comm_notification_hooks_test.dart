// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/notification_hooks/lua_sandbox.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:flutter_test/flutter_test.dart';

const text = (
  title: 'Philosophy',
  sender: 'Sintfoap',
  body:
      "personally, I believe there's a simple solution to the homeless problem",
);

final info = (
  senderId: '@sintfoap:ws42.top',
  room: 'Philosophy',
  roomId: '!abc:ws42.top',
  direct: false,
  type: 'm.text',
  time: DateTime(2026, 12, 23, 7, 30),
);

HookResult run(String script) => runNotificationHook(script, text, info);

/// What a Lua expression evaluates to, as text.
String? eval(String expression) => run(
  'local function show(...) local t = {} '
  'for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end '
  'return table.concat(t, " ") end '
  'return show($expression)',
).text?.body;

NotificationHook hook(String script, {bool enabled = true}) =>
    NotificationHook(name: 'test', script: script, enabled: enabled);

Matcher failsWith(Object message) => throwsA(
  isA<LuaScriptException>().having((e) => e.message, 'message', message),
);

void main() {
  group('hooks', () {
    test('a returned text replaces the notification', () {
      final result = run(r'''
        local words = {}
        for word in notification.body:gmatch("[%w']+") do
          table.insert(words, word)
        end
        return "Sender: " .. notification.sender .. "\nWC: " .. #words
          .. "\nLast word: " .. words[#words]
      ''').text!;
      expect(result.title, 'Philosophy');
      expect(result.sender, '');
      expect(result.body, 'Sender: Sintfoap\nWC: 11\nLast word: problem');
    });

    test('fields can be changed', () {
      expect(
        run('''
          notification.title = notification.title:upper()
          notification.sender = nil
          notification.body = 42
        ''').text,
        (title: 'PHILOSOPHY', sender: '', body: '42'),
      );
      expect(run('').text, text);
      expect(run('notification.title = ""').text, text);
    });

    test('returning false hides the notification, nil does not', () {
      expect(run('return false').text, isNull);
      expect(run('return nil').text, text);
      expect(run('return true').text, text);
      expect(run('if notification.hour < 8 then return false end').text, null);
    });

    test('a script knows about the message', () {
      expect(
        eval(
          'notification.room, notification.room_id, notification.sender_id, '
          'notification.direct, notification.type, notification.hour, '
          'notification.minute, notification.weekday',
        ),
        'Philosophy !abc:ws42.top @sintfoap:ws42.top false m.text 7 30 3',
      );
    });

    test('hooks run in order, skipping broken and disabled ones', () {
      expect(
        runNotificationHooks(
          [
            hook('notification.body = "a"'),
            hook('notification.body = "lost" error("oops")'),
            hook('this is not lua'),
            hook('return false', enabled: false),
            hook('notification.body = notification.body .. "b"'),
          ],
          text,
          info,
        ),
        (title: 'Philosophy', sender: 'Sintfoap', body: 'ab'),
      );
      expect(
        runNotificationHooks(
          [hook('return false'), hook('return "back"')],
          text,
          info,
        ),
        isNull,
      );
    });

    test('unreadable stored hooks are skipped', () {
      expect(NotificationHook.parse('not json'), isEmpty);
      expect(NotificationHook.parse('{}'), isEmpty);
      final hooks = NotificationHook.parse(
        '[1, {"name": 2}, {"name": "a", "script": "b", "enabled": false}, '
        '{"name": "c", "script": "d"}]',
      );
      expect(hooks.map((h) => (h.name, h.script, h.enabled)), [
        ('a', 'b', false),
        ('c', 'd', true),
      ]);
    });

    test('print is collected', () {
      expect(run('print("a", 1, nil) print()').printed, ['a\t1\tnil', '']);
    });
  });

  group('sandbox', () {
    test('errors name the line', () {
      expect(
        () => run('local x\nreturn x.y'),
        failsWith('line 2: attempt to index a nil value'),
      );
      expect(() => run('error("oops")'), failsWith('oops'));
      expect(
        () => LuaSandbox.check('local x = 1\nlocal = 2'),
        failsWith(startsWith('line 2: ')),
      );
      expect(
        () => run('notification.body = {}'),
        failsWith('notification.body must be a string, not a table'),
      );
      expect(() => run('notification = 1'), failsWith(contains('table')));
    });

    test('nothing outside can be reached', () {
      for (final name in [
        ...['os', 'io', 'package', 'require', 'debug', 'coroutine'],
        ...['load', 'loadfile', 'dofile', 'xpcall'],
      ]) {
        expect(eval('$name, _G.$name'), 'nil nil', reason: name);
      }
    });

    for (final (name, script) in [
      ('a loop', 'while true do end'),
      ('a loop in pcall', 'while true do pcall(function() x() end) end'),
      ('a loop in Dart', 'table.unpack({}, 1, 9999) table.move({}, 1, 1e9, 2)'),
      (
        'a fake length',
        'table.insert(setmetatable({}, {__len = '
            'function() return 1000000000 end}), 1, 1)',
      ),
      ('a slow pattern', '("a"):rep(5000):find(("a*"):rep(20) .. "b")'),
      ('recursion', 'local function f() return 1 + f() end f()'),
      ('a long string', 'local s = "x" while true do s = s .. s end'),
      ('rep', '("x"):rep(1000000000000)'),
      (
        'concat',
        'local t = {} for i = 1, 99 do t[i] = ("x"):rep(90000) end '
            'return table.concat(t)',
      ),
      ('format', 'return ("%999999999d"):format(1)'),
      (
        'many strings',
        'local t = {} while true do t[#t + 1] = ("x"):rep(90000) end',
      ),
      (
        'copied arguments',
        'local a = {} for i = 1, 9000 do a[i] = i end '
            'local function f(...) return 1 + f(...) end f(table.unpack(a))',
      ),
      ('gsub', 'return ("x"):rep(90000):gsub("x", ("y"):rep(90000))'),
    ]) {
      test('$name is stopped in time', () {
        final time = Stopwatch()..start();
        expect(() => run(script), throwsA(isA<LuaScriptException>()));
        expect(time.elapsed, lessThan(const Duration(seconds: 5)));
      });
    }
  });

  // Expected values from the Lua 5.3 manual and the reference interpreter,
  // apart from the last group.
  group('strings', () {
    for (final (expression, expected) in [
      ('("hello world"):find("o w")', '5 7'),
      ('("hello"):find("l+")', '3 4'),
      ('("hello"):find("(l)(l)")', '3 4 l l'),
      ('("a.b"):find(".", 1, true)', '2 2'),
      ('("a.b"):find("x", 1, true)', 'nil'),
      ('("abc"):find("b", -1)', 'nil'),
      ('("abc"):find("", 10)', 'nil'),
      ('("abc"):find("")', '1 0'),
      ('("key = value"):match("^(%w+)%s*=%s*(%w+)\$")', 'key value'),
      ('("  trim  "):match("^%s*(.-)%s*\$")', 'trim'),
      ('("2026-12-23"):match("(%d+)-(%d+)-(%d+)")', '2026 12 23'),
      ('("abc"):match("()b()")', '2 3'),
      ('("abc"):match("^b")', 'nil'),
      ('("f(a(b)c)d"):match("%b()")', '(a(b)c)'),
      ('("THE (quick) fox"):find("%f[%a]%a+%f[%A]")', '1 3'),
      ('("say \'hi\'"):match("([\'\\"])(.-)%1")', "' hi"),
      ('("a]b"):match("[]]")', ']'),
      ('("a-b"):match("[a%-]+")', 'a-'),
      ('("x^y"):match("[%^y]+")', '^y'),
      ('("abc123"):match("[^%d]+")', 'abc'),
      ('("ac"):match("ab?c")', 'ac'),
      ('("hello world"):gsub("o", "0")', 'hell0 w0rld 2'),
      ('("hello world"):gsub("o", "0", 1)', 'hell0 world 1'),
      ('("hello world"):gsub("%w+", "%0 %0", 1)', 'hello hello world 1'),
      ('("hello world"):gsub("(%w+) (%w+)", "%2 %1")', 'world hello 1'),
      ('("abc"):gsub("", "-")', '-a-b-c- 4'),
      ('("abc"):gsub("%w*", "x")', 'x 1'),
      ('("abc"):gsub("^a", "x")', 'xbc 1'),
      ('("a b"):gsub("%w", {a = "1", b = false})', '1 b 2'),
      ('("a b"):gsub("%w", function(c) return c .. c end)', 'aa bb 2'),
      ('("a b"):gsub("%w", function() end)', 'a b 2'),
      ('("50%"):gsub("%%", "%% off")', '50% off 1'),
      ('("ab"):rep(3, ",")', 'ab,ab,ab'),
      ('("ab"):rep(0)', ''),
      ('("abc"):reverse()', 'cba'),
      ('("abc"):sub(-2)', 'bc'),
      ('#"abc"', '3'),
      ('("%5.1f|%-4s|%03d|%%"):format(3.14159, "a", 7)', '  3.1|a   |007|%'),
      ('table.concat({1, 2, 3}, "-", 2)', '2-3'),
      ('table.concat({})', ''),
    ]) {
      test(expression, () => expect(eval(expression), expected));
    }

    test('gmatch', () {
      expect(
        run(r'''
          local out = {}
          for k, v in ("a=1, b=2"):gmatch("(%w+)=(%w+)") do
            table.insert(out, k .. v)
          end
          for word in ("one two"):gmatch("%a+") do table.insert(out, word) end
          return table.concat(out, " ")
        ''').text!.body,
        'a1 b2 one two',
      );
    });

    for (final (script, message) in [
      ('("a"):find("[a")', "malformed pattern (missing ']')"),
      ('("a"):find("%")', "malformed pattern (ends with '%')"),
      ('("a"):find("(a")', 'unfinished capture'),
      ('("a"):find("a)")', 'invalid pattern capture'),
      ('("a"):find("%f")', 'malformed pattern'),
      ('("a"):find("%1")', 'invalid capture index %1'),
      ('("a"):gsub("a", "%2")', 'invalid capture index %2 in replacement'),
    ]) {
      test(script, () => expect(() => run(script), failsWith(message)));
    }

    for (final (expression, expected) in [
      ('("blåbær og fløte"):match("%w+")', 'blåbær'),
      ('("ÆØÅ"):lower()', 'æøå'),
      ('("hi 🍉!"):match("[🍉🍕]")', '🍉'),
      ('("🍉🍕"):gsub(".", "%0 ")', '🍉 🍕  2'),
      ('("a🍉"):reverse()', '🍉a'),
      ('("wow 🍉!"):gsub("%p", "")', 'wow 🍉 1'),
    ]) {
      test('$expression, unlike stock Lua', () {
        expect(eval(expression), expected);
      });
    }
  });
}
