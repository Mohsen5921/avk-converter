import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/session.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';

class VideoItem {
  VideoItem(this.name, this.path);
  final String name;
  final String path;
  double progress = 0;
  String status = 'در انتظار';
}

void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const AvkConverterApp()); }

class AvkConverterApp extends StatelessWidget {
  const AvkConverterApp({super.key});
  @override Widget build(BuildContext context) {
    const gold = Color(0xFFD8B36A);
    return MaterialApp(debugShowCheckedModeBanner: false, title: 'AVK Converter',
      theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xFF101116),
        colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark, surface: const Color(0xFF191B23)), useMaterial3: true),
      home: const ConverterHome());
  }
}

class ConverterHome extends StatefulWidget {
  const ConverterHome({super.key});
  @override State<ConverterHome> createState() => _ConverterHomeState();
}

class _ConverterHomeState extends State<ConverterHome> {
  bool _busy = false;
  bool _picking = false;
  double _progress = 0;
  String _status = 'برای شروع، ویدئوها را انتخاب کن';
  String _details = 'تبدیل داخل گوشی انجام می‌شود؛ نیازی به اینترنت نیست.';
  String _format = 'mp4';
  String _quality = 'medium';
  int _current = 0, _total = 0;
  final List<VideoItem> _videos = <VideoItem>[];

  Future<void> _convert() async {
    if (_busy || _picking) return;
    setState(() => _picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: true,
        withReadStream: true,
      );
      if (result == null || result.files.isEmpty) return;
      final temp = await getTemporaryDirectory();
      final folder = Directory(temp.path + '/avk_selected');
      if (!await folder.exists()) await folder.create(recursive: true);
      final videos = <VideoItem>[];
      for (final selected in result.files) {
        final safeName = selected.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final target = File(folder.path + '/' + DateTime.now().microsecondsSinceEpoch.toString() + '_' + safeName);
        if (selected.readStream != null) {
          await selected.readStream!.pipe(target.openWrite());
        } else if (selected.path != null && await File(selected.path!).exists()) {
          await File(selected.path!).copy(target.path);
        } else {
          continue;
        }
        videos.add(VideoItem(selected.name, target.path));
      }
      if (videos.isEmpty) {
        _show('خواندن فایل‌های انتخاب‌شده ممکن نشد؛ دوباره انتخاب کن.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _videos..clear()..addAll(videos);
        _progress = 0;
        _current = 0;
        _total = videos.length;
        _status = 'ویدئوهای انتخاب‌شده آماده‌اند';
        _details = 'برای شروع تبدیل، دکمه شروع را بزن.';
      });
    } on PlatformException catch (e) {
      _show('باز کردن انتخاب‌گر ویدئو ناموفق بود: ' + (e.message ?? e.code));
    } catch (e) {
      _show('خطا در انتخاب ویدئو: ' + e.toString());
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _startConversion() async {
    if (_busy || _videos.isEmpty) return;
    try {
      final base = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final dir = Directory(base.path + '/Movies/AVK Converter');
      if (!await dir.exists()) await dir.create(recursive: true);
      if (!mounted) return;
      setState(() {
        _busy = true;
        _progress = 0;
        _current = 0;
        _total = _videos.length;
        _status = 'در حال تبدیل و ذخیره ویدئوها';
        _details = 'پوشه ذخیره: ' + dir.path;
        for (final item in _videos) {
          item.progress = 0;
          item.status = 'در انتظار';
        }
      });
      final errors = <String>[];
      var completed = 0;
      for (var i = 0; i < _videos.length; i++) {
        if (!mounted) return;
        final item = _videos[i];
        final input = item.path;
        final name = item.name;
        if (!await File(input).exists()) {
          errors.add(name);
          item.status = 'فایل قابل خواندن نیست';
          completed++;
          continue;
        }
        setState(() {
          _current = i + 1;
          _status = 'در حال تبدیل: ' + name;
          item.status = 'در حال تبدیل';
        });
        final baseName = name.replaceFirst(RegExp(r'\.[^.]+$'), '').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        var output = dir.path + '/' + baseName + '.' + _format;
        var suffix = 1;
        while (await File(output).exists()) {
          output = dir.path + '/' + baseName + '-' + suffix.toString() + '.' + _format;
          suffix++;
        }
        final duration = await _durationSeconds(input);
        final ok = await _runConversion(input, output, duration, i);
        if (!ok) {
          errors.add(name);
          item.status = 'خطا در تبدیل';
          try { await File(output).delete(); } catch (_) {}
        } else {
          item.progress = 1;
          item.status = 'ذخیره شد';
        }
        completed++;
        if (mounted) setState(() => _progress = completed / _videos.length);
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = 1;
        _status = errors.isEmpty ? 'همه ویدئوها ذخیره شدند' : 'تبدیل تمام شد؛ بعضی فایل‌ها خطا داشتند';
        _details = 'موفق: ' + (_videos.length - errors.length).toString() + ' از ' + _videos.length.toString() + '\nپوشه: ' + dir.path + (errors.isEmpty ? '' : '\nناموفق: ' + errors.join('، '));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _status = 'خطا'; _details = e.toString(); });
    }
  }

