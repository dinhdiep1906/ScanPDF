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
  runApp(const ScanPdfApp());
}

class ScanPdfApp extends StatelessWidget {
  const ScanPdfApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quét Văn Bản & Xuất PDF',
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
  String recognizedText;
  ScannedPage({required this.imageFile, this.recognizedText = ''});
}

class ScannerHomeScreen extends StatefulWidget {
  const ScannerHomeScreen({super.key});

  @override
  State<ScannerHomeScreen> createState() => _ScannerHomeScreenState();
}

class _ScannerHomeScreenState extends State<ScannerHomeScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  final List<ScannedPage> _pages = [];
  int _selectedIndex = 0;
  bool _isProcessing = false;
  late TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
  }

  @override
  void dispose() {
    _textRecognizer.close();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pickAndScan(ImageSource source) async {
    try {
      final List<XFile> pickedFiles;
      if (source == ImageSource.gallery) {
        pickedFiles = await _picker.pickMultiImage(imageQuality: 90);
      } else {
        final single =
            await _picker.pickImage(source: source, imageQuality: 90);
        pickedFiles = single != null ? [single] : [];
      }

      if (pickedFiles.isEmpty) return;

      setState(() => _isProcessing = true);

      for (final xfile in pickedFiles) {
        final file = File(xfile.path);
        final inputImage = InputImage.fromFile(file);
        final recognized = await _textRecognizer.processImage(inputImage);

        _pages.add(ScannedPage(
          imageFile: file,
          recognizedText: recognized.text.trim(),
        ));
      }

      setState(() {
        _selectedIndex = _pages.length - 1;
        _textController.text = _pages[_selectedIndex].recognizedText;
        _isProcessing = false;
      });
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi khi quét ảnh: $e')),
      );
    }
  }

  void _selectPage(int index) {
    if (_pages.isEmpty) return;
    _pages[_selectedIndex].recognizedText = _textController.text;
    setState(() {
      _selectedIndex = index;
      _textController.text = _pages[index].recognizedText;
    });
  }

  void _removeCurrentPage() {
    if (_pages.isEmpty) return;
    setState(() {
      _pages.removeAt(_selectedIndex);
      if (_pages.isEmpty) {
        _selectedIndex = 0;
        _textController.clear();
      } else {
        _selectedIndex = _selectedIndex.clamp(0, _pages.length - 1);
        _textController.text = _pages[_selectedIndex].recognizedText;
      }
    });
  }

  Future<void> _exportImagePdf() async {
    if (_pages.isEmpty) return;
    setState(() => _isProcessing = true);

    try {
      final pdf = pw.Document();
      for (final page in _pages) {
        final bytes = await page.imageFile.readAsBytes();
        final image = pw.MemoryImage(bytes);
        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(20),
            build: (pw.Context ctx) => pw.Center(
              child: pw.Image(image, fit: pw.BoxFit.contain),
            ),
          ),
        );
      }

      final dir = await getTemporaryDirectory();
      final outFile = File(
          '${dir.path}/TaiLieu_HinhAnh_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await outFile.writeAsBytes(await pdf.save());

      setState(() => _isProcessing = false);
      await Share.shareXFiles([XFile(outFile.path)],
          text: 'File PDF quét từ hình ảnh');
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất PDF ảnh: $e')),
      );
    }
  }

  Future<void> _exportTextPdf() async {
    if (_pages.isEmpty) return;
    _pages[_selectedIndex].recognizedText = _textController.text;
    setState(() => _isProcessing = true);

    try {
      final font = await PdfGoogleFonts.notoSansRegular();
      final pdf = pw.Document();

      for (int i = 0; i < _pages.length; i++) {
        final content = _pages[i].recognizedText.isEmpty
            ? '(Trang ${i + 1} không có văn bản)'
            : _pages[i].recognizedText;

        pdf.addPage(
          pw.MultiPage(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(32),
            build: (pw.Context ctx) => [
              pw.Text(
                'Trang ${i + 1}',
                style: pw.TextStyle(
                    font: font, fontSize: 12, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                content,
                style: pw.TextStyle(font: font, fontSize: 13, lineSpacing: 4),
              ),
            ],
          ),
        );
      }

      final dir = await getTemporaryDirectory();
      final outFile = File(
          '${dir.path}/TaiLieu_VanBan_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await outFile.writeAsBytes(await pdf.save());

      setState(() => _isProcessing = false);
      await Share.shareXFiles([XFile(outFile.path)],
          text: 'File PDF văn bản OCR');
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất PDF văn bản: $e')),
      );
    }
  }

  void _copyAllText() {
    if (_pages.isEmpty) return;
    _pages[_selectedIndex].recognizedText = _textController.text;
    final allText = _pages
        .asMap()
        .entries
        .map((e) => '--- Trang ${e.key + 1} ---\n${e.value.recognizedText}')
        .join('\n\n');
    Clipboard.setData(ClipboardData(text: allText));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép toàn bộ văn bản!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quét Ảnh & Xuất PDF'),
        actions: [
          if (_pages.isNotEmpty) ...[
            IconButton(
              tooltip: 'Sao chép tất cả chữ',
              icon: const Icon(Icons.copy_all),
              onPressed: _copyAllText,
            ),
            IconButton(
              tooltip: 'Xóa trang này',
              icon: const Icon(Icons.delete_outline),
              onPressed: _removeCurrentPage,
            ),
          ]
        ],
      ),
      body: Stack(
        children: [
          _pages.isEmpty ? _buildEmptyView() : _buildEditorView(),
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
                        Text('Đang xử lý tài liệu...'),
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
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _pickAndScan(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Chụp ảnh'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _pickAndScan(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Chọn ảnh'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.document_scanner_outlined,
                size: 80, color: Colors.indigo.shade300),
            const SizedBox(height: 16),
            const Text(
              'Chưa có trang tài liệu nào',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Bấm Chụp ảnh hoặc Chọn ảnh bên dưới. Ứng dụng sẽ tự động đọc chữ (OCR) và gộp thành file PDF.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorView() {
    return Column(
      children: [
        SizedBox(
          height: 86,
  child: ListView.builder(
scrollDirection: Axis.horizontal,
padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
itemCount: _pages.length,
itemBuilder: (ctx, i) {
final selected = i == _selectedIndex;
return GestureDetector(
onTap: () => _selectPage(i),
child: Container(
width: 64,
margin: const EdgeInsets.only(right: 8),
decoration: BoxDecoration(
border: Border.all(
color: selected ? Colors.indigo : Colors.grey.shade400,
width: selected ? 3 : 1,
),
borderRadius: BorderRadius.circular(8),
),
child: Stack(
fit: StackFit.expand,
children: [
ClipRRect(
borderRadius: BorderRadius.circular(6),
child: Image.file(_pages[i].imageFile, fit: BoxFit.cover),
),
Positioned(
bottom: 2,
right: 4,
child: Container(
padding: const EdgeInsets.symmetric(horizontal: 4),
color: Colors.black54,
child: Text(
'${i + 1}',
style: const TextStyle(
color: Colors.white, fontSize: 11),
),
),
),
],
),
),
);
},
),
),
Expanded(
child: Padding(
padding: const EdgeInsets.symmetric(horizontal: 12),
child: Column(
crossAxisAlignment: CrossAxisAlignment.stretch,
children: [
Text(
'Văn bản đọc được từ Trang ${_selectedIndex + 1} (có thể sửa trực tiếp):',
style: const TextStyle(fontWeight: FontWeight.bold),
),
const SizedBox(height: 6),
Expanded(
child: TextField(
controller: _textController,
maxLines: null,
expands: true,
textAlignVertical: TextAlignVertical.top,
decoration: InputDecoration(
border: OutlineInputBorder(
borderRadius: BorderRadius.circular(8)),
hintText: 'Không nhận diện được chữ hoặc trang trống...',
),
),
),
],
),
),
),
Padding(
padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
child: Row(
children: [
Expanded(
child: OutlinedButton.icon(
onPressed: _exportImagePdf,
icon: const Icon(Icons.picture_as_pdf),
label: const Text('Xuất PDF Ảnh'),
),
),
const SizedBox(width: 8),
Expanded(
child: FilledButton.icon(
onPressed: _exportTextPdf,
icon: const Icon(Icons.text_snippet),
label: const Text('Xuất PDF Chữ'),
),
),
],
),
),
],
);
}
}
