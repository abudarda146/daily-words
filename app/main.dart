import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const listUrl =
    'https://raw.githubusercontent.com/first20hours/google-10000-english/master/google-10000-english-no-swears.txt';

final FlutterLocalNotificationsPlugin notif = FlutterLocalNotificationsPlugin();
final FlutterTts tts = FlutterTts();
final ValueNotifier<bool> darkMode = ValueNotifier(false);
final ValueNotifier<double> fontScale = ValueNotifier(1.0);

Future<void> initNotif() async {
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Dhaka'));
  const init = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'));
  await notif.initialize(init);
  await notif
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

Future<void> scheduleDaily(int h, int m) async {
  await notif.cancelAll();
  final now = tz.TZDateTime.now(tz.local);
  var t = tz.TZDateTime(tz.local, now.year, now.month, now.day, h, m);
  if (t.isBefore(now)) t = t.add(const Duration(days: 1));
  await notif.zonedSchedule(
    1,
    'Daily Words',
    'আজকের ২০টি নতুন শব্দ অপেক্ষা করছে। শিখতে অ্যাপ খুলুন!',
    t,
    const NotificationDetails(
      android: AndroidNotificationDetails('daily', 'Daily words',
          channelDescription: 'Daily reminder',
          importance: Importance.high,
          priority: Priority.high),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    uiLocalNotificationDateInterpretation:
        UILocalNotificationDateInterpretation.absoluteTime,
    matchDateTimeComponents: DateTimeComponents.time,
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final p = await SharedPreferences.getInstance();
  darkMode.value = p.getBool('dark') ?? false;
  fontScale.value = p.getDouble('font') ?? 1.0;
  try {
    await initNotif();
  } catch (_) {}
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: darkMode,
      builder: (c, d, _) => ValueListenableBuilder<double>(
        valueListenable: fontScale,
        builder: (c, f, _) => MaterialApp(
          title: 'Daily Words',
          debugShowCheckedModeBanner: false,
          themeMode: d ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
          darkTheme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: Brightness.dark,
              useMaterial3: true),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(f)),
            child: child!,
          ),
          home: const HomePage(),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late SharedPreferences prefs;
  bool ready = false;
  bool loading = true;
  String? error;
  String progress = '';
  int today = 0;
  int dayIndex = 0;
  List<Map<String, dynamic>> dayWords = [];
  List<Map<String, dynamic>> favs = [];
  Set<String> learned = {};
  Set<int> opened = {};
  bool notifOn = true;
  int nh = 8;
  int nm = 0;

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    final n = DateTime.now();
    final nd = DateTime(n.year, n.month, n.day);
    var s = prefs.getString('start');
    if (s == null) {
      s = nd.toIso8601String().substring(0, 10);
      await prefs.setString('start', s);
    }
    today = nd.difference(DateTime.parse(s)).inDays;
    dayIndex = today;
    learned = (prefs.getStringList('learned') ?? []).toSet();
    favs = (prefs.getStringList('favs') ?? [])
        .map((e) => Map<String, dynamic>.from(jsonDecode(e)))
        .toList();
    opened = (prefs.getStringList('opened') ?? []).map(int.parse).toSet();
    opened.add(today);
    await prefs.setStringList('opened', opened.map((e) => '$e').toList());
    notifOn = prefs.getBool('notifOn') ?? true;
    nh = prefs.getInt('nh') ?? 8;
    nm = prefs.getInt('nm') ?? 0;
    if (notifOn) {
      try {
        await scheduleDaily(nh, nm);
      } catch (_) {}
    }
    setState(() => ready = true);
    await loadDay(dayIndex);
  }

  int get streak {
    var c = 0;
    var d = today;
    while (opened.contains(d)) {
      c++;
      d--;
    }
    return c;
  }

  Future<String> tr(String t) async {
    try {
      final r = await http
          .get(Uri.parse(
              'https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(t)}&langpair=en|bn'))
          .timeout(const Duration(seconds: 12));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final s = (j['responseData']['translatedText'] ?? '').toString();
      if (s.contains('MYMEMORY') || s.toLowerCase() == t.toLowerCase()) {
        return '';
      }
      return s;
    } catch (_) {
      return '';
    }
  }

  Future<Map<String, dynamic>?> detail(String w) async {
    String meaning = '';
    String example = '';
    try {
      final r = await http
          .get(Uri.parse('https://api.dictionaryapi.dev/api/v2/entries/en/$w'))
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.body) as List;
      for (final e in data) {
        for (final m in e['meanings']) {
          for (final d in m['definitions']) {
            if (meaning.isEmpty) meaning = (d['definition'] ?? '').toString();
            if (example.isEmpty && d['example'] != null) {
              example = d['example'].toString();
            }
          }
        }
      }
    } catch (_) {
      return null;
    }
    if (meaning.isEmpty || example.isEmpty) return null;
    final bn = await tr(w);
    if (bn.isEmpty) return null;
    final exBn = await tr(example);
    return {
      'word': w,
      'bn': bn,
      'meaning': meaning,
      'example': example,
      'exBn': exBn,
    };
  }

  Future<List<Map<String, dynamic>>> generate() async {
    var list = prefs.getString('wordlist');
    if (list == null) {
      final r = await http.get(Uri.parse(listUrl));
      if (r.statusCode != 200) throw Exception('list');
      list = r.body;
      await prefs.setString('wordlist', list);
    }
    final used = (prefs.getStringList('used') ?? []).toSet();
    final all = list
        .split('\n')
        .map((e) => e.trim())
        .where((w) => w.length >= 5 && RegExp(r'^[a-z]+$').hasMatch(w))
        .toList();
    all.shuffle(Random(42));
    final pool = all.where((w) => !used.contains(w)).toList();
    final got = <Map<String, dynamic>>[];
    var p = 0;
    var batches = 0;
    while (got.length < 20 && p < pool.length && batches < 25) {
      final end = min(p + 8, pool.length);
      final batch = pool.sublist(p, end);
      p = end;
      batches++;
      if (mounted) {
        setState(() => progress = '${got.length}/20 শব্দ তৈরি হচ্ছে...');
      }
      final res = await Future.wait(batch.map(detail));
      for (final r in res) {
        if (r != null && got.length < 20) got.add(r);
      }
    }
    if (got.isEmpty) throw Exception('empty');
    for (var i = 0; i < got.length; i++) {
      got[i]['type'] = i < 10 ? 'en' : 'bn';
    }
    used.addAll(pool.sublist(0, p));
    await prefs.setStringList('used', used.toList());
    return got;
  }

  Future<void> loadDay(int d) async {
    setState(() {
      loading = true;
      error = null;
      progress = 'শব্দ তৈরি হচ্ছে... (প্রথমবার ১ মিনিটের মতো লাগতে পারে)';
    });
    try {
      final key = 'day_$d';
      final c = prefs.getString(key);
      if (c != null) {
        dayWords = (jsonDecode(c) as List)
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else {
        dayWords = await generate();
        await prefs.setString(key, jsonEncode(dayWords));
      }
    } catch (e) {
      error = 'ইন্টারনেট চেক করে আবার চেষ্টা করো';
      dayWords = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> speak(Map<String, dynamic> e) async {
    try {
      final en = e['type'] == 'en';
      await tts.setLanguage(en ? 'en-US' : 'bn-BD');
      await tts.speak(en ? e['word'] : e['bn']);
    } catch (_) {}
  }

  Future<void> toggleLearned(String id) async {
    setState(() {
      if (!learned.add(id)) learned.remove(id);
    });
    await prefs.setStringList('learned', learned.toList());
  }

  Future<void> toggleFav(Map<String, dynamic> e) async {
    setState(() {
      final i = favs.indexWhere(
          (f) => f['word'] == e['word'] && f['type'] == e['type']);
      if (i >= 0) {
        favs.removeAt(i);
      } else {
        favs.add(Map<String, dynamic>.from(e));
      }
    });
    await prefs.setStringList('favs', favs.map((e) => jsonEncode(e)).toList());
  }

  Widget card(Map<String, dynamic> e) {
    final String type = e['type'] as String;
    final id = '$type:${e['word']}';
    final isEn = type == 'en';
    final isLearned = learned.contains(id);
    final isFav =
        favs.any((f) => f['word'] == e['word'] && f['type'] == type);
    final s1 = isEn ? e['example'] : e['exBn'];
    final s2 = isEn ? e['exBn'] : e['example'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(isEn ? e['word'] : e['bn'],
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                    onPressed: () => speak(e),
                    icon: const Icon(Icons.volume_up)),
                IconButton(
                    onPressed: () => toggleFav(e),
                    icon: Icon(isFav ? Icons.star : Icons.star_border,
                        color: isFav ? Colors.amber : null)),
                IconButton(
                    onPressed: () => toggleLearned(id),
                    icon: Icon(
                        isLearned
                            ? Icons.check_circle
                            : Icons.check_circle_outline,
                        color: isLearned ? Colors.green : null)),
              ],
            ),
            Text(isEn ? 'বাংলা: ${e['bn']}' : 'English: ${e['word']}',
                style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 6),
            Text('Meaning: ${e['meaning']}'),
            const SizedBox(height: 6),
            Text('$s1', style: const TextStyle(fontStyle: FontStyle.italic)),
            Text('$s2'),
          ],
        ),
      ),
    );
  }

  Widget listFor(String type) {
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            const SizedBox(height: 12),
            ElevatedButton(
                onPressed: () => loadDay(dayIndex),
                child: const Text('আবার চেষ্টা')),
          ],
        ),
      );
    }
    final items = dayWords.where((e) => e['type'] == type).toList();
    if (items.isEmpty) {
      return const Center(child: Text('কোনো শব্দ পাওয়া যায়নি'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: items.length,
      itemBuilder: (c, i) => card(items[i]),
    );
  }

  Widget favList() {
    if (favs.isEmpty) {
      return const Center(child: Text('তারা চিহ্ন দেওয়া শব্দ এখানে জমা থাকবে'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: favs.length,
      itemBuilder: (c, i) => card(favs[i]),
    );
  }

  Future<void> changeDay(int d) async {
    dayIndex = d;
    await loadDay(d);
  }

  void openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, ss) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('রোজকার নোটিফিকেশন'),
                  value: notifOn,
                  onChanged: (v) async {
                    notifOn = v;
                    await prefs.setBool('notifOn', v);
                    try {
                      if (v) {
                        await scheduleDaily(nh, nm);
                      } else {
                        await notif.cancelAll();
                      }
                    } catch (_) {}
                    ss(() {});
                  },
                ),
                ListTile(
                  title: Text(
                      'সময়: ${TimeOfDay(hour: nh, minute: nm).format(c)}'),
                  trailing: const Icon(Icons.access_time),
                  onTap: () async {
                    final t = await showTimePicker(
                        context: c,
                        initialTime: TimeOfDay(hour: nh, minute: nm));
                    if (t != null) {
                      nh = t.hour;
                      nm = t.minute;
                      await prefs.setInt('nh', nh);
                      await prefs.setInt('nm', nm);
                      if (notifOn) {
                        try {
                          await scheduleDaily(nh, nm);
                        } catch (_) {}
                      }
                      ss(() {});
                    }
                  },
                ),
                SwitchListTile(
                  title: const Text('ডার্ক মোড'),
                  value: darkMode.value,
                  onChanged: (v) async {
                    darkMode.value = v;
                    await prefs.setBool('dark', v);
                    ss(() {});
                  },
                ),
                const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(left: 16),
                      child: Text('লেখার সাইজ'),
                    )),
                Slider(
                  value: fontScale.value,
                  min: 0.8,
                  max: 1.6,
                  divisions: 8,
                  onChanged: (v) async {
                    fontScale.value = v;
                    await prefs.setDouble('font', v);
                    ss(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final learnedToday = dayWords
        .where((e) => learned.contains('${e['type']}:${e['word']}'))
        .length;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Daily Words'),
          actions: [
            IconButton(
                onPressed: openSettings, icon: const Icon(Icons.settings)),
          ],
          bottom: const TabBar(tabs: [
            Tab(text: 'ইংরেজি'),
            Tab(text: 'বাংলা'),
            Tab(text: 'সেভ করা'),
          ]),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    IconButton(
                        onPressed:
                            dayIndex > 0 ? () => changeDay(dayIndex - 1) : null,
                        icon: const Icon(Icons.chevron_left)),
                    Expanded(
                      child: Text(
                        dayIndex == today
                            ? 'আজ  •  🔥 $streak দিন  •  শেখা $learnedToday/20'
                            : '${today - dayIndex} দিন আগের শব্দ  •  শেখা $learnedToday/20',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                        onPressed: dayIndex < today
                            ? () => changeDay(dayIndex + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right)),
                  ],
                ),
              ),
              Expanded(
                child: loading
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 16),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 24),
                              child: Text(progress, textAlign: TextAlign.center),
                            ),
                          ],
                        ),
                      )
                    : TabBarView(
                        children: [
                          listFor('en'),
                          listFor('bn'),
                          favList(),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