  Future<double?> _durationSeconds(String input) async {
    try {
      final session = await FFprobeKit.getMediaInformation(input);
      final info = await session.getMediaInformation();
      final seconds = double.tryParse(info?.getDuration() ?? '');
      if (seconds != null && seconds > 0) return seconds;
    } catch (_) {}
    return null;
  }

  Future<bool> _runConversion(String input, String output, double? duration, int itemIndex) async {
    final crf = _quality == 'low' ? 28 : (_quality == 'high' ? 18 : 23);
    final command = '-y -i "' + input + '" -map 0:v:0 -map 0:a? -c:v libx264 -preset veryfast -crf ' + crf.toString() + ' -pix_fmt yuv420p -c:a aac -b:a 192k "' + output + '"';
    final completer = Completer<bool>();
    await FFmpegKit.executeAsync(command, (Session session) async {
      final code = await session.getReturnCode();
      if (!completer.isCompleted) completer.complete(ReturnCode.isSuccess(code));
    }, null, (Statistics statistics) {
      if (!mounted || duration == null || duration <= 0) return;
      final fraction = (statistics.getTime() / (duration * 1000)).clamp(0.0, 1.0);
      final overall = (_current - 1 + fraction) / (_total == 0 ? 1 : _total);
      setState(() {
        _progress = overall;
        _videos[itemIndex].progress = fraction;
        _details = 'پیشرفت این ویدئو: ' + (fraction * 100).round().toString() + '٪  •  مجموع: ' + (overall * 100).round().toString() + '٪';
      });
    });
    return completer.future;
  }

