import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_toolkit/core/csv_table.dart';
import 'package:pocket_toolkit/core/encoding.dart';
import 'package:pocket_toolkit/core/format.dart';
import 'package:pocket_toolkit/core/json_format.dart';
import 'package:pocket_toolkit/core/page_ranges.dart';
import 'package:pocket_toolkit/core/password.dart';
import 'package:pocket_toolkit/core/regex_runner.dart';
import 'package:pocket_toolkit/core/sensitive.dart';
import 'package:pocket_toolkit/core/text_tools.dart';
import 'package:pocket_toolkit/core/timestamp.dart';
import 'package:pocket_toolkit/services/image_service.dart';
import 'package:pocket_toolkit/services/metadata_service.dart';
import 'package:pocket_toolkit/services/ocr_service.dart';

void main() {
  group('văn bản', () {
    test('đếm', () {
      final s = TextStats.of('Xin chào, thế giới! 👨‍👩‍👧\nDòng hai');
      expect(s.words, 6);
      expect(s.lines, 2);
      expect(s.characters, 30);
      expect(s.charactersNoSpaces, 24);
      expect(s.sentences, 2);
      expect(TextStats.of('').lines, 0);
    });
    test('tiếng Việt dạng tổ hợp (NFD) vẫn là một từ', () {
      final s = TextStats.of('tie\u0302\u0301ng');
      expect(s.words, 1);
      expect(s.characters, 5);
    });
    test('biến đổi', () {
      expect(collapseSpaces('  a   b \n\t c  '), 'a b\nc');
      expect(removeAllSpaces(' a b\n c'), 'abc');
      expect(removeBlankLines('a\n\n  \r\nb'), 'a\nb');
      expect(toTitleCase('đặng văn ÁNH'), 'Đặng Văn Ánh');
      expect(toSentenceCase('XIN CHÀO. ổn không? tốt'), 'Xin chào. Ổn không? Tốt');
    });
  });

  group('JSON', () {
    test('format và minify', () {
      expect(
        formatJson('{"a":[1,2],"b":{}, "c" : [ ]}'),
        '{\n  "a": [\n    1,\n    2\n  ],\n  "b": {},\n  "c": []\n}',
      );
      expect(formatJson('{ "a" : [ 1 , "x y" ] }', indent: 0), '{"a":[1,"x y"]}');
    });
    test('giữ nguyên số lớn, số mũ, khóa trùng và escape', () {
      const s = r'{"n":123456789012345678901234567890,"e":1e2,"e":1.0,"s":"a\"b\\"}';
      expect(formatJson(s, indent: 0), s);
    });
    test('báo vị trí lỗi', () {
      expect(
        () => formatJson('{\n  "a": 1,\n  b\n}'),
        throwsA(isA<JsonError>().having((e) => (e.line, e.column), 'vị trí', (3, 3))),
      );
      expect(() => formatJson(''), throwsA(isA<JsonError>()));
      expect(formatJson(' 42 '), '42');
    });
  });

  group('CSV', () {
    test('dấu nháy, dấu chấm phẩy, dòng lệch cột', () {
      final t = CsvTable.parse('a;b\n"x;1";"d ""q"""\n1;2;3\n');
      expect(t.header, ['a', 'b']);
      expect(t.rows, [
        ['x;1', 'd "q"'],
        ['1', '2', '3'],
      ]);
      expect(t.columnCount, 3);
      expect(t.headerAt(2), 'Cột 3');
    });
    test('lọc và sắp xếp theo số', () {
      final t = CsvTable.parse('n\n10\n9\nabc\n100\n');
      expect(t.view(sortColumn: 0), [1, 0, 3, 2]);
      expect(t.view(query: '10'), [0, 3]);
    });
    test('bảng mã', () {
      expect(decodeText(Uint8List.fromList([0xEF, 0xBB, 0xBF, 0x61])), 'a');
      expect(decodeText(Uint8List.fromList([0xFF, 0xFE, 0x61, 0, 0xBF, 0x1E])), 'aế');
      expect(decodeText(Uint8List.fromList([0xE9])), 'é');
    });
  });

  test('base64', () {
    expect(encodeBase64(utf8.encode('Việt')), 'Vmnhu4d0');
    expect(encodeBase64([255, 254], urlSafe: true), '__4');
    expect(decodeBase64('__4'), [255, 254]);
    expect(utf8.decode(decodeBase64('data:text/plain;base64,Vmnh\nu4d0')), 'Việt');
    expect(() => decodeBase64('***'), throwsFormatException);
    expect(tryUtf8([255]), isNull);
  });

  test('hash: vector chuẩn, file khớp với text', () async {
    final h = Hashes.ofText('abc');
    expect(h.md5Hex, '900150983cd24fb0d6963f7d28e17f72');
    expect(h.sha256Hex, 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(h.sha512Hex, startsWith('ddaf35a193617abacc417349ae204131'));
    final dir = Directory.systemTemp.createTempSync();
    final big = 'xyz' * 200000; // dài hơn một khối đọc
    final f = File('${dir.path}/f')..writeAsStringSync(big);
    expect((await Hashes.ofFile(f.path)).asMap, Hashes.ofText(big).asMap);
    dir.deleteSync(recursive: true);
  });

  test('timestamp', () {
    final d = DateTime.utc(2023, 11, 14, 22, 13, 20);
    for (final (s, u) in [
      ('1700000000', TimeUnit.seconds),
      ('1700000000000', TimeUnit.milliseconds),
      ('1700000000000000', TimeUnit.microseconds),
      ('1700000000000000000', TimeUnit.nanoseconds),
    ]) {
      final r = parseTime(s)!;
      expect((r.utc, r.unit), (d, u));
    }
    expect(parseTime('-1')!.utc, DateTime.utc(1969, 12, 31, 23, 59, 59));
    expect(parseTime('1700000000.5')!.utc.millisecond, 500);
    expect(parseTime('2023-11-14T22:13:20Z')!.utc, d);
    expect(parseTime('2023-11-15T05:13:20+07:00')!.utc, d);
    expect(parseTime('abc'), isNull);
    expect(parseTime('99999999999999999999999'), isNull);
  });

  group('regex', () {
    test('group, tên và thay thế', () async {
      final r = await runRegex(
        pattern: r'(?<k>\w+)=(\d+)',
        input: 'a=1 b=22',
        replacement: r'$2:$<k>$$$9',
      );
      expect(r.hits.length, 2);
      expect(r.hits[1].groups, [('1', 'b'), ('2', '22'), ('k', 'b')]);
      expect(r.replaced, r'1:a$$9 22:b$$9');
    });
    test('mẫu sai cú pháp', () => expect(runRegex(pattern: '(', input: ''), throwsFormatException));
    test('backtracking bị ngắt đúng hạn', () async {
      final sw = Stopwatch()..start();
      await expectLater(
        runRegex(
          pattern: r'^(a+)+$',
          input: '${'a' * 40}b',
          timeout: const Duration(milliseconds: 500),
        ),
        throwsA(isA<RegexTimeout>()),
      );
      expect(sw.elapsedMilliseconds, lessThan(3000));
    });
    test('khớp rỗng không lặp vô hạn', () async {
      expect((await runRegex(pattern: 'x*', input: 'ab')).hits.length, 3);
    });
  });

  test('mật khẩu luôn đủ nhóm và tránh ký tự dễ nhầm', () {
    for (var i = 0; i < 300; i++) {
      final s = generatePassword(const PasswordOptions(length: 8, avoidAmbiguous: true));
      expect(s.length, 8);
      expect(s, matches(RegExp('[a-z]')));
      expect(s, matches(RegExp('[A-Z]')));
      expect(s, matches(RegExp('[0-9]')));
      expect(s, isNot(matches(RegExp('[0O1lI|]'))));
    }
    expect(
      () => generatePassword(
        const PasswordOptions(lower: false, upper: false, digits: false, symbols: false),
      ),
      throwsArgumentError,
    );
  });

  test('nhận diện dữ liệu nhạy cảm', () {
    for (final s in [
      '123456',
      '123 456',
      '4111 1111 1111 1111',
      '079203001234',
      r'Tr0ub4dor&3',
      'Abcd1234!',
      'mật khẩu: hunter2',
      '-----BEGIN RSA PRIVATE KEY-----\nabc',
      'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc',
      'ghp_abcdefghijklmnopqrstuvwxyz0123',
      'abandon ability able about above absent absorb abstract absurd abuse access accident',
    ]) {
      expect(detectSensitive(s), isNotNull, reason: s);
    }
    for (final s in [
      'Xin chào mọi người',
      'https://example.com/Path?id=12',
      'user.Name1@example.com',
      'Hẹn gặp lúc 15:30 ngày 20/12',
      '/usr/local/Bin1/x-y',
      '0912345678',
      'Flutter',
      '2026-12-25',
      '',
    ]) {
      expect(detectSensitive(s), isNull, reason: s);
    }
    expect(mask('secret123'), '••••••23');
    expect(mask('1234'), isNot(contains('4')));
  });

  test('khoảng trang', () {
    expect(parsePageRanges('1-3, 5,8-', 9), [
      [1, 2, 3],
      [5],
      [8, 9],
    ]);
    expect(parsePageRanges('-2', 9), [
      [1, 2],
    ]);
    for (final bad in ['', '0', '3-1', '10', 'a', '1 2', '-']) {
      expect(() => parsePageRanges(bad, 9), throwsFormatException, reason: bad);
    }
    expect(everyN(2, 5), [
      [1, 2],
      [3, 4],
      [5],
    ]);
  });

  test('tên nhóm trang', () {
    expect(pageLabel([3]), '3');
    expect(pageLabel([2, 3, 4]), '2-4');
    expect(pageLabel([2, 4]), '2_4');
    expect(pageLabel([1, 3, 5, 7, 9, 11, 13]), '1_va_6_trang_khac');
  });

  test('định dạng hiển thị', () {
    expect(formatBytes(1536), '1.5 KB');
    expect(formatChange(100, 60), '−40%');
    expect(formatExposure('0.004'), '1/250 s');
    expect(groupExif({'Make': 'Apple', 'GPSLatitude': 10.5, 'X': ''}), {
      'Thiết bị': {'Make': 'Apple'},
      'GPS': {'GPSLatitude': '10.5'},
    });
  });

  test('dò chất lượng theo dung lượng', () async {
    Future<Uint8List> enc(int q) async => Uint8List(q * 100);
    expect((await fitToSize(enc, 5050)).length, 5000);
    expect((await fitToSize(enc, 10)).length, 500);
  });

  test('chỉ dùng lớp chữ của PDF khi đủ tin cậy', () {
    expect(hasUsableText('Trang 1'), isFalse);
    expect(hasUsableText('Đây là một đoạn văn bản đủ dài để dùng'), isTrue);
    expect(hasUsableText('\uFFFD' * 30 + 'a' * 25), isFalse);
  });
}
