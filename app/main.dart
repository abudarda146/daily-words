import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const listUrl =
    'https://raw.githubusercontent.com/first20hours/google-10000-english/master/google-10000-english-no-swears.txt';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Daily Words',
        theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Map<String, dynamic>> words = [];
  bool loading = true;
  String? error;

  int get dayNumber =>
      max(0, DateTime.now().difference(DateTime(2026, 12, 7)).inDays);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<String> tr(String t) async {
    try {
      final r = await http.get(Uri.parse(
          'https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(t)}&langpair=en|bn'));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return (j['responseData']['translatedText'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  Future<Map<String, dynamic>> detail(String w) async {
    String meaning = '', example = '';
    try {
      final r = await http.get(
          Uri.parse('https://api.dictionaryapi.dev/api/v2/entries/en/$w'));
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body) as List;
        for (final m in data[0]['meanings']) {
          for (final d in m['definitions']) {
            if (meaning.isEmpty) meaning = (d['definition'] ?? '').toString();
            if (example.isEmpty && d['example'] != null) {
              example = d['example'].toString();
            }
          }
        }
      }
    } catch (_) {}
    final bn = await tr(w);
    final exBn = example.isEmpty ? '' : await tr(example);
    return {
      'word': w,
      'bn': bn,
      'meaning': meaning,
      'example': example,
      'exBn': exBn,
    };
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'day_$dayNumber';
      final cached = prefs.getString(key);
      if (cached != null) {
        words = (jsonDecode(cached) as List)
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else {
        final r = await http.get(Uri.parse(listUrl));
        final all = r.body
            .split('\n')
            .map((e) => e.trim())
            .where((w) => w.length >= 6)
            .toList();
        all.shuffle(Random(42));
        final start = (dayNumber * 10) % (all.length - 10);
        final todays = all.sublist(start, start + 10);
        words = await Future.wait(todays.map(detail));
        await prefs.setString(key, jsonEncode(words));
      }
    } catch (e) {
      error = 'ইন্টারনেট চেক করে আবার চেষ্টা করো';
    }
    setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আজকের ১০টি ইংরেজি শব্দ')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!),
                      const SizedBox(height: 12),
                      ElevatedButton(
                          onPressed: load, child: const Text('আবার চেষ্টা')),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: words.length,
                  itemBuilder: (c, i) {
                    final w = words[i];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${i + 1}. ${w['word']}',
                                style: const TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text('বাংলা: ${w['bn']}',
                                style: const TextStyle(fontSize: 18)),
                            if (w['meaning'] != '') ...[
                              const SizedBox(height: 6),
                              Text('Meaning: ${w['meaning']}'),
                            ],
                            if (w['example'] != '') ...[
                              const SizedBox(height: 6),
                              Text('Example: ${w['example']}',
                                  style: const TextStyle(
                                      fontStyle: FontStyle.italic)),
                              Text('বাক্য: ${w['exBn']}'),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
