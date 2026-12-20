import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ScanOcrPdfApp());
}

class ScanOcrPdfApp extends StatelessWidget {
  const ScanOcrPdfApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quét Văn Bản & PDF',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const ScannerHomeScreen(),
    );
  }
}

class ScannedPage {
  final File imageFile;
  String extractedText;

  ScannedPage({required this.imageFile, required this.extractedText});
}

class ScannerHomeScreen extends StatefulWidget {
  const ScannerHomeScreen({super.key});

  @override
  State<ScannerHomeScreen> createState() => _ScannerHomeScreenState();
}

class _ScannerHomeScreenState extends State<ScannerHomeScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
  final List<ScannedPage> _pages = [];
  bool _isProcessing = false;

  @override
  void dispose() {
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _addPage(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 90,
      );
      if (picked == null) return;

      setState(() => _isProcessing = true);

      final file = File(picked.path);
      final inputImage = InputImage.fromFile(file);
      final RecognizedText recognizedText = await _textRecognizer.processImage(inputImage);

      setState(() {
        _pages.add(ScannedPage(
          imageFile: file,
          extractedText: recognizedText.text,
        ));
        _isProcessing = false;
      });
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xử lý ảnh: $e')),
      );
    }
  }

  void _editPageText(int index) {
    final controller = TextEditingController(text: _pages[index].extractedText);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Văn bản trang ${index + 1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                IconButton(
                  tooltip: 'Sao chép chữ',
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: controller.text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã sao chép văn bản vào bộ nhớ tạm!')),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              maxLines: 10,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Chỉnh sửa nội dung văn bản nhận diện được...',
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _pages[index].extractedText = controller.text;
                });
                Navigator.pop(ctx);
              },
              child: const Text('Lưu chỉnh sửa'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportPdf({required bool textOnly}) async {
    if (_pages.isEmpty) return;
    setState(() => _isProcessing = true);

    try {
      final pdf = pw.Document();
      // Tải font hỗ trợ tiếng Việt có dấu từ bộ font chuẩn của Google Fonts qua printing
      final fontRegular = await PdfGoogleFonts.notoSansRegular();
      final fontBold = await PdfGoogleFonts.notoSansBold();

      for (int i = 0; i < _pages.length; i++) {
        final page = _pages[i];
        if (textOnly) {
          pdf.addPage(
            pw.MultiPage(
              pageFormat: PdfPageFormat.a4,
              theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
              build: (pw.Context ctx) => [
                pw.Text(
                  page.extractedText.isEmpty ? '(Trang ${i + 1} không có văn bản)' : page.extractedText,
                  style: const pw.TextStyle(fontSize: 13, lineSpacing: 4),
                ),
              ],
            ),
          );
        } else {
          final imgBytes = await page.imageFile.readAsBytes();
          final pdfImage = pw.MemoryImage(imgBytes);
          pdf.addPage(
            pw.Page(
              pageFormat: PdfPageFormat.a4,
              margin: const pw.EdgeInsets.all(20),
              build: (pw.Context ctx) => pw.Center(
                child: pw.Image(pdfImage, fit: pw.BoxFit.contain),
              ),
            ),
          );
        }
      }

      final dir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = textOnly ? 'VanBan_OCR_$timestamp.pdf' : 'TaiLieu_Scan_$timestamp.pdf';
      final outputFile = File('${dir.path}/$fileName');
      await outputFile.writeAsBytes(await pdf.save());

      setState(() => _isProcessing = false);
      if (!mounted) return;

      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xuất PDF thành công!'),
          content: Text('Đã lưu file:
$fileName
(${_pages.length} trang)'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Share.shareXFiles([XFile(outputFile.path)], text: 'Gửi file PDF đã quét');
              },
              icon: const Icon(Icons.share),
              label: const Text('Gửi / Lưu ra ngoài'),
            ),
          ],
        ),
      );
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi tạo PDF: $e')),
      );
    }
  }

  void _showExportOptions() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Chọn định dạng file PDF muốn xuất', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
              title: const Text('PDF dạng Hình ảnh (Giữ nguyên bố cục gốc)'),
              subtitle: const Text('Gộp các ảnh đã chụp/chọn thành 1 file PDF'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(textOnly: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.text_snippet, color: Colors.indigo),
              title: const Text('PDF dạng Văn bản (Chữ nhận diện OCR)'),
              subtitle: const Text('Xuất chữ đã trích xuất thành file PDF có thể bôi đen copy'),
              onTap: () {
                Navigator.pop(ctx);
                _exportPdf(textOnly: true);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quét Ảnh & Xuất PDF'),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        actions: [
          if (_pages.isNotEmpty)
            IconButton(
              tooltip: 'Xóa tất cả trang',
              icon: const Icon(Icons.delete_sweep),
              onPressed: () => setState(() => _pages.clear()),
            ),
        ],
      ),
      body: Stack(
        children: [
          _pages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.document_scanner_outlined, size: 84, color: Colors.indigo.shade300),
                        const SizedBox(height: 16),
                        const Text(
                          'Chưa có trang tài liệu nào',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Bấm nút bên dưới để chụp ảnh tài liệu hoặc chọn ảnh có sẵn từ thư viện.
Ứng dụng sẽ tự động đọc chữ (OCR) và gộp thành file PDF.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                  itemCount: _pages.length,
                  itemBuilder: (ctx, i) {
                    final page = _pages[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                page.imageFile,
                                width: 85,
                                height: 115,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Trang ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                      IconButton(
                                        icon: const Icon(Icons.close, color: Colors.grey),
                                        onPressed: () => setState(() => _pages.removeAt(i)),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    page.extractedText.isEmpty
                                        ? '(Không nhận diện được chữ trong ảnh này)'
                                        : page.extractedText,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.grey.shade800),
                                  ),
                                  const SizedBox(height: 6),
                                  TextButton.icon(
                                    onPressed: () => _editPageText(i),
                                    icon: const Icon(Icons.edit_note, size: 20),
                                    label: const Text('Xem / Sửa / Copy chữ'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          if (_isProcessing)
            Container(
              color: Colors.black45,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Đang xử lý nhận diện chữ & PDF...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _addPage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Chụp ảnh'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                  onPressed: () => _addPage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Thư viện'),
                ),
              ),
              if (_pages.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      backgroundColor: Colors.red.shade700,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _showExportOptions,
                    icon: const Icon(Icons.picture_as_pdf),
                    label: const Text('Xuất PDF'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
