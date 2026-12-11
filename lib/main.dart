import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

const bannerId = 'ca-app-pub-5194016566052034/8476232606';
const interId = 'ca-app-pub-5194016566052034/4536987597';

final themes = <(String, Color, Brightness)>[
  ('كلاسيكي', Color(0xFF2196F3), Brightness.dark),
  ('بنفسجي', Color(0xFF7C3AED), Brightness.dark),
  ('غروب', Color(0xFFF97316), Brightness.dark),
  ('زمرد', Color(0xFF10B981), Brightness.dark),
  ('فاتح', Color(0xFF2196F3), Brightness.light),
];

class Song {
  final int id, albumId, dur, added;
  final String uri, t, a, al;
  Song(this.id, this.albumId, this.dur, this.added, this.uri, this.t, this.a, this.al);
}

class Store extends ChangeNotifier {
  late SharedPreferences p;
  final q = OnAudioQuery();
  final eq = AndroidEqualizer();
  final loud = AndroidLoudnessEnhancer();
  late final AudioPlayer player = AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: [loud, eq]));
  List<Song> songs = [];
  List<Song> queue = [];
  Map<String, dynamic> edits = {}, counts = {};
  Map<String, List<int>> pls = {};
  String sort = 'new';
  int theme = 0, plays = 0;
  bool loading = true, granted = false;
  InterstitialAd? inter;
  Timer? sleep;
  DateTime? sleepAt;

  Future<void> load() async {
    p = await SharedPreferences.getInstance();
    edits = jsonDecode(p.getString('edits') ?? '{}');
    counts = jsonDecode(p.getString('counts') ?? '{}');
    pls = (jsonDecode(p.getString('pls') ?? '{}') as Map).map((k, v) => MapEntry(k as String, List<int>.from(v)));
    sort = p.getString('sort') ?? 'new';
    theme = p.getInt('theme') ?? 0;
    eq.setEnabled(true);
    loud.setEnabled(true);
    player.currentIndexStream.listen((i) {
      if (i == null || i >= queue.length) return;
      final k = '${queue[i].id}';
      counts[k] = (counts[k] ?? 0) + 1;
      p.setString('counts', jsonEncode(counts));
    });
    loadInter();
  }

  Future<void> scan() async {
    loading = true;
    notifyListeners();
    await Permission.notification.request();
    granted = await q.checkAndRequest(retryRequest: true);
    if (granted) {
      final r = await q.querySongs(sortType: SongSortType.DATE_ADDED, orderType: OrderType.DESC_OR_GREATER, uriType: UriType.EXTERNAL, ignoreCase: true);
      songs = r.where((s) => (s.isMusic ?? true) && (s.duration ?? 0) > 5000 && s.uri != null).map((s) {
        final e = edits['${s.id}'] ?? {};
        String clean(String? v) => v == null || v == '<unknown>' ? '' : v;
        return Song(s.id, s.albumId ?? 0, s.duration ?? 0, s.dateAdded ?? 0, s.uri!, e['t'] ?? s.title, e['a'] ?? clean(s.artist), e['al'] ?? clean(s.album));
      }).toList();
    }
    loading = false;
    notifyListeners();
  }

  List<Song> sorted(List<Song> l) {
    final c = [...l];
    switch (sort) {
      case 'plays':
        c.sort((x, y) => ((counts['${y.id}'] ?? 0) as int).compareTo((counts['${x.id}'] ?? 0) as int));
      case 'az':
        c.sort((x, y) => x.t.compareTo(y.t));
      case 'artist':
        c.sort((x, y) => (x.a.isEmpty ? 'ي' : x.a).compareTo(y.a.isEmpty ? 'ي' : y.a));
      case 'long':
        c.sort((x, y) => y.dur.compareTo(x.dur));
      default:
        c.sort((x, y) => y.added.compareTo(x.added));
    }
    return c;
  }

  void setSort(String s) {
    sort = s;
    p.setString('sort', s);
    notifyListeners();
  }

  void setTheme(int i) {
    theme = i;
    p.setInt('theme', i);
    notifyListeners();
  }

  void loadInter() {
    InterstitialAd.load(
      adUnitId: interId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(onAdLoaded: (a) => inter = a, onAdFailedToLoad: (_) => inter = null),
    );
  }

  Future<void> play(List<Song> l, int i) async {
    queue = l;
    await player.setAudioSource(
      ConcatenatingAudioSource(
        children: l
            .map((s) => AudioSource.uri(Uri.parse(s.uri),
                tag: MediaItem(id: '${s.id}', title: s.t, artist: s.a.isEmpty ? 'فنان غير معروف' : s.a, album: s.al, artUri: Uri.parse('content://media/external/audio/albumart/${s.albumId}'))))
            .toList(),
      ),
      initialIndex: i,
    );
    plays++;
    final ad = inter;
    if (plays % 4 == 0 && ad != null) {
      inter = null;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (a) {
          a.dispose();
          player.play();
          loadInter();
        },
        onAdFailedToShowFullScreenContent: (a, _) {
          a.dispose();
          player.play();
          loadInter();
        },
      );
      ad.show();
    } else {
      player.play();
    }
    notifyListeners();
  }

  Future<void> edit(Song s, String t, String a, String al) async {
    edits['${s.id}'] = {'t': t, 'a': a, 'al': al};
    await p.setString('edits', jsonEncode(edits));
    await scan();
  }

  void savePls() {
    p.setString('pls', jsonEncode(pls));
    notifyListeners();
  }

  void setSleep(int? min) {
    sleep?.cancel();
    sleepAt = null;
    if (min != null) {
      sleepAt = DateTime.now().add(Duration(minutes: min));
      sleep = Timer(Duration(minutes: min), () {
        player.pause();
        sleepAt = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }
}

late Store st;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(androidNotificationChannelId: 'com.sada.audio', androidNotificationChannelName: 'التشغيل', androidNotificationOngoing: true);
  MobileAds.instance.initialize();
  st = Store();
  await st.load();
  runApp(const SadaApp());
  st.scan();
}

class SadaApp extends StatelessWidget {
  const SadaApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: st,
        builder: (c, _) {
          final t = themes[st.theme];
          final dark = t.$3 == Brightness.dark;
          return MaterialApp(
            title: 'صدى',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(useMaterial3: true, colorSchemeSeed: t.$2, brightness: t.$3, scaffoldBackgroundColor: dark ? Colors.black : null),
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const Home(),
          );
        },
      );
}

