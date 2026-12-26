import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/session.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AvkConverterApp());
}

class AvkConverterApp extends StatelessWidget {
  const AvkConverterApp({super.key});

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFD8B36A);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AVK Converter',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101116),
        colorScheme: ColorScheme.fromSeed(
          seedColor: gold,
          brightness: Brightness.dark,
          surface: const Color(0xFF191B23),
        ),
        useMaterial3: true,
        fontFamily: 'sans-serif',
      ),
      home: const ConverterHome(),
    );
  }
}

class ConverterHome extends StatefulWidget {
  const ConverterHome({super.key});

  @override
  State<ConverterHome> createState() => _ConverterHomeState();
}

class _ConverterHomeState extends State<ConverterHome> {
  bool _busy = false;
  double _progress = 0;
  String _status = 'برای شروع، یک ویدئو انتخاب کن';
  String _details = 'تبدیل داخل گوشی انجام می‌شود؛ نیازی به اینترنت نیست.';
  String? _inputName;
  bool _hardwareTried = false;

  Future<void> _convert() async {
    if (_busy) return;
    try {
      // FilePicker copies the selected Android content URI into app cache.
      // FFmpeg then receives a normal filesystem path instead of an SAF pseudo-path.
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
        withData: false,
      );
      if (picked == null || picked.files.isEmpty) return;
      final selected = picked.files.single;
      final input = selected.path;
      if (input == null || input.isEmpty || !await File(input).exists()) {
        _show('خواندن فایل ویدئو ممکن نشد. لطفاً فایل دیگری انتخاب کن.');
        return;
      }

      final outputUri = await FFmpegKitConfig.selectDocumentForWrite(
        'AVK_Converted.mp4',
        'video/mp4',
      );
      if (outputUri == null) return;
      final output = await FFmpegKitConfig.getSafParameterForWrite(outputUri);
      if (output == null || output.isEmpty) {
        _show('ساخت فایل خروجی ممکن نشد.');
        return;
      }

      setState(() {
        _busy = true;
        _progress = 0;
        _inputName = selected.name;
        _status = 'در حال آماده‌سازی تبدیل...';
        _details = 'فایل در حافظه موقت برنامه آماده شده؛ تبدیل آغاز می‌شود.';
        _hardwareTried = true;
      });

      await _runConversion(input, output, hardware: true);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'خطا در دسترسی به فایل';
        _details = e.message ?? e.code;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'خطا';
        _details = '$e';
      });
    }
  }

  Future<void> _runConversion(String input, String output, {required bool hardware}) async {
    final encoder = hardware ? 'h264_mediacodec' : 'libx264';
    final quality = hardware
        ? '-b:v 6M -maxrate 8M -bufsize 12M'
        : '-preset veryfast -crf 23';
    final command =
        '-y -i "$input" -map 0:v:0 -map 0:a? -c:v $encoder $quality '
        '-pix_fmt yuv420p -c:a aac -b:a 192k -movflags +faststart "$output"';

    await FFmpegKit.executeAsync(
      command,
      (Session session) async {
        final code = await session.getReturnCode();
        if (ReturnCode.isSuccess(code)) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _progress = 1;
            _status = 'تبدیل با موفقیت انجام شد';
            _details = 'فایل MP4 در محلی که هنگام ذخیره انتخاب کردی قرار گرفت.';
          });
        } else if (hardware && mounted) {
          setState(() {
            _status = 'این گوشی از این حالت سخت‌افزاری پشتیبانی نکرد؛ تلاش دوباره با حالت سازگار...';
            _details = 'در حال تغییر به تبدیل نرم‌افزاری.';
            _progress = 0;
          });
          await _runConversion(input, output, hardware: false);
        } else if (mounted) {
          final logs = await session.getOutput();
          setState(() {
            _busy = false;
            _status = 'تبدیل انجام نشد';
            _details = (logs ?? 'خطای ناشناخته در موتور تبدیل').trim();
          });
        }
      },
      null,
      (Statistics statistics) {
        if (!mounted) return;
        final seconds = (statistics.getTime() / 1000).toStringAsFixed(1);
        setState(() {
          _status = hardware
              ? 'در حال تبدیل با شتاب‌دهنده سخت‌افزاری'
              : 'در حال تبدیل با حالت سازگار';
          _details = 'زمان پردازش: $seconds ثانیه';
          _progress = 0;
        });
      },
    );
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFD8B36A);
    return Scaffold(
      appBar: AppBar(
        title: const Text('AVK Converter', style: TextStyle(fontWeight: FontWeight.w800)),
        centerTitle: true,
        backgroundColor: const Color(0xFF191B23),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            const SizedBox(height: 18),
            Container(
              height: 150,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  colors: [Color(0xFF29251D), Color(0xFF171820)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: gold.withValues(alpha: .45)),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.movie_creation_outlined, size: 54, color: gold),
                  SizedBox(height: 12),
                  Text('آوای کویر', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
                  SizedBox(height: 4),
                  Text('مبدل سریع ویدئو', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const Text('تبدیل ویدئو به MP4', textAlign: TextAlign.right,
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text(
              'فایل‌های ویدئویی را از گوشی انتخاب کن و نسخه MP4 بگیر.',
              textAlign: TextAlign.right,
              style: TextStyle(color: Colors.white70, height: 1.7),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _busy ? null : _convert,
              icon: const Icon(Icons.video_file_outlined),
              label: Text(_busy ? 'در حال تبدیل...' : 'انتخاب و تبدیل ویدئو'),
              style: FilledButton.styleFrom(
                backgroundColor: gold,
                foregroundColor: const Color(0xFF171717),
                minimumSize: const Size.fromHeight(58),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF191B23),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('وضعیت تبدیل', style: TextStyle(color: gold, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Text(_status, textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (_inputName != null) ...[
                    const SizedBox(height: 8),
                    Text('فایل: $_inputName', textAlign: TextAlign.right,
                        style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  ],
                  const SizedBox(height: 10),
                  if (_busy) const LinearProgressIndicator(),
                  const SizedBox(height: 10),
                  Text(_details, textAlign: TextAlign.right,
                      style: const TextStyle(color: Colors.white60, height: 1.5, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Row(
              textDirection: TextDirection.rtl,
              children: [
                Icon(Icons.offline_bolt_outlined, color: gold),
                SizedBox(width: 8),
                Expanded(child: Text('کاملاً آفلاین؛ فایل‌ها از گوشی خارج نمی‌شوند.',
                    textAlign: TextAlign.right, style: TextStyle(color: Colors.white70))),
              ],
            ),
            const SizedBox(height: 8),
            const Row(
              textDirection: TextDirection.rtl,
              children: [
                Icon(Icons.speed, color: gold),
                SizedBox(width: 8),
                Expanded(child: Text('شتاب‌دهنده سخت‌افزاری در گوشی‌های سازگار، با حالت جایگزین.',
                    textAlign: TextAlign.right, style: TextStyle(color: Colors.white70))),
              ],
            ),
            const SizedBox(height: 28),
            const Text('AVK • AVAYE KAVIR', textAlign: TextAlign.center,
                style: TextStyle(letterSpacing: 2, color: Colors.white38, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
