import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfium_dart/pdfium_dart.dart' as fpdf;
import 'package:pdfrx/pdfrx.dart';

import '../core/page_ranges.dart';
import 'files.dart';

/// Mức nén. Hai mức đầu chỉ nén lại ảnh bên trong PDF nên chữ vẫn chọn, tìm
/// và copy được. Mức cuối biến mỗi trang thành một ảnh JPEG.
enum PdfCompression {
  light('Nhẹ', 'Ảnh tối đa 200 DPI, giữ nguyên chữ', 200, 80),
  strong('Mạnh', 'Ảnh tối đa 120 DPI, giữ nguyên chữ', 120, 60),
  raster('Tối đa', 'Biến trang thành ảnh, mất khả năng chọn chữ', 110, 50);

  const PdfCompression(this.label, this.description, this.dpi, this.quality);
  final String label;
  final String description;
  final int dpi;
  final int quality;
}

typedef Progress = void Function(int done, int total);

class PdfService {
  PdfService._();

  /// Lưu theo luồng, bộ nhớ không tăng theo kích thước file.
  static Future<String> _save(PdfDocument doc, String name) async {
    final path = await WorkFiles.newPath(name);
    final out = await File(path).open(mode: FileMode.write);
    try {
      await doc.saveTo((chunk, _) async {
        await out.writeFrom(chunk);
        return chunk.length;
      });
    } finally {
      await out.close();
    }
    return path;
  }

  /// Ghép các trang bất kỳ (kể cả từ nhiều tài liệu) thành một file mới.
  static Future<String> buildFrom(List<PdfPage> pages, String name) async {
    final doc = await PdfDocument.createNew(sourceName: 'build:$name');
    try {
      doc.pages = pages;
      return await _save(doc, name);
    } finally {
      await doc.dispose();
    }
  }

  static Future<String> merge(List<PdfDocument> docs, {String name = 'ghep.pdf'}) =>
      buildFrom([for (final d in docs) ...d.pages], name);

  /// Mỗi nhóm trang trong [groups] (đánh số từ 1) thành một file.
  static Future<List<String>> split(
    PdfDocument doc,
    List<List<int>> groups, {
    required String baseName,
    Progress? onProgress,
  }) async {
    final out = <String>[];
    for (final g in groups) {
      out.add(
        await buildFrom([
          for (final n in g) doc.pages[n - 1],
        ], '${baseName}_trang_${pageLabel(g)}.pdf'),
      );
      onProgress?.call(out.length, groups.length);
    }
    return out;
  }

  /// [turns]: số trang → số lần xoay 90° theo chiều kim đồng hồ.
  /// Chỉ đổi thuộc tính /Rotate nên không mất chất lượng.
  static Future<String> rotate(PdfDocument doc, Map<int, int> turns, String name) async {
    final original = doc.pages;
    doc.pages = [
      for (final page in original)
        page.rotatedBy(PdfPageRotation.values[(turns[page.pageNumber] ?? 0) % 4]),
    ];
    return _save(doc, name);
  }

  /// Trả về đường dẫn file đã nén, hoặc null nếu không nhỏ hơn được bản gốc.
  static Future<String?> compress(
    String path,
    PdfCompression level, {
    PdfPasswordProvider? passwordProvider,
    Progress? onProgress,
    bool Function()? isCancelled,
  }) async {
    final doc = await PdfDocument.openFile(path, passwordProvider: passwordProvider);
    final name = '${p.basenameWithoutExtension(path)}_nen.pdf';
    try {
      final String out;
      if (level == PdfCompression.raster) {
        out = await _rasterize(doc, level, name, onProgress, isCancelled);
      } else {
        for (var i = 0; i < doc.pages.length; i++) {
          if (isCancelled?.call() ?? false) throw const Cancelled();
          // PDFium không an toàn đa luồng: useNativeDocumentHandle tạm dừng
          // worker của pdfrx, còn việc nặng chạy ở isolate khác để UI vẫn mượt.
          await doc.useNativeDocumentHandle(
            (handle) => _recompressInIsolate(handle, i, level.dpi, level.quality),
          );
          onProgress?.call(i + 1, doc.pages.length);
        }
        out = await _save(doc, name);
      }
      if (File(out).lengthSync() >= File(path).lengthSync()) {
        await File(out).delete();
        return null;
      }
      return out;
    } finally {
      await doc.dispose();
    }
  }

  static Future<String> _rasterize(
    PdfDocument doc,
    PdfCompression level,
    String name,
    Progress? onProgress,
    bool Function()? isCancelled,
  ) async {
    final parts = <PdfDocument>[];
    try {
      for (final page in doc.pages) {
        if (isCancelled?.call() ?? false) throw const Cancelled();
        final jpeg = await renderJpeg(page, dpi: level.dpi, quality: level.quality);
        parts.add(
          await PdfDocument.createFromJpegData(
            jpeg,
            width: page.width,
            height: page.height,
            sourceName: 'raster:$name:${page.pageNumber}',
          ),
        );
        onProgress?.call(parts.length, doc.pages.length);
      }
      return await buildFrom([for (final d in parts) d.pages.first], name);
    } finally {
      for (final d in parts) {
        await d.dispose();
      }
    }
  }