String fmt(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

Widget art(int id, double size, {double r = 14}) => ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: SizedBox(
        width: size,
        height: size,
        child: QueryArtworkWidget(
          id: id,
          type: ArtworkType.AUDIO,
          artworkBorder: BorderRadius.zero,
          artworkWidth: size,
          artworkHeight: size,
          size: size > 100 ? 800 : 200,
          nullArtworkWidget: Builder(builder: (c) => Container(color: Theme.of(c).colorScheme.surfaceContainerHighest, child: Icon(Icons.music_note_rounded, size: size * .5, color: Theme.of(c).colorScheme.outline))),
        ),
      ),
    );

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  bool searching = false;
  String query = '';
  final tabs = ['الأغاني', 'قوائم التشغيل', 'الفنانون', 'الألبومات'];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: st,
      builder: (c, _) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(children: [
                Expanded(
                  child: searching
                      ? TextField(autofocus: true, decoration: const InputDecoration(hintText: 'ابحث باسم الأغنية أو الفنان', border: InputBorder.none), onChanged: (v) => setState(() => query = v.toLowerCase()))
                      : Text('صدى', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: cs.primary)),
                ),
                IconButton(icon: Icon(searching ? Icons.close : Icons.search_rounded), onPressed: () => setState(() {
                      searching = !searching;
                      query = '';
                    })),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.sort_rounded),
                  initialValue: st.sort,
                  onSelected: st.setSort,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'plays', child: Text('الأكثر تشغيلًا')),
                    PopupMenuItem(value: 'az', child: Text('من أ إلى ي')),
                    PopupMenuItem(value: 'new', child: Text('الأحدث')),
                    PopupMenuItem(value: 'artist', child: Text('الفنان')),
                    PopupMenuItem(value: 'long', child: Text('الأطول مدة')),
                  ],
                ),
                IconButton(icon: const Icon(Icons.settings_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Settings()))),
              ]),
            ),
            SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                itemCount: tabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ChoiceChip(
                  label: Text(tabs[i]),
                  selected: tab == i,
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  onSelected: (_) => setState(() => tab = i),
                ),
              ),
            ),
            Expanded(child: body()),
          ]),
        ),
        bottomNavigationBar: const Column(mainAxisSize: MainAxisSize.min, children: [AdBanner(), MiniPlayer()]),
      ),
    );
  }

  Widget body() {
    if (st.loading) return const Center(child: CircularProgressIndicator());
    if (!st.granted) return Center(child: FilledButton(onPressed: st.scan, child: const Text('السماح بالوصول إلى الأغاني')));
    final list = st.songs.where((s) => '${s.t} ${s.a} ${s.al}'.toLowerCase().contains(query)).toList();
    switch (tab) {
      case 1:
        return ListView(children: [
          ListTile(leading: const CircleAvatar(child: Icon(Icons.add)), title: const Text('قائمة تشغيل جديدة'), onTap: () => newPlaylist(context, null)),
          ...st.pls.keys.map((n) => ListTile(
                leading: const CircleAvatar(child: Icon(Icons.queue_music_rounded)),
                title: Text(n),
                subtitle: Text('${st.pls[n]!.length} أغنية'),
                trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () {
                  st.pls.remove(n);
                  st.savePls();
                }),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SongsPage(title: n, playlist: n))),
              )),
        ]);
      case 2:
      case 3:
        final g = <String, List<Song>>{};
        for (final s in list) {
          final k = tab == 2 ? s.a : s.al;
          g.putIfAbsent(k.isEmpty ? 'غير معروف' : k, () => []).add(s);
        }
        final keys = g.keys.toList()..sort();
        return ListView.builder(
          itemCount: keys.length,
          itemBuilder: (_, i) => ListTile(
            leading: art(g[keys[i]]!.first.id, 50),
            title: Text(keys[i]),
            subtitle: Text('${g[keys[i]]!.length} أغنية'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SongsPage(title: keys[i], fixed: g[keys[i]]))),
          ),
        );
      default:
        return SongList(songs: st.sorted(list));
    }
  }
}

