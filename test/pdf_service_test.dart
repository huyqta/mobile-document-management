import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';
import 'package:pocket_toolkit/services/files.dart';
import 'package:pocket_toolkit/services/pdf_service.dart';

/// Ảnh nhiều chi tiết (giống ảnh chụp) để kích thước JPEG có ý nghĩa.
Uint8List photo(int w, int h) {
  final r = Random(1);
  final im = img.Image(width: w, height: h);
  for (final px in im) {
    final n = r.nextInt(40);
    px.setRgb(
      (sin(px.x / 40) * 90 + 120).round() + n,
      (cos(px.y / 55) * 90 + 120).round() + n,
      (px.x + px.y) % 200 + n,
    );
  }
  return img.encodeJpg(im, quality: 95);
}

/// PNG đỏ với nửa trái trong suốt.
Uint8List transparentPng() {
  final r = Random(2);
  final im = img.Image(width: 600, height: 600, numChannels: 4);
  for (final px in im) {
    px.setRgba(200 + r.nextInt(55), r.nextInt(60), r.nextInt(60), px.x < 300 ? 0 : 255);
  }
  return img.encodePng(im);
}

void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('pdf_test');
    WorkFiles.root = Directory(p.join(tmp.path, 'work'));
    await pdfrxInitialize(tmpPath: tmp.path);
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<String> makePdf(String name, int pages, {Uint8List? image}) async {
    final doc = pw.Document(title: 'Title $name', author: 'Tester');
    for (var i = 1; i <= pages; i++) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Column(
            children: [
              pw.Text('$name page $i'),
              if (image != null) pw.Image(pw.MemoryImage(image), width: 300),
            ],
          ),
        ),
      );
    }
    final f = File(p.join(tmp.path, '$name.pdf'));
    await f.writeAsBytes(await doc.save());
    return f.path;
  }

  Future<List<String>> texts(String path) async {
    final d = await PdfDocument.openFile(path);
    final out = [for (final pg in d.pages) ((await pg.loadText())?.fullText ?? '').trim()];
    await d.dispose();
    return out;
  }

  test('ghép giữ đúng thứ tự và file kết quả độc lập với nguồn', () async {
    final a = await PdfDocument.openFile(await makePdf('A', 2));
    final b = await PdfDocument.openFile(await makePdf('B', 1));
    final out = await PdfService.merge([b, a]);
    await a.dispose();
    await b.dispose();
    expect(await texts(out), ['B page 1', 'A page 1', 'A page 2']);
  });

  test('tách theo nhóm trang', () async {
    final d = await PdfDocument.openFile(await makePdf('S', 5));
    final out = await PdfService.split(d, [
      [1, 2],
      [5],
    ], baseName: 'S');
    await d.dispose();
    expect(out.map(p.basename), ['S_trang_1-2.pdf', 'S_trang_5.pdf']);
    expect(await texts(out[0]), ['S page 1', 'S page 2']);
    expect(await texts(out[1]), ['S page 5']);
  });

  test('xoay chỉ các trang được chọn và lưu bền vững', () async {
    final d = await PdfDocument.openFile(await makePdf('R', 3));
    final out = await PdfService.rotate(d, {2: 1, 3: -1}, 'r.pdf');
    await d.dispose();
    final r = await PdfDocument.openFile(out);
    expect(r.pages.map((x) => x.rotation), [
      PdfPageRotation.none,
      PdfPageRotation.clockwise90,
      PdfPageRotation.clockwise270,
    ]);
    expect(r.pages[1].width, greaterThan(r.pages[1].height));
    await r.dispose();
  });

  test('nén giảm dung lượng, vẫn giữ chữ và ảnh vẫn hiển thị', () async {
    final src = await makePdf('C', 2, image: photo(1600, 1200));
    final out = await PdfService.compress(src, PdfCompression.strong);
    expect(out, isNotNull);
    final before = File(src).lengthSync(), after = File(out!).lengthSync();
    // ignore: avoid_print
    print('nén: $before → $after');
    expect(after, lessThan(before ~/ 3));
    expect(await texts(out), ['C page 1', 'C page 2']);

    // So trang trước/sau: sai khác trung bình phải nhỏ, ảnh không bị đen/mất.
    Future<img.Image> render(String path) async {
      final d = await PdfDocument.openFile(path);
      final j = await PdfService.renderJpeg(d.pages.first, dpi: 72, quality: 95);
      await d.dispose();
      return img.decodeJpg(j)!;
    }

    final x = await render(src), y = await render(out);
    var diff = 0.0;
    for (final px in x) {
      final q = y.getPixel(px.x, px.y);
      diff += (px.r - q.r).abs() + (px.g - q.g).abs() + (px.b - q.b).abs();
    }
    expect(diff / (x.width * x.height * 3), lessThan(12));
  });

  test('nén ảnh thường nhưng không đụng tới ảnh có nền trong suốt', () async {
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Column(
            children: [
              pw.Image(pw.MemoryImage(transparentPng()), width: 200),
              pw.Image(pw.MemoryImage(photo(1600, 1200)), width: 300),
            ],
          ),
        ),
      );
    final src = p.join(tmp.path, 'T.pdf');
    await File(src).writeAsBytes(await doc.save());
    // Có ảnh thường đi kèm nên chắc chắn phải tạo ra file mới.
    final out = await PdfService.compress(src, PdfCompression.strong);
    final d = await PdfDocument.openFile(out!);
    final im = img.decodeJpg(await PdfService.renderJpeg(d.pages.first, dpi: 72, quality: 95))!;
    await d.dispose();
    // Nửa trong suốt vẫn thấy nền trắng, nửa kia vẫn đỏ: tìm hàng có cả hai.
    final top = [for (var x = 0; x < im.width; x++) im.getPixel(x, 28 + 100)];
    expect(top.where((c) => c.r > 180 && c.g < 90).length, greaterThan(80));
    expect(top.where((c) => c.r < 40).length, 0);
  });

  test('PDF chỉ có chữ: trả về null thay vì file lớn hơn', () async {
    final src = await makePdf('N', 1);
    final out = await PdfService.compress(src, PdfCompression.light);
    if (out != null) {
      expect(File(out).lengthSync(), lessThan(File(src).lengthSync()));
    }
  });

  test('chế độ ảnh hóa giữ số trang và khổ giấy', () async {
    final src = await makePdf('X', 2, image: photo(1600, 1200));
    final out = (await PdfService.compress(src, PdfCompression.raster))!;
    final d = await PdfDocument.openFile(out);
    expect(d.pages.length, 2);
    expect(d.pages.first.width, closeTo(PdfPageFormat.a4.width, 1));
    expect(d.pages.first.height, closeTo(PdfPageFormat.a4.height, 1));
    await d.dispose();
  });

  test('hủy giữa chừng', () async {
    final src = await makePdf('H', 2, image: photo(800, 600));
    await expectLater(
      PdfService.compress(src, PdfCompression.strong, isCancelled: () => true),
      throwsA(isA<Cancelled>()),
    );
  });

  test('đọc siêu dữ liệu', () async {
    final d = await PdfDocument.openFile(await makePdf('M', 1));
    final info = await PdfService.readInfo(d);
    await d.dispose();
    expect(info['Tiêu đề'], 'Title M');
    expect(info['Tác giả'], 'Tester');
  });
}