  void _show(String message) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))); }

  @override Widget build(BuildContext context) {
    const gold = Color(0xFFD8B36A);
    return Scaffold(
      appBar: AppBar(title: const Text('AVK Converter', style: TextStyle(fontWeight: FontWeight.w800)), centerTitle: true, backgroundColor: const Color(0xFF191B23)),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(22), children: [
        const SizedBox(height: 12),
        Container(height: 145, decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), gradient: const LinearGradient(colors: [Color(0xFF29251D), Color(0xFF171820)]), border: Border.all(color: gold.withValues(alpha: .45))),
          child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.movie_creation_outlined, size: 52, color: gold), SizedBox(height: 10), Text('آوای کویر', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)), SizedBox(height: 4), Text('مبدل سریع ویدئو', style: TextStyle(color: Colors.white70))])),
        const SizedBox(height: 24),
        const Text('تنظیمات خروجی', textAlign: TextAlign.right, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Row(textDirection: TextDirection.rtl, children: [const Expanded(child: Text('فرمت فایل', textAlign: TextAlign.right)), DropdownButton<String>(value: _format, items: const [DropdownMenuItem(value: 'mp4', child: Text('MP4')), DropdownMenuItem(value: 'mkv', child: Text('MKV')), DropdownMenuItem(value: 'mov', child: Text('MOV'))], onChanged: _busy ? null : (v) { if (v != null) setState(() => _format = v); })]),
        Row(textDirection: TextDirection.rtl, children: [const Expanded(child: Text('کیفیت خروجی', textAlign: TextAlign.right)), DropdownButton<String>(value: _quality, items: const [DropdownMenuItem(value: 'low', child: Text('کم‌حجم')), DropdownMenuItem(value: 'medium', child: Text('متوسط')), DropdownMenuItem(value: 'high', child: Text('کیفیت بالا'))], onChanged: _busy ? null : (v) { if (v != null) setState(() => _quality = v); })]),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: (_busy || _picking) ? null : _convert, icon: const Icon(Icons.video_library_outlined), label: Text(_picking ? 'در حال باز کردن گالری...' : 'انتخاب چند ویدئو از گالری'),
          style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: const Color(0xFF171717), minimumSize: const Size.fromHeight(58), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
        if (_videos.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('ویدئوهای انتخاب‌شده (' + _videos.length.toString() + ')', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          ..._videos.map((item) => Container(
            margin: const EdgeInsets.only(bottom: 9),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFF191B23), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Row(textDirection: TextDirection.rtl, children: [
                const Icon(Icons.video_file_outlined, color: gold),
                const SizedBox(width: 8),
                Expanded(child: Text(item.name, textAlign: TextAlign.right, maxLines: 2, overflow: TextOverflow.ellipsis)),
                Text((item.progress * 100).round().toString() + '٪', style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: item.progress, minHeight: 6),
              const SizedBox(height: 5),
              Text(item.status, textAlign: TextAlign.right, style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ]),
          )),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _startConversion,
            icon: const Icon(Icons.play_arrow),
            label: Text(_busy ? 'در حال تبدیل...' : 'شروع تبدیل و ذخیره همه'),
            style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: const Color(0xFF171717), minimumSize: const Size.fromHeight(52)),
          ),
        ],
        const SizedBox(height: 22),
        Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: const Color(0xFF191B23), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const Text('وضعیت تبدیل', style: TextStyle(color: gold, fontWeight: FontWeight.bold)), const SizedBox(height: 12),
            Text(_status, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (_total > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('ویدئوی ' + _current.toString() + ' از ' + _total.toString(), textAlign: TextAlign.right, style: const TextStyle(color: Colors.white60, fontSize: 12))),
            const SizedBox(height: 12), LinearProgressIndicator(value: _progress > 0 ? _progress : null, minHeight: 7), const SizedBox(height: 8),
            Text((_progress * 100).round().toString() + '٪', textAlign: TextAlign.left, style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8), Text(_details, textAlign: TextAlign.right, style: const TextStyle(color: Colors.white60, height: 1.5, fontSize: 12)),
          ])),
        const SizedBox(height: 16),
        const Row(textDirection: TextDirection.rtl, children: [Icon(Icons.folder_outlined, color: gold), SizedBox(width: 8), Expanded(child: Text('فایل‌ها در پوشه AVK Converter ذخیره می‌شوند.', textAlign: TextAlign.right, style: TextStyle(color: Colors.white70)))]),
        const SizedBox(height: 8),
        const Row(textDirection: TextDirection.rtl, children: [Icon(Icons.offline_bolt_outlined, color: gold), SizedBox(width: 8), Expanded(child: Text('کاملاً آفلاین؛ فایل‌ها از گوشی خارج نمی‌شوند.', textAlign: TextAlign.right, style: TextStyle(color: Colors.white70)))]),
        const SizedBox(height: 26), const Text('AVK • AVAYE KAVIR', textAlign: TextAlign.center, style: TextStyle(letterSpacing: 2, color: Colors.white38, fontSize: 11)),
      ])),
    );
  }
}