class SongList extends StatelessWidget {
  final List<Song> songs;
  final String? playlist;
  const SongList({super.key, required this.songs, this.playlist});
  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) return const Center(child: Text('لا توجد أغاني'));
    return StreamBuilder<int?>(
      stream: st.player.currentIndexStream,
      builder: (c, snap) {
        final cur = snap.data != null && snap.data! < st.queue.length ? st.queue[snap.data!].id : -1;
        return ListView.builder(
          itemCount: songs.length,
          itemExtent: 76,
          itemBuilder: (_, i) {
            final s = songs[i];
            final on = s.id == cur;
            return ListTile(
              leading: art(s.id, 54),
              title: Text(s.t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: on ? Theme.of(c).colorScheme.primary : null)),
              subtitle: Text([s.a.isEmpty ? 'فنان غير معروف' : s.a, fmt(s.dur)].join(' - '), maxLines: 1),
              onTap: () => st.play(songs, i),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') editSong(c, s);
                  if (v == 'pl') addToPlaylist(c, s);
                  if (v == 'rm') {
                    st.pls[playlist]!.remove(s.id);
                    st.savePls();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('تعديل الاسم والفنان والألبوم')),
                  const PopupMenuItem(value: 'pl', child: Text('إضافة إلى قائمة تشغيل')),
                  if (playlist != null) const PopupMenuItem(value: 'rm', child: Text('إزالة من القائمة')),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class SongsPage extends StatelessWidget {
  final String title;
  final String? playlist;
  final List<Song>? fixed;
  const SongsPage({super.key, required this.title, this.playlist, this.fixed});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: st,
        builder: (c, _) {
          final l = fixed ?? st.pls[playlist]!.map((id) => st.songs.where((s) => s.id == id)).expand((e) => e).toList();
          return Scaffold(
            appBar: AppBar(title: Text(title), actions: [if (l.isNotEmpty) IconButton(icon: const Icon(Icons.play_circle_fill_rounded, size: 34), onPressed: () => st.play(l, 0))]),
            body: SongList(songs: l, playlist: playlist),
            bottomNavigationBar: const MiniPlayer(),
          );
        },
      );
}

void editSong(BuildContext c, Song s) {
  final t = TextEditingController(text: s.t), a = TextEditingController(text: s.a), al = TextEditingController(text: s.al);
  showDialog(
    context: c,
    builder: (d) => AlertDialog(
      title: const Text('تعديل البيانات'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: t, decoration: const InputDecoration(labelText: 'اسم الأغنية')),
        TextField(controller: a, decoration: const InputDecoration(labelText: 'الفنان')),
        TextField(controller: al, decoration: const InputDecoration(labelText: 'الألبوم')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          st.edit(s, t.text.trim().isEmpty ? s.t : t.text.trim(), a.text.trim(), al.text.trim());
          Navigator.pop(d);
        }, child: const Text('حفظ')),
      ],
    ),
  );
}

void newPlaylist(BuildContext c, Song? s) {
  final n = TextEditingController();
  showDialog(
    context: c,
    builder: (d) => AlertDialog(
      title: const Text('قائمة تشغيل جديدة'),
      content: TextField(controller: n, autofocus: true, decoration: const InputDecoration(hintText: 'اسم القائمة')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () {
          final v = n.text.trim();
          if (v.isEmpty) return;
          st.pls[v] = [if (s != null) s.id];
          st.savePls();
          Navigator.pop(d);
        }, child: const Text('إنشاء')),
      ],
    ),
  );
}