  /// Render một trang thành JPEG. Cạnh dài bị chặn ở [maxSide] để trang khổ lớn
  /// (A0, bản vẽ) không làm hết bộ nhớ.
  static Future<Uint8List> renderJpeg(
    PdfPage page, {
    int dpi = 200,
    int quality = 85,
    int maxSide = 3500,
  }) async {
    final scale = min(dpi / 72, maxSide / max(page.width, page.height));
    final w = max(1, (page.width * scale).round());
    final h = max(1, (page.height * scale).round());
    final image = await page.render(
      width: w,
      height: h,
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      backgroundColor: 0xFFFFFFFF,
    );
    if (image == null) throw const PdfException('Không render được trang');
    try {
      return await _encodeBgra(image.pixels, image.width, image.height, quality);
    } finally {
      image.dispose();
    }
  }

  /// Siêu dữ liệu trong Info dictionary của PDF.
  static Future<Map<String, String>> readInfo(PdfDocument doc) =>
      doc.useNativeDocumentHandle((address) {
        final lib = fpdf.getPdfium(modulePath: Pdfrx.pdfiumModulePath);
        final handle = fpdf.FPDF_DOCUMENT.fromAddress(address);
        const tags = {
          'Title': 'Tiêu đề',
          'Author': 'Tác giả',
          'Subject': 'Chủ đề',
          'Keywords': 'Từ khóa',
          'Creator': 'Ứng dụng tạo',
          'Producer': 'Thư viện tạo',
          'CreationDate': 'Ngày tạo',
          'ModDate': 'Ngày sửa',
        };
        return using((arena) {
          final info = <String, String>{};
          for (final MapEntry(key: tag, value: label) in tags.entries) {
            final cTag = tag.toNativeUtf8(allocator: arena).cast<Char>();
            // Gọi lần đầu để lấy độ dài (byte, UTF-16LE, tính cả ký tự null).
            final size = lib.FPDF_GetMetaText(handle, cTag, nullptr, 0);
            if (size <= 2) continue;
            final buf = arena<Uint8>(size);
            lib.FPDF_GetMetaText(handle, cTag, buf.cast(), size);
            info[label] = buf.cast<Utf16>().toDartString(length: size ~/ 2 - 1);
          }
          return info;
        });
      });
}

class Cancelled implements Exception {
  const Cancelled();
  @override
  String toString() => 'Đã hủy';
}

// Hai hàm dưới đứng ngoài class để closure gửi sang isolate chỉ bắt đúng tham
// số cần thiết.
Future<Uint8List> _encodeBgra(Uint8List pixels, int w, int h, int quality) => Isolate.run(() {
  final image = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: pixels.buffer,
    bytesOffset: pixels.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodeJpg(image, quality: quality);
});

Future<int> _recompressInIsolate(int handle, int pageIndex, int dpi, int quality) {
  final module = Pdfrx.pdfiumModulePath;
  return Isolate.run(() => _recompressPage(module, handle, pageIndex, dpi, quality));
}

/// Nén lại các ảnh trên một trang ngay trong tài liệu đang mở.
/// Trả về số ảnh đã thay.
int _recompressPage(String? module, int docAddress, int pageIndex, int maxDpi, int quality) {
  final lib = fpdf.getPdfium(modulePath: module);
  final doc = fpdf.FPDF_DOCUMENT.fromAddress(docAddress);
  final page = lib.FPDF_LoadPage(doc, pageIndex);
  if (page == nullptr) return 0;
  var replaced = 0;
  try {
    final count = lib.FPDFPage_CountObjects(page);
    for (var i = 0; i < count; i++) {
      final obj = lib.FPDFPage_GetObject(page, i);
      if (lib.FPDFPageObj_GetType(obj) != fpdf.FPDF_PAGEOBJ_IMAGE) continue;
      if (_recompressImage(lib, doc, page, obj, maxDpi, quality)) replaced++;
    }
    if (replaced > 0) lib.FPDFPage_GenerateContent(page);
  } finally {
    lib.FPDF_ClosePage(page);
  }
  return replaced;
}