void addToPlaylist(BuildContext c, Song s) {
  showModalBottomSheet(
    context: c,
    builder: (d) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(leading: const Icon(Icons.add), title: const Text('قائمة جديدة'), onTap: () {
          Navigator.pop(d);
          newPlaylist(c, s);
        }),
        ...st.pls.keys.map((n) => ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: Text(n),
              trailing: st.pls[n]!.contains(s.id) ? const Icon(Icons.check) : null,
              onTap: () {
                if (!st.pls[n]!.contains(s.id)) st.pls[n]!.add(s.id);
                st.savePls();
                Navigator.pop(d);
              },
            )),
      ]),
    ),
  );
}

class AdBanner extends StatefulWidget {
  const AdBanner({super.key});
  @override
  State<AdBanner> createState() => _BannerState();
}

class _BannerState extends State<AdBanner> {
  BannerAd? ad;
  bool ok = false;
  @override
  void initState() {
    super.initState();
    ad = BannerAd(adUnitId: bannerId, size: AdSize.banner, request: const AdRequest(), listener: BannerAdListener(onAdLoaded: (_) => setState(() => ok = true), onAdFailedToLoad: (a, _) => a.dispose()))..load();
  }

  @override
  void dispose() {
    ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ok ? SizedBox(height: 50, child: AdWidget(ad: ad!)) : const SizedBox.shrink();
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamBuilder<SequenceState?>(
      stream: st.player.sequenceStateStream,
      builder: (c, snap) {
        final m = snap.data?.currentSource?.tag as MediaItem?;
        if (m == null) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const PlayerPage())),
          child: Container(
            decoration: BoxDecoration(color: cs.primaryContainer.withOpacity(.35), borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
            padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.of(c).padding.bottom),
            child: Row(children: [
              art(int.parse(m.id), 52),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text(m.artist ?? '', maxLines: 1, style: TextStyle(color: cs.outline, fontSize: 13)),
              ])),
              IconButton(icon: const Icon(Icons.skip_next_rounded), onPressed: st.player.seekToNext),
              StreamBuilder<PlayerState>(
                stream: st.player.playerStateStream,
                builder: (_, s) => IconButton.outlined(
                  icon: Icon(s.data?.playing == true ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  onPressed: () => st.player.playing ? st.player.pause() : st.player.play(),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = st.player;
    return Scaffold(
      appBar: AppBar(leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32), onPressed: () => Navigator.pop(context))),
      body: StreamBuilder<SequenceState?>(
        stream: p.sequenceStateStream,
        builder: (c, snap) {
          final m = snap.data?.currentSource?.tag as MediaItem?;
          if (m == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(children: [
              const Spacer(),
              AspectRatio(aspectRatio: 1, child: LayoutBuilder(builder: (_, b) => art(int.parse(m.id), b.maxWidth, r: 24))),
              const Spacer(),
              Align(alignment: Alignment.centerRight, child: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700))),
              Align(alignment: Alignment.centerRight, child: Text(m.artist ?? '', style: TextStyle(color: cs.outline, fontSize: 16))),
              const SizedBox(height: 20),
              StreamBuilder<Duration>(
                stream: p.positionStream,
                builder: (_, s) {
                  final pos = s.data ?? Duration.zero, dur = p.duration ?? Duration.zero;
                  return Column(children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Slider(value: pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble(), max: dur.inMilliseconds.toDouble().clamp(1, double.infinity), onChanged: (v) => p.seek(Duration(milliseconds: v.toInt()))),
                    ),
                    Directionality(textDirection: TextDirection.ltr, child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(fmt(pos.inMilliseconds)), Text(fmt(dur.inMilliseconds))])),
                  ]);
                },
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  IconButton(iconSize: 44, icon: const Icon(Icons.fast_rewind_rounded), onPressed: p.seekToPrevious),
                  StreamBuilder<PlayerState>(
                    stream: p.playerStateStream,
                    builder: (_, s) => IconButton(iconSize: 72, icon: Icon(s.data?.playing == true ? Icons.pause_rounded : Icons.play_arrow_rounded), onPressed: () => p.playing ? p.pause() : p.play()),
                  ),
                  IconButton(iconSize: 44, icon: const Icon(Icons.fast_forward_rounded), onPressed: p.seekToNext),
                ]),
              ),
              const Spacer(),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(icon: const Icon(Icons.equalizer_rounded), onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const EqPage()))),
                StreamBuilder<bool>(
                  stream: p.shuffleModeEnabledStream,
                  builder: (_, s) => IconButton(icon: Icon(Icons.shuffle_rounded, color: s.data == true ? cs.primary : null), onPressed: () => p.setShuffleModeEnabled(!(s.data ?? false))),
                ),
                StreamBuilder<LoopMode>(
                  stream: p.loopModeStream,
                  builder: (_, s) {
                    final l = s.data ?? LoopMode.off;
                    return IconButton(
                      icon: Icon(l == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded, color: l == LoopMode.off ? null : cs.primary),
                      onPressed: () => p.setLoopMode(LoopMode.values[(l.index + 1) % 3]),
                    );
                  },
                ),
              ]),
              const SizedBox(height: 16),
            ]),
          );
        },
      ),
    );
  }
}

class EqPage extends StatefulWidget {
  const EqPage({super.key});
  @override
  State<EqPage> createState() => _EqPageState();
}

class _EqPageState extends State<EqPage> {
  double boost = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المعادل الصوتي')),
        body: FutureBuilder<AndroidEqualizerParameters>(
          future: st.eq.parameters,
          builder: (c, snap) {
            final prm = snap.data;
            if (prm == null) return const Center(child: Text('شغّل أغنية أولًا لتفعيل المعادل'));
            return ListView(padding: const EdgeInsets.all(16), children: [
              ...prm.bands.map((b) => StreamBuilder<double>(
                    stream: b.gainStream,
                    builder: (_, s) => Row(children: [
                      SizedBox(width: 70, child: Text(b.centerFrequency >= 1000 ? '${(b.centerFrequency / 1000).toStringAsFixed(1)} ك' : '${b.centerFrequency.round()} هرتز')),
                      Expanded(child: Slider(min: prm.minDecibels, max: prm.maxDecibels, value: s.data ?? 0, onChanged: b.setGain)),
                    ]),
                  )),
              const Divider(height: 32),
              const Text('تعزيز ونقاء الصوت', style: TextStyle(fontWeight: FontWeight.w700)),
              Slider(min: 0, max: 1500, value: boost, onChanged: (v) {
                setState(() => boost = v);
                st.loud.setTargetGain(v / 1000);
              }),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () {
                for (final b in prm.bands) {
                  b.setGain(0);
                }
                setState(() => boost = 0);
                st.loud.setTargetGain(0);
              }, child: const Text('إعادة الضبط')),
            ]);
          },
        ),
      );
}

class Settings extends StatelessWidget {
  const Settings({super.key});
  Widget group(BuildContext c, List<Widget> k) => Card(margin: const EdgeInsets.fromLTRB(16, 8, 16, 8), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)), child: Column(children: k));
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: st,
        builder: (c, _) => Scaffold(
          appBar: AppBar(title: const Text('الإعدادات', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700))),
          body: ListView(children: [
            group(c, [
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('السمة'),
                trailing: Text(themes[st.theme].$1),
                onTap: () => showModalBottomSheet(
                  context: c,
                  builder: (d) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < themes.length; i++)
                      ListTile(leading: CircleAvatar(backgroundColor: themes[i].$2), title: Text(themes[i].$1), trailing: st.theme == i ? const Icon(Icons.check) : null, onTap: () {
                        st.setTheme(i);
                        Navigator.pop(d);
                      }),
                  ])),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: const Text('مؤقت النوم'),
                trailing: Text(st.sleepAt == null ? 'إيقاف' : 'حتى ${st.sleepAt!.hour}:${st.sleepAt!.minute.toString().padLeft(2, '0')}'),
                onTap: () => showModalBottomSheet(
                  context: c,
                  builder: (d) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final m in [null, 15, 30, 45, 60, 90])
                      ListTile(title: Text(m == null ? 'إيقاف' : '$m دقيقة'), onTap: () {
                        st.setSleep(m);
                        Navigator.pop(d);
                      }),
                  ])),
                ),
              ),
            ]),
            group(c, [
              ListTile(leading: const Icon(Icons.equalizer_rounded), title: const Text('المعادل الصوتي'), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const EqPage()))),
              ListTile(leading: const Icon(Icons.refresh_rounded), title: const Text('إعادة فحص الأغاني'), trailing: Text('${st.songs.length} أغنية'), onTap: st.scan),
            ]),
            group(c, [const ListTile(leading: Icon(Icons.info_outline), title: Text('حول'), trailing: Text('صدى 1.0'))]),
          ]),
        ),
      );
}