bool _recompressImage(
  fpdf.PDFium lib,
  fpdf.FPDF_DOCUMENT doc,
  fpdf.FPDF_PAGE page,
  fpdf.FPDF_PAGEOBJECT obj,
  int maxDpi,
  int quality,
) => using((arena) {
  final meta = arena<fpdf.FPDF_IMAGEOBJ_METADATA>();
  if (lib.FPDFImageObj_GetImageMetadata(obj, page, meta) == 0) return false;
  final m = meta.ref;
  final rawSize = lib.FPDFImageObj_GetImageDataRaw(obj, nullptr, 0);
  // Ảnh nhỏ (icon, logo) nén lại không được lợi. Ảnh 1-bit (scan đen trắng
  // CCITT/JBIG2) vốn đã nhỏ hơn JPEG.
  if (rawSize < 20 * 1024 || m.bits_per_pixel <= 1) return false;
  if (_hasTransparency(lib, doc, page, obj)) return false;

  final bitmap = lib.FPDFImageObj_GetBitmap(obj);
  if (bitmap == nullptr) return false;
  img.Image? source;
  try {
    source = _toImage(lib, bitmap);
  } finally {
    lib.FPDFBitmap_Destroy(bitmap);
  }
  if (source == null) return false;

  // DPI thực = số pixel chia cho kích thước hiển thị trên trang.
  final dpi = max(m.horizontal_dpi, m.vertical_dpi);
  if (dpi > maxDpi * 1.1) {
    source = img.copyResize(
      source,
      width: max(1, (source.width * maxDpi / dpi).round()),
      interpolation: img.Interpolation.average,
    );
  }
  final jpeg = img.encodeJpg(source, quality: quality);
  if (jpeg.length >= rawSize * 0.9) return false; // không đáng để giảm chất lượng

  final data = arena<Uint8>(jpeg.length)..asTypedList(jpeg.length).setAll(0, jpeg);
  int read(Pointer<Void> _, int position, Pointer<UnsignedChar> out, int size) {
    if (position + size > jpeg.length) return 0;
    out.cast<Uint8>().asTypedList(size).setAll(0, (data + position).asTypedList(size));
    return 1;
  }

  final callback =
      NativeCallable<
        Int Function(Pointer<Void>, UnsignedLong, Pointer<UnsignedChar>, UnsignedLong)
      >.isolateLocal(read, exceptionalReturn: 0);
  try {
    final access = arena<fpdf.FPDF_FILEACCESS>();
    access.ref
      ..m_FileLen = jpeg.length
      ..m_GetBlock = callback.nativeFunction
      ..m_Param = nullptr;
    final pages = arena<fpdf.FPDF_PAGE>()..value = page;
    return lib.FPDFImageObj_LoadJpegFileInline(pages, 1, obj, access) != 0;
  } finally {
    callback.close();
  }
});

/// JPEG không có kênh alpha. Thay ảnh có mặt nạ trong suốt (SMask) sẽ làm hiện
/// ra nền đen, nên render thử và bỏ qua nếu thấy điểm không đục ở phần trong.
bool _hasTransparency(
  fpdf.PDFium lib,
  fpdf.FPDF_DOCUMENT doc,
  fpdf.FPDF_PAGE page,
  fpdf.FPDF_PAGEOBJECT obj,
) {
  final bmp = lib.FPDFImageObj_GetRenderedBitmap(doc, page, obj);
  if (bmp == nullptr) return true; // không chắc thì không đụng vào
  try {
    final format = lib.FPDFBitmap_GetFormat(bmp);
    if (format != fpdf.FPDFBitmap_BGRA && format != fpdf.FPDFBitmap_BGRA_Premul) return false;
    final w = lib.FPDFBitmap_GetWidth(bmp);
    final h = lib.FPDFBitmap_GetHeight(bmp);
    final stride = lib.FPDFBitmap_GetStride(bmp);
    final px = lib.FPDFBitmap_GetBuffer(bmp).cast<Uint8>().asTypedList(stride * h);
    // Viền ngoài bị khử răng cưa nên chừa ra 2 pixel.
    for (var y = 2; y < h - 2; y++) {
      for (var x = 2; x < w - 2; x++) {
        if (px[y * stride + x * 4 + 3] < 250) return true;
      }
    }
    return false;
  } finally {
    lib.FPDFBitmap_Destroy(bmp);
  }
}

img.Image? _toImage(fpdf.PDFium lib, fpdf.FPDF_BITMAP bmp) {
  final (channels, order) = switch (lib.FPDFBitmap_GetFormat(bmp)) {
    fpdf.FPDFBitmap_Gray => (1, img.ChannelOrder.red),
    fpdf.FPDFBitmap_BGR => (3, img.ChannelOrder.bgr),
    fpdf.FPDFBitmap_BGRx || fpdf.FPDFBitmap_BGRA => (4, img.ChannelOrder.bgra),
    _ => (0, img.ChannelOrder.red),
  };
  if (channels == 0) return null;
  final w = lib.FPDFBitmap_GetWidth(bmp);
  final h = lib.FPDFBitmap_GetHeight(bmp);
  final stride = lib.FPDFBitmap_GetStride(bmp);
  final view = lib.FPDFBitmap_GetBuffer(bmp).cast<Uint8>().asTypedList(stride * h);
  // Chép ra vì bộ nhớ native sẽ bị giải phóng ngay sau đó.
  final bytes = Uint8List.fromList(view);
  return img.Image.fromBytes(
    width: w,
    height: h,
    bytes: bytes.buffer,
    rowStride: stride,
    numChannels: channels,
    order: order,
  );
}
