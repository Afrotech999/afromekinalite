// Afromekina Lite - UI preview with sample data. No API, no login.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'api.dart';
import 'auth.dart';
import 'sell_chat.dart';
export 'api.dart';

const kB = Color(0xFF0F3C54); // brand: the darker blue taken from the Afromekina logo
const kInk = Color(0xFF0D1418);
const kMut = Color(0xFF69747B);
const kLine = Color(0xFFE2E7EA);
const kSoft = Color(0xFFF2F5F6);
const kTint = Color(0xFFE2EDF3);

final am = ValueNotifier<bool>(false);
final favs = ValueNotifier<Map<int, Car>>(<int, Car>{});

Future<void> loadFavs() async {
  try {
    final raw = (await SharedPreferences.getInstance()).getString('favs');
    if (raw == null) return;
    favs.value = {
      for (final e in jsonDecode(raw) as List)
        if (e is Map<String, dynamic>) Car.fromJson(e).key: Car.fromJson(e)
    };
  } catch (_) {}
}

void toggleFav(Car c) {
  final n = {...favs.value};
  n.containsKey(c.key) ? n.remove(c.key) : n[c.key] = c;
  favs.value = n;
  SharedPreferences.getInstance()
      .then((p) => p.setString('favs', jsonEncode([for (final c in n.values) c.toJson()])))
      .catchError((_) => false);
}

/// Data saver: when on, more cars load only when the user taps the button.
final dataSaver = ValueNotifier<bool>(false);

/// The last cars the user opened, newest first. Kept on the phone.
final recent = ValueNotifier<List<Car>>(const []);

Future<void> loadLocal() async {
  try {
    final p = await SharedPreferences.getInstance();
    dataSaver.value = p.getBool('dataSaver') ?? false;
    final raw = p.getString('recent');
    if (raw != null) {
      recent.value = [
        for (final e in jsonDecode(raw) as List)
          if (e is Map<String, dynamic>) Car.fromJson(e)
      ].take(30).toList();
    }
  } catch (_) {}
}

void setDataSaver(bool on) {
  dataSaver.value = on;
  SharedPreferences.getInstance().then((p) => p.setBool('dataSaver', on)).catchError((_) => false);
}

void rememberViewed(Car c) {
  if (c.id == 0) return;
  final l = [c, ...recent.value.where((x) => x.key != c.key)].take(30).toList(); // keep the last 30 only
  recent.value = l;
  SharedPreferences.getInstance()
      .then((p) => p.setString('recent', jsonEncode([for (final c in l) c.toJson()])))
      .catchError((_) => false);
}

Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) soon(context, 'Opening this link');
}

/// The same public link the main app shares: afromekina.com/cars/<name>-<id>.
void shareCar(Car c) {
  final slug = '${c.brand} ${c.model} ${c.year}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  final price = c.onCall || c.price == 0 ? '' : ' - ${full(c.price)} ETB';
  SharePlus.instance.share(ShareParams(text: '${c.year} ${c.name}$price\nhttps://www.afromekina.com/cars/$slug-${c.id}'));
}

/// Featured cars for a feed. The order rotates from a random start on every
/// load, so over time each featured car gets the same share of the top slots.
Future<List<Car>> featuredCars(Map<String, String> params) async {
  try {
    final l = (await fetchCars(perPage: 20, params: {...params, 'featured': '1'})).cars;
    if (l.length < 2) return l;
    final k = Random().nextInt(l.length);
    return [...l.skip(k), ...l.take(k)];
  } catch (_) {
    return const [];
  }
}

/// One featured car at the start of every block of six cards (1 featured,
/// then 5 normal). Each featured car shows once and is removed from the
/// normal list, so nothing appears twice. When they run out, the feed is
/// plain newest-first.
List<Car> mixFeatured(List<Car> normal, List<Car> feat) {
  if (feat.isEmpty) return List.of(normal);
  final ids = {for (final f in feat) f.id};
  final rest = normal.where((c) => !ids.contains(c.id)).toList();
  final out = <Car>[];
  var fi = 0;
  for (var i = 0; i < rest.length; i++) {
    if (i % 5 == 0 && fi < feat.length) out.add(feat[fi++]);
    out.add(rest[i]);
  }
  return out;
}

const _am = {
  'Home': 'መነሻ',
  'Search': 'ፈልግ',
  'Sell': 'ሽጥ',
  'Chats': 'መልዕክት',
  'More': 'ተጨማሪ',
  'Latest cars': 'አዳዲስ መኪኖች',
  'Search brand, model, or keyword': 'ብራንድ፣ ሞዴል ወይም ቃል ይፈልጉ',
  'All': 'ሁሉም',
  'Electric': 'ኤሌክትሪክ',
  'EV': 'ኤሌክትሪክ',
  'Hybrid': 'ሃይብሪድ',
  'New': 'አዲስ',
  'Show more cars': 'ተጨማሪ መኪኖች አሳይ',
  'Selling a car?': 'መኪና እየሸጡ ነው?',
  'Post your car': 'መኪናዎን ይለጥፉ',
  'Call': 'ደውል',
  'Chat': 'መልዕክት',
  'Description': 'መግለጫ',
  'Similar cars': 'ተመሳሳይ መኪኖች',
  'Sold by': 'ሻጭ',
  'Language': 'ቋንቋ',
};
String t(String s) => am.value ? (_am[s] ?? s) : s;

String full(int p) {
  final s = p.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String short(int p) {
  if (p < 1000) return '$p';
  if (p < 1000000) return '${(p / 1000).round()}K';
  var s = (p / 1000000).toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '${s}M';
}

String kmText(Car c) => c.km > 0 ? '${full(c.km)} km' : (c.condition == 'New' ? 'Brand new' : 'Mileage not given');
String sellerShort(Car c) => switch (c.sellerRole) {
      'Private seller' => 'Owner',
      'Dealership' => 'Dealer',
      final r => r,
    };
/// First tag on a card: who sells it, or for a rental, driver or self drive.
String firstTag(Car c) => c.rental ? (c.driver ? 'With driver' : 'Self drive') : sellerShort(c);
String gearShort(Car c) => c.gear == 'Automatic' ? 'Auto' : c.gear;
String ago(DateTime? d) {
  if (d == null) return '';
  final n = DateTime.now().difference(d).inDays;
  return n <= 0 ? 'Today' : (n == 1 ? 'Yesterday' : '$n days ago');
}

/// 0911 234 567 style, from any of the forms the API stores.
String phoneText(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('251')) d = d.substring(3);
  if (d.length == 9) d = '0$d';
  if (d.length != 10) return d;
  return '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7)}';
}

Future<void> callSeller(BuildContext context, Car c) async {
  final digits = c.phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (digits.isEmpty) return soon(context, 'This seller has no phone number, so calling');
  final ok = await launchUrl(Uri.parse('tel:$digits'));
  if (!ok && context.mounted) soon(context, 'Calling');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  loadSession(); // fills in the signed-in user as soon as it is read
  loadFavs();
  loadLocal();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.white, statusBarIconBrightness: Brightness.dark));
  runApp(const LiteApp());
}

class LiteApp extends StatelessWidget {
  const LiteApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: am,
      builder: (_, v, __) => MaterialApp(
            title: 'Afromekina Lite',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: Colors.white,
              colorScheme: ColorScheme.fromSeed(seedColor: kB, primary: kB, surface: Colors.white),
              splashFactory: InkRipple.splashFactory,
              appBarTheme: const AppBarTheme(
                  backgroundColor: Colors.white,
                  surfaceTintColor: Colors.white,
                  foregroundColor: kInk,
                  elevation: 0),
            ),
            home: const Shell(),
          ));
}

TextStyle ts(double size, [FontWeight w = FontWeight.w400, Color c = kInk]) =>
    TextStyle(fontSize: size, fontWeight: w, color: c, height: 1.25);

void soon(BuildContext c, [String what = 'This']) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text('$what is not connected in this preview.'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2)));
}

// ---------- shared pieces ----------

class Photo extends StatelessWidget {
  final double height, radius, icon;
  final String url;
  final int cacheW;
  final List<Widget> over;
  const Photo(
      {super.key,
      required this.height,
      this.radius = 13,
      this.icon = 44,
      this.url = '',
      this.cacheW = 480,
      this.over = const []});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          height: height,
          width: double.infinity,
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFDEE5E9), Color(0xFFC2CCD2)])),
          child: Stack(children: [
            Center(child: Icon(Icons.directions_car_filled_rounded, size: icon, color: const Color(0x88505C64))),
            if (url.isNotEmpty)
              Positioned.fill(
                  child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.cover,
                      memCacheWidth: cacheW,
                      fadeInDuration: const Duration(milliseconds: 120),
                      errorWidget: (_, _, _) => const SizedBox.shrink())),
            ...over
          ]),
        ),
      );
}

class Heart extends StatelessWidget {
  final Car c;
  final double size;
  const Heart(this.c, {super.key, this.size = 28});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<int, Car>>(
      valueListenable: favs,
      builder: (_, f, _) {
        final on = f.containsKey(c.key);
        return GestureDetector(
          onTap: () => toggleFav(c),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: size >= 40 ? Border.all(color: kLine, width: 1.5) : null),
            child: Icon(on ? Icons.favorite : Icons.favorite_border,
                size: size * .58, color: on ? const Color(0xFFE0245E) : kInk),
          ),
        );
      });
}

Widget tag(String s) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(7)),
      child: Text(s, style: ts(10.5, FontWeight.w600)),
    );

class CarCard extends StatelessWidget {
  final Car c;
  final double photoH;
  const CarCard(this.c, {super.key, this.photoH = 104});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(c))),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: kLine, width: 1.5),
              borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Photo(height: photoH, url: c.image, over: [
              if (c.badge.isNotEmpty)
                Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(8)),
                      child: Text(c.badge, style: ts(10, FontWeight.w700, Colors.white)),
                    )),
              Positioned(right: 6, top: 6, child: Heart(c)),
              Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: c.onCall || c.price == 0 ? 'Call' : full(c.price), style: ts(13, FontWeight.w800)),
                      TextSpan(
                          text: c.onCall || c.price == 0 ? ' for price' : (c.rental ? ' ETB / day' : ' ETB'),
                          style: ts(9.5, FontWeight.w600, kMut)),
                    ])),
                  )),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w700)),
                const SizedBox(height: 2),
                Text('${c.year} · ${c.km > 0 || c.condition == 'New' ? kmText(c) : c.city}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w400, kMut)),
                const SizedBox(height: 7),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(children: [
                    if (firstTag(c).isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(color: kTint, borderRadius: BorderRadius.circular(7)),
                        child: Text(firstTag(c), style: ts(10.5, FontWeight.w700, kB)),
                      ),
                      const SizedBox(width: 5),
                    ],
                    if (c.fuel.isNotEmpty) ...[tag(c.fuel), const SizedBox(width: 5)],
                    if (c.gear.isNotEmpty) tag(gearShort(c)),
                    if (sellerShort(c).isEmpty && c.fuel.isEmpty && c.gear.isEmpty) tag(c.body.isEmpty ? 'Car' : c.body),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
}

class CarGrid extends StatelessWidget {
  final List<Car> list;
  const CarGrid(this.list, {super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final cardW = (box.maxWidth - 32 - 12) / 2;
        final photoH = (cardW - 12) * .7;
        // 6 top pad + photo + text block (name, year line, tags) + 10 bottom pad, scaled with the text size.
        final textH = MediaQuery.textScalerOf(context).scale(47) + 24;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, mainAxisExtent: 6 + photoH + textH + 10),
          itemCount: list.length,
          itemBuilder: (_, i) => CarCard(list[i], photoH: photoH),
        );
      });
}

class Pill extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const Pill(this.label, this.on, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(color: on ? kInk : kSoft, borderRadius: BorderRadius.circular(20)),
          child: Text(t(label), style: ts(13, FontWeight.w600, on ? Colors.white : kInk)),
        ),
      );
}

class SearchBox extends StatelessWidget {
  final VoidCallback onTap;
  const SearchBox(this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 52,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.only(left: 16, right: 6),
          decoration: BoxDecoration(
              border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Expanded(
                child: Text(t('Search brand, model, or keyword'),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w400, kMut))),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
            ),
          ]),
        ),
      );
}

Widget btn(String label, VoidCallback onTap, {bool outline = false, Color? color, EdgeInsets? pad}) => GestureDetector(
      onTap: onTap,
      child: Container(
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        decoration: BoxDecoration(
            color: outline ? Colors.white : kB,
            border: outline ? Border.all(color: kLine, width: 1.5) : null,
            borderRadius: BorderRadius.circular(26)),
        child: Center(heightFactor: 1, child: Text(t(label), style: ts(15, FontWeight.w700, color ?? (outline ? kInk : Colors.white))),
      ),
    ));

Widget h3(String s, {String? action, VoidCallback? onAction}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
      child: Row(children: [
        Expanded(child: Text(t(s), style: ts(16, FontWeight.w800))),
        if (action != null)
          GestureDetector(onTap: onAction, child: Text(action, style: ts(13, FontWeight.w600, kB))),
      ]),
    );

class PagedCars extends StatefulWidget {
  final String title;
  final Map<String, String> params;
  final Widget? banner;
  final bool instant, featured, rentals;
  const PagedCars(
      {super.key,
      required this.title,
      this.params = const {},
      this.banner,
      this.instant = false,
      this.featured = false,
      this.rentals = false});
  @override
  State<PagedCars> createState() => _PagedState();
}

class _PagedState extends State<PagedCars> {
  final list = <Car>[], normal = <Car>[];
  List<Car> feat = const [];
  int page = 0, total = 0, last = 1;
  bool loading = false;
  String? error;

  ScrollPosition? pos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p != pos) {
      pos?.removeListener(onScroll);
      pos = p;
      pos?.addListener(onScroll);
    }
  }

  @override
  void dispose() {
    pos?.removeListener(onScroll);
    super.dispose();
  }

  /// Loads the next page when the user is within about one screen of the end.
  void onScroll() {
    final p = pos;
    if (p == null || !mounted || loading || error != null || page == 0 || page >= last || dataSaver.value) return;
    if (p.pixels > p.maxScrollExtent - 800) load();
  }

  @override
  void initState() {
    super.initState();
    load();
    if (widget.instant) {
      savedCars(widget.params).then((p) {
        // Only fill in when the fresh list has not arrived yet.
        if (mounted && p != null && page == 0 && list.isEmpty) {
          setState(() {
            list.addAll(p.cars);
            total = p.total;
          });
        }
      });
    }
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final first = page == 0;
      final featJob = first && widget.featured ? featuredCars(widget.params) : null;
      final p = widget.rentals
          ? await fetchRentals(page: page + 1)
          : await fetchCars(page: page + 1, params: widget.params, save: widget.instant);
      if (featJob != null) feat = await featJob;
      if (!mounted) return;
      setState(() {
        if (first) normal.clear();
        page++;
        normal.addAll(p.cars);
        list
          ..clear()
          ..addAll(mixFeatured(normal, feat));
        // In case the new cars still do not fill the screen.
        WidgetsBinding.instance.addPostFrameCallback((_) => onScroll());
        total = p.total;
        last = p.lastPage;
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'Could not load cars. Check your internet and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Row(children: [
            Expanded(child: Text(t(widget.title), style: ts(16, FontWeight.w800))),
            if (total > 0) Text('${full(total)} cars · Newest', style: ts(13, FontWeight.w400, kMut)),
          ]),
        ),
        if (list.isEmpty && loading)
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: .84,
            children: [
              for (var i = 0; i < 6; i++)
                Container(decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(18)))
            ],
          ),
        if (list.isEmpty && !loading && error == null)
          Padding(
              padding: const EdgeInsets.all(40),
              child: Center(child: Text('No cars match. Try fewer filters.', style: ts(14, FontWeight.w400, kMut)))),
        if (list.isNotEmpty) CarGrid(list.take(6).toList()),
        if (list.isNotEmpty && widget.banner != null) widget.banner!,
        if (list.length > 6) CarGrid(list.skip(6).toList()),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(children: [
              Text(error!, textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
              const SizedBox(height: 10),
              btn('Try again', load, outline: true),
            ]),
          )
        else if (page > 0 && page < last && dataSaver.value && !loading)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: btn('Show more cars', load, outline: true))
        else if (page > 0 && page < last)
          const Padding(
              padding: EdgeInsets.all(18),
              child: Center(
                  child: SizedBox(
                      width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: kB)))),
        if (list.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 24),
            child: Center(
                child: Text('Showing ${min(list.length, total)} of ${full(total)}', style: ts(12, FontWeight.w400, kMut))),
          ),
      ]);
}

/// Round white button (the back button in the top bar).
Widget barButton(IconData icon, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Icon(icon, size: 21, color: kInk)),
    );

/// One cell of the joined button group on the right of the top bar.
class BarAction {
  final IconData? icon;
  final String? label; // short text instead of an icon
  final VoidCallback onTap;
  final int badge;
  final Color color;
  const BarAction(this.onTap, {this.icon, this.label, this.badge = 0, this.color = kInk});
}

/// Buttons joined into one pill: the outer ends are fully round and the
/// inner edges only slightly, with a thin gap between cells.
class BarGroup extends StatelessWidget {
  final List<BarAction> actions;
  final Color cell;
  const BarGroup(this.actions, {super.key, this.cell = Colors.white});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          GestureDetector(
            onTap: actions[i].onTap,
            child: Container(
              width: 46,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: cell,
                  borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(i == 0 ? 22 : 7),
                      right: Radius.circular(i == actions.length - 1 ? 22 : 7))),
              child: Stack(clipBehavior: Clip.none, children: [
                actions[i].label != null
                    ? Text(actions[i].label!, style: ts(12.5, FontWeight.w800))
                    : Icon(actions[i].icon, size: 21, color: actions[i].color),
                if (actions[i].badge > 0)
                  Positioned(
                      right: -9,
                      top: -7,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(9)),
                        child: Text('${actions[i].badge}', style: ts(9.5, FontWeight.w700, Colors.white)),
                      )),
              ]),
            ),
          ),
        ],
      ]);
}

/// The Recently viewed, Saved and Profile buttons shown at the top of the main screens.
List<BarAction> Function(Map<int, Car>) mainActions(BuildContext context) => (f) => [
      BarAction(() => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecentPage())),
          icon: Icons.history_rounded),
      BarAction(() => Navigator.push(context, MaterialPageRoute(builder: (_) => const FavoritesPage())),
          icon: Icons.favorite_border_rounded, badge: f.length),
      BarAction(() => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePage())),
          icon: Icons.person_outline_rounded),
    ];

/// Top bar: soft grey strip, round white back button, joined white buttons
/// on the right, and the white page rising under it with round corners.
class TopBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final Widget? leading; // shown between the back button and the title
  final List<BarAction> Function(Map<int, Car> saved)? actions;
  final VoidCallback? onBack; // default: close this page
  const TopBar(this.title, {super.key, this.leading, this.actions, this.onBack});
  @override
  Size get preferredSize => const Size.fromHeight(78);
  @override
  Widget build(BuildContext context) => Container(
        color: kSoft,
        child: SafeArea(
          bottom: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 62,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  barButton(Icons.arrow_back_rounded, onBack ?? () => Navigator.maybePop(context)),
                  const SizedBox(width: 12),
                  if (leading != null) ...[leading!, const SizedBox(width: 10)],
                  Expanded(
                      child: Text(title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(17, FontWeight.w700))),
                  if (actions != null)
                    ValueListenableBuilder<Map<int, Car>>(
                        valueListenable: favs, builder: (_, f, _) => BarGroup(actions!(f))),
                ]),
              ),
            ),
            // The curve: the white page starts here with round top corners.
            Container(
                height: 16,
                decoration: const BoxDecoration(
                    color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22)))),
          ]),
        ),
      );
}

/// A sideways swipe anywhere on the page goes back.
class SwipeBack extends StatelessWidget {
  final Widget child;
  final VoidCallback? onBack;
  const SwipeBack({super.key, required this.child, this.onBack});
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0).abs() > 350) (onBack ?? () => Navigator.maybePop(context))();
        },
        child: child,
      );
}

// ---------- shell ----------

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      Home(goSearch: () => setState(() => tab = 1), goSell: () => setState(() => tab = 2)),
      const SearchPage(),
      const SellPage(),
      const ChatsPage(),
      const MorePage(),
    ];
    Widget item(int i, IconData ic, String label) => Expanded(
          child: InkResponse(
            onTap: () => setState(() => tab = i),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(ic, size: 24, color: tab == i ? kInk : kMut),
              const SizedBox(height: 3),
              Text(t(label), style: ts(11, tab == i ? FontWeight.w700 : FontWeight.w400, tab == i ? kInk : kMut)),
            ]),
          ),
        );
    void home() => setState(() => tab = 0);
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) home();
      },
      child: Scaffold(
      appBar: tab == 0
          ? null
          : TopBar(t(const ['Home', 'Search', 'Sell', 'Chats', 'More'][tab]),
              onBack: home, actions: mainActions(context)),
      body: SafeArea(
          bottom: false,
          child: tab == 0
              ? IndexedStack(index: tab, children: pages)
              : SwipeBack(onBack: home, child: IndexedStack(index: tab, children: pages))),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: kLine))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 70,
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              item(0, tab == 0 ? Icons.home_rounded : Icons.home_outlined, 'Home'),
              item(1, Icons.search_rounded, 'Search'),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => tab = 2),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(color: kB, shape: BoxShape.circle),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(height: 2),
                    Text(t('Sell'), style: ts(11, FontWeight.w700, kB)),
                  ]),
                ),
              ),
              item(3, Icons.chat_bubble_outline_rounded, 'Chats'),
              item(4, Icons.menu_rounded, 'More'),
            ]),
          ),
        ),
      ),
    ));
  }
}

class Soon extends StatelessWidget {
  final String title, note;
  final IconData icon;
  const Soon(this.title, this.icon, this.note, {super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
              child: Icon(icon, color: kB, size: 32)),
          const SizedBox(height: 16),
          Text(t(title), style: ts(20, FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Coming soon', style: ts(14, FontWeight.w600, kB)),
          const SizedBox(height: 4),
          Text(note, style: ts(13, FontWeight.w400, kMut)),
        ]),
      );
}

// ---------- home ----------

class Home extends StatefulWidget {
  final VoidCallback goSearch, goSell;
  const Home({super.key, required this.goSearch, required this.goSell});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  String chip = 'All';
  int refresh = 0;
  // Quick picks: label -> API filter. Order is the order shown.
  static const chips = <String, Map<String, String>>{
    'All': {},
    'EV': {'fuel_type': 'electric'},
    'Hybrid': {'fuel_type': 'hybrid'},
    'SUV': {'body_type': 'suv'},
    'BYD': {'brand': 'BYD'},
    'Below 3M': {'priceMax': '3000000'},
    'Below 4M': {'priceMax': '4000000'},
  };
  static const chipIcons = <String, IconData>{
    'All': Icons.apps_rounded,
    'EV': Icons.bolt_rounded,
    'Hybrid': Icons.eco_rounded,
  };

  late final Future<List<Brand>> brands = fetchBrands();

  /// One quick pick: a small tile with a picture on top and a label under it.
  Widget quickTile(String name) {
    final on = chip == name;
    final fg = on ? Colors.white : kInk;
    final budget = name.startsWith('Below ');
    return GestureDetector(
      onTap: () => setState(() => chip = name),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 80,
        decoration: BoxDecoration(
            color: on ? kB : Colors.white,
            border: Border.all(color: on ? kB : kLine, width: 1.5),
            borderRadius: BorderRadius.circular(18)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (budget) ...[
            Text('Below', style: ts(11, FontWeight.w600, on ? Colors.white70 : kMut)),
            const SizedBox(height: 1),
            Text(name.substring(6), style: ts(20, FontWeight.w800, fg)),
            Text('ETB', style: ts(9.5, FontWeight.w700, on ? Colors.white70 : kMut)),
          ] else ...[
            SizedBox(
                height: 30,
                child: name == 'SUV'
                    ? Image.asset('assets/body/suv.png', fit: BoxFit.contain, width: 58)
                    : name == 'BYD'
                        // The brand's own logo from the API, on a white chip so it reads on any tile color.
                        ? Container(
                            width: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
                            child: FutureBuilder<List<Brand>>(
                                future: brands,
                                builder: (_, snap) {
                                  final logo = (snap.data ?? const <Brand>[])
                                      .where((b) => b.name.toUpperCase() == 'BYD')
                                      .map((b) => b.logo)
                                      .firstOrNull;
                                  return logo == null || logo.isEmpty
                                      ? const Icon(Icons.directions_car_rounded, size: 18, color: kB)
                                      : CachedNetworkImage(
                                          imageUrl: logo,
                                          memCacheWidth: 120,
                                          fit: BoxFit.contain,
                                          errorWidget: (_, _, _) =>
                                              const Icon(Icons.directions_car_rounded, size: 18, color: kB));
                                }))
                        : Container(
                        width: 30,
                        decoration: BoxDecoration(
                            color: on ? Colors.white24 : kTint, shape: BoxShape.circle),
                        child: Icon(chipIcons[name], size: 18, color: on ? Colors.white : kB))),
            const SizedBox(height: 7),
            Text(t(name), style: ts(13, FontWeight.w700, fg)),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final names = chips.keys.toList();
    return RefreshIndicator(
      color: kB,
      onRefresh: () async => setState(() => refresh++),
      child: ListView(padding: EdgeInsets.zero, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Row(children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: 'afromekina ', style: ts(20, FontWeight.w800)),
              TextSpan(text: 'lite', style: ts(20, FontWeight.w800, kB)),
            ])),
            const Spacer(),
            ValueListenableBuilder<Map<int, Car>>(
                valueListenable: favs,
                builder: (_, f, _) => BarGroup([
                      ...mainActions(context)(f),
                    ], cell: kSoft)),
          ]),
        ),
        SearchBox(widget.goSearch),
        SizedBox(
          height: 90,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            itemCount: names.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => quickTile(names[i]),
          ),
        ),
        if (chip == 'All') RentShelf(key: ValueKey('rent-$refresh')),
        PagedCars(
          key: ValueKey('$chip-$refresh'),
          title: 'Latest cars',
          params: chips[chip]!,
          instant: true,
          featured: true,
          banner: Container(
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: kInk, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t('Selling a car?'), style: ts(16, FontWeight.w700, Colors.white)),
                const SizedBox(height: 3),
                Text('Post free. Buyers call you directly.', style: ts(12, FontWeight.w400, Colors.white70)),
              ])),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: widget.goSell,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(22)),
                  child: Text(t('Post your car'), style: ts(13, FontWeight.w700, Colors.white)),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ---------- car description ----------

class Detail extends StatefulWidget {
  final Car c;
  const Detail(this.c, {super.key});
  @override
  State<Detail> createState() => _DetailState();
}

class _DetailState extends State<Detail> {
  int img = 0;
  final pc = PageController();
  late final Future<CarPage> similar;

  @override
  void initState() {
    super.initState();
    rememberViewed(widget.c);
    similar = widget.c.brand.isEmpty || widget.c.id == 0 || widget.c.rental
        ? Future.value(const CarPage([], 0, 1))
        : fetchCars(perPage: 5, params: {'brand': widget.c.brand});
  }

  Widget fact(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
            border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: ts(11, FontWeight.w400, kMut)),
          const SizedBox(height: 2),
          Text(v.isEmpty ? '-' : v, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, FontWeight.w700)),
        ]),
      );

  Widget row(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kLine))),
        child: Row(children: [
          Text(k, style: ts(14)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(v.isEmpty ? '-' : v,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(14, FontWeight.w700))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final w = (MediaQuery.of(context).size.width - 32 - 16) / 3;
    final noPrice = c.onCall || c.price == 0;
    final seller = c.sellerName.isEmpty ? 'Seller' : c.sellerName;
    final posted = ago(c.created);
    return Scaffold(
      appBar: TopBar(c.name,
          actions: (f) => [
                BarAction(() => c.rental ? soon(context, 'Sharing a rental car') : shareCar(c),
                    icon: Icons.ios_share_rounded),
                BarAction(() => toggleFav(c),
                    icon: f.containsKey(c.key) ? Icons.favorite : Icons.favorite_border,
                    color: f.containsKey(c.key) ? const Color(0xFFE0245E) : kInk),
              ]),
      body: ListView(padding: EdgeInsets.zero, children: [
        SizedBox(
          height: 250,
          child: Stack(children: [
            c.images.isEmpty
                ? const Photo(height: 250, radius: 0, icon: 96)
                : PageView.builder(
                    controller: pc,
                    itemCount: c.images.length,
                    onPageChanged: (i) => setState(() => img = i),
                    itemBuilder: (_, i) => GestureDetector(
                      onTap: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => FullGallery(c.images, i, title: c.name))),
                      child: Photo(height: 250, radius: 0, icon: 96, url: c.images[i], cacheW: 1000),
                    ),
                  ),
            if (c.images.isNotEmpty)
              Positioned(
                  right: 12,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                    child: Text('${img + 1} / ${c.images.length}', style: ts(12, FontWeight.w500, Colors.white)),
                  )),
          ]),
        ),
        if (c.images.length > 1)
          SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              itemCount: c.images.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () => pc.jumpToPage(i),
                child: Container(
                  width: 62,
                  decoration: BoxDecoration(
                      border: i == img ? Border.all(color: kB, width: 2) : null,
                      borderRadius: BorderRadius.circular(10)),
                  child: Photo(height: 46, radius: 8, icon: 20, url: c.images[i], cacheW: 160),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.name, style: ts(21, FontWeight.w800)),
            const SizedBox(height: 3),
            Text([if (c.year > 0) '${c.year}', if (c.city.isNotEmpty) c.city, if (posted.isNotEmpty) posted].join(' · '),
                style: ts(13, FontWeight.w400, kMut)),
            const SizedBox(height: 6),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: noPrice ? 'Call for price' : full(c.price), style: ts(24, FontWeight.w800)),
                if (!noPrice) TextSpan(text: c.rental ? ' ETB / day' : ' ETB', style: ts(12, FontWeight.w500)),
              ])),
              if (!noPrice)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: kTint, borderRadius: BorderRadius.circular(8)),
                  child: Text(c.negotiable ? 'Negotiable' : 'Fixed price', style: ts(11, FontWeight.w700, kB)),
                ),
            ]),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final f in [
              ['Year', c.year > 0 ? '${c.year}' : ''],
              c.rental
                  ? ['Driver', c.driver ? 'With driver' : 'Self drive']
                  : ['Mileage', c.km > 0 ? '${full(c.km)} km' : (c.condition == 'New' ? '0 km' : '')],
              ['Fuel', c.fuel],
              ['Gearbox', c.gear],
              ['Body', c.body],
              ['Condition', c.condition],
            ])
              SizedBox(width: w, child: fact(f[0], f[1])),
          ]),
        ),
        h3('Description'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(c.desc.isEmpty ? 'The seller did not add a description.' : c.desc,
              style: ts(14, FontWeight.w400, const Color(0xFF39423D)).copyWith(height: 1.5)),
        ),
        h3('Details'),
        row('Location', c.city),
        row('Price type', noPrice ? 'On call' : (c.negotiable ? 'Negotiable' : 'Fixed')),
        row('Listing number', c.id > 0 ? '#${c.id}' : ''),
        Container(height: 8, color: kSoft, margin: const EdgeInsets.only(top: 18)),
        h3('Sold by'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            CircleAvatar(
                radius: 24,
                backgroundColor: kSoft,
                child: Text(seller[0].toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: kInk))),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(seller, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w700)),
              if (c.sellerRole.isNotEmpty) Text(c.sellerRole, style: ts(13, FontWeight.w400, kMut)),
            ])),
            if (c.sellerId > 0)
              GestureDetector(
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => Results(title: 'Cars from $seller', params: {'user_id': '${c.sellerId}'}))),
                  child: Text('See cars ›', style: ts(13, FontWeight.w700, kB))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: GestureDetector(
              onTap: () => openLink(context, 'https://t.me/afrosupport'),
              child: Row(children: [
                const Icon(Icons.flag_outlined, size: 16, color: kMut),
                Text(' Report this car to Afromekina support', style: ts(12, FontWeight.w400, kMut))
              ])),
        ),
        Container(height: 8, color: kSoft),
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(14)),
          child: Text.rich(TextSpan(style: ts(12.5, FontWeight.w400, const Color(0xFF6B5312)), children: const [
            TextSpan(text: 'Safety tip: ', style: TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: 'see the car and check the papers before you pay anything.'),
          ])),
        ),
        FutureBuilder<CarPage>(
            future: similar,
            builder: (_, snap) {
              final list = (snap.data?.cars ?? const <Car>[]).where((x) => x.id != c.id).take(4).toList();
              if (list.isEmpty) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Text(t('Similar cars'), style: ts(16, FontWeight.w800))),
                CarGrid(list),
              ]);
            }),
        const SizedBox(height: 20),
      ]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: kB, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(children: [
              Expanded(
                  child: GestureDetector(
                onTap: () => callSeller(context, c),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(phoneText(c.phone).isEmpty ? 'No phone number' : phoneText(c.phone),
                        style: ts(19, FontWeight.w800, Colors.white)),
                  ),
                  Text(c.sellerRole.isEmpty ? seller : '$seller · ${c.sellerRole}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(11.5, FontWeight.w500, Colors.white70)),
                ]),
              )),
              const SizedBox(width: 8),
              // Icon-only actions: message (outlined) and call (solid white).
              GestureDetector(
                onTap: () => openChatForCar(context, c),
                child: Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .16),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white70, width: 1.4)),
                    child: const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white, size: 22)),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => callSeller(context, c),
                child: Container(
                    width: 50,
                    height: 50,
                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                    child: const Icon(Icons.call_rounded, color: kB, size: 24)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------- search ----------

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchState();
}

class _SearchState extends State<SearchPage> {
  final q = TextEditingController();
  String? budget, year, body, brand, fuel, gear;
  final quick = <String>{};
  int? count;
  int seq = 0;
  Timer? deb;
  late final Future<List<Brand>> brands = fetchBrands();

  static const budgets = <String, Map<String, String>>{
    'Under 2M': {'priceMax': '2000000'},
    'Under 3M': {'priceMax': '3000000'},
    'Under 4M': {'priceMax': '4000000'},
    '4M to 6M': {'priceMin': '4000000', 'priceMax': '6000000'},
    '6M to 9M': {'priceMin': '6000000', 'priceMax': '9000000'},
    'Above 9M': {'priceMin': '9000000'},
  };
  static const years = <String, Map<String, String>>{
    '2023 and newer': {'yearMin': '2023'},
    '2015 to 2022': {'yearMin': '2015', 'yearMax': '2022'},
    '2005 to 2014': {'yearMin': '2005', 'yearMax': '2014'},
    'Before 2005': {'yearMax': '2004'},
  };
  // label -> API value; the picture file has the same name as the API value.
  static const bodies = <String, String>{
    'Sedan': 'sedan',
    'Hatchback': 'hatchback',
    'SUV': 'suv',
    'Pickup': 'pickup_truck',
    'Van': 'van',
    'Bus': 'bus',
    'Dump truck': 'dump_truck',
    'Machinery': 'machinery',
    'Motorcycle': 'motorcycle',
  };
  static const quicks = <String, Map<String, String>>{
    'Brand new': {'condition': 'new'},
    'Under 30,000 km': {'mileageMax': '30000'},
    'Featured': {'featured': '1'},
  };

  Map<String, String> get params => {
        if (q.text.trim().isNotEmpty) 'search_query': q.text.trim(),
        ...?budgets[budget],
        ...?years[year],
        if (body != null) 'body_type': bodies[body]!,
        if (brand != null) 'brand': brand!,
        if (fuel != null) 'fuel_type': fuel!.toLowerCase(),
        if (gear != null) 'transmission': gear!.toLowerCase(),
        for (final k in quick) ...quicks[k]!,
      };

  @override
  void initState() {
    super.initState();
    recount();
  }

  @override
  void dispose() {
    deb?.cancel();
    super.dispose();
  }

  void recount() {
    deb?.cancel();
    final my = ++seq;
    setState(() => count = null);
    deb = Timer(const Duration(milliseconds: 500), () async {
      try {
        final p = await fetchCars(perPage: 1, params: params);
        if (mounted && my == seq) setState(() => count = p.total);
      } catch (_) {}
    });
  }

  Widget single(Iterable<String> opts, String? sel, void Function(String?) set) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in opts)
            Pill(o, sel == o, () {
              set(sel == o ? null : o);
              recount();
            })
        ]),
      );

  void clear() {
    q.clear();
    budget = year = body = brand = fuel = gear = null;
    quick.clear();
    recount();
  }

  Widget brandTile(String name, String logo) {
    final on = brand == name;
    return GestureDetector(
      onTap: () {
        brand = on ? null : name;
        recount();
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
        decoration: BoxDecoration(
            color: on ? kTint : Colors.white,
            border: Border.all(color: on ? kB : kLine, width: 1.5),
            borderRadius: BorderRadius.circular(22)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              width: 26,
              height: 26,
              child: logo.isEmpty
                  ? const Icon(Icons.directions_car, size: 18, color: kMut)
                  : Image.network(logo,
                      cacheWidth: 80,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(Icons.directions_car, size: 18, color: kMut))),
          const SizedBox(width: 6),
          Text(name, style: ts(13, FontWeight.w600)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.of(context).size.width - 32 - 20) / 3;
    return Column(children: [
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: q,
              onChanged: (_) => recount(),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => Results(title: 'Results', params: params))),
              cursorColor: kB,
              style: ts(15, FontWeight.w500),
              decoration: InputDecoration(
                hintText: t('Search brand, model, or keyword'),
                hintStyle: ts(15, FontWeight.w400, kMut),
                prefixIcon: const Icon(Icons.search_rounded, color: kMut),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kLine, width: 1.5)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: kB, width: 1.5)),
              ),
            ),
          ),
          h3('Budget'),
          single(budgets.keys, budget, (v) => budget = v),
          h3('Body type'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (final b in bodies.entries)
                GestureDetector(
                  onTap: () {
                    body = body == b.key ? null : b.key;
                    recount();
                  },
                  child: Container(
                    width: w,
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                    decoration: BoxDecoration(
                        color: body == b.key ? kTint : Colors.white,
                        border: Border.all(color: body == b.key ? kB : kLine, width: 1.5),
                        borderRadius: BorderRadius.circular(14)),
                    child: Column(children: [
                      SizedBox(height: 38, child: Image.asset('assets/body/${b.value}.png', fit: BoxFit.contain)),
                      const SizedBox(height: 5),
                      Text(b.key, style: ts(12, FontWeight.w700)),
                    ]),
                  ),
                ),
            ]),
          ),
          h3('Brand',
              action: 'All brands ›',
              onAction: () => showModalBottomSheet(
                  context: context,
                  backgroundColor: Colors.white,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => BrandSheet(
                      brands: brands,
                      selected: brand,
                      onPick: (b) {
                        if (b != null) {
                          brand = b.name;
                          recount();
                        }
                      }))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FutureBuilder<List<Brand>>(
                future: brands,
                builder: (_, snap) {
                  final list = snap.data ??
                      const [Brand('Toyota', ''), Brand('BYD', ''), Brand('Hyundai', ''), Brand('Suzuki', '')];
                  return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final b in list.take(9)) brandTile(b.name, b.logo),
                        if (brand != null && !list.take(9).any((b) => b.name == brand)) brandTile(brand!, ''),
                      ]);
                }),
          ),
          h3('Fuel'),
          single(const ['Petrol', 'Diesel', 'Electric', 'Hybrid'], fuel, (v) => fuel = v),
          h3('Gearbox'),
          single(const ['Automatic', 'Manual'], gear, (v) => gear = v),
          h3('Year'),
          single(years.keys, year, (v) => year = v),
          h3('More quick picks'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in quicks.keys)
                Pill(o, quick.contains(o), () {
                  quick.contains(o) ? quick.remove(o) : quick.add(o);
                  recount();
                })
            ]),
          ),
          const SizedBox(height: 24),
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: kLine))),
        child: Row(children: [
          GestureDetector(onTap: clear, child: Text('Clear all', style: ts(13, FontWeight.w700, kMut))),
          const SizedBox(width: 14),
          Expanded(
              child: btn(
                  count == null ? 'Show cars' : 'Show ${full(count!)} cars',
                  () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => Results(title: 'Results', params: params))))),
        ]),
      ),
    ]);
  }
}

class Results extends StatelessWidget {
  final String title;
  final Map<String, String> params;
  const Results({super.key, required this.title, required this.params});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title),
        body: SwipeBack(
            child: ListView(padding: EdgeInsets.zero, children: [PagedCars(title: 'Cars', params: params)])),
      );
}

// ---------- more ----------

class MorePage extends StatelessWidget {
  const MorePage({super.key});

  Widget item(BuildContext c, IconData ic, String label, [String trail = '', VoidCallback? onTap]) => InkWell(
        onTap: onTap ?? () => soon(c, label),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kLine))),
          child: Row(children: [
            Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(ic, size: 18, color: kInk)),
            const SizedBox(width: 14),
            Expanded(child: Text(t(label), style: ts(15, FontWeight.w600))),
            Text(trail, style: ts(13, FontWeight.w500, kMut)),
            const Icon(Icons.chevron_right, size: 20, color: kMut),
          ]),
        ),
      );

  Widget group(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 4), child: Text(s, style: ts(13, FontWeight.w700, kMut)));

  Widget stat(String n, String l) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text(n, style: ts(18, FontWeight.w800)),
            Text(l, style: ts(12, FontWeight.w400, kMut)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([session, favs, recent, dataSaver]), builder: (context, _) => ListView(padding: EdgeInsets.zero, children: [
        const SizedBox(height: 14),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            const CircleAvatar(
                radius: 24,
                backgroundColor: kTint,
                child: Icon(Icons.person_rounded, color: kB)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(session.value == null ? 'Not signed in' : (myName.isEmpty ? 'My account' : myName),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w700)),
              Text(session.value == null ? 'Sign in to message sellers' : '${session.value?['email'] ?? session.value?['phone'] ?? ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, FontWeight.w400, kMut)),
            ])),
            if (session.value == null)
              GestureDetector(
                  onTap: () => ensureSignedIn(context), child: Text('Sign in', style: ts(13, FontWeight.w700, kB))),
          ]),
        ),
        group('My account'),
        item(context, Icons.person_outline_rounded, 'My profile', '',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfilePage()))),
        item(context, Icons.favorite_border, 'Saved cars', '${favs.value.length}',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FavoritesPage()))),
        item(context, Icons.list_alt_rounded, 'My listings', '',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyListingsPage()))),
        item(context, Icons.history, 'Recently viewed', recent.value.isEmpty ? '' : '${recent.value.length}',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecentPage()))),
        group('Settings'),
        item(context, Icons.translate, 'Language', am.value ? 'አማርኛ' : 'English', () => am.value = !am.value),
        item(context, Icons.data_saver_on_outlined, 'Data saver', dataSaver.value ? 'On' : 'Off',
            () => setDataSaver(!dataSaver.value)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('When Data saver is on, more cars load only when you tap the button.',
              style: ts(12, FontWeight.w400, kMut)),
        ),
        group('Help'),
        item(context, Icons.help_outline, 'Help and support', 'Telegram',
            () => openLink(context, 'https://t.me/afrosupport')),
        item(context, Icons.verified_user_outlined, 'Safety tips', '',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SafetyPage()))),
        item(context, Icons.description_outlined, 'Terms', '', () => openLink(context, 'https://afromekina.com/terms')),
        item(context, Icons.lock_outline, 'Privacy', '', () => openLink(context, 'https://afromekina.com/privacy')),
        item(context, Icons.info_outline, 'About Afromekina', '', () => openLink(context, 'https://afromekina.com/about')),
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: session.value == null
                ? const SizedBox.shrink()
                : btn('Log out', logout, outline: true, color: const Color(0xFFC0392B))),
        Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            child: Center(
                child: Text('Afromekina Lite · version 0.6.0', style: ts(12, FontWeight.w400, kMut)))),
      ]));
}

// ---------- saved cars ----------

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('Saved cars'),
        body: SwipeBack(
          child: ValueListenableBuilder<Map<int, Car>>(
              valueListenable: favs,
              builder: (_, f, _) => f.isEmpty
                  ? Center(
                      child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                            width: 72,
                            height: 72,
                            decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                            child: const Icon(Icons.favorite_border_rounded, color: kB, size: 30)),
                        const SizedBox(height: 16),
                        Text('No saved cars yet', style: ts(18, FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text('Tap the heart on a car to keep it here.',
                            textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
                      ]),
                    ))
                  : ListView(padding: const EdgeInsets.symmetric(vertical: 10), children: [
                      Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                          child: Text('${f.length} saved on this phone', style: ts(13, FontWeight.w400, kMut))),
                      CarGrid(f.values.toList().reversed.toList()),
                    ])),
        ),
      );
}

// ---------- my profile ----------

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Widget row(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kLine))),
        child: Row(children: [
          Text(k, style: ts(14, FontWeight.w400, kMut)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(v.isEmpty ? '-' : v,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(14, FontWeight.w700))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('My profile'),
        body: SwipeBack(
          child: ValueListenableBuilder<Map<String, dynamic>?>(
              valueListenable: session,
              builder: (context, u, _) {
                if (u == null) {
                  return Center(
                      child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 72,
                          height: 72,
                          decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                          child: const Icon(Icons.person_outline_rounded, color: kB, size: 32)),
                      const SizedBox(height: 16),
                      Text('You are not signed in', style: ts(18, FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text('Sign in with your Afromekina account.',
                          textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
                      const SizedBox(height: 18),
                      btn('Sign in', () => ensureSignedIn(context)),
                    ]),
                  ));
                }
                String f(String k) => '${u[k] ?? ''}';
                final photo = f('profile_picture_url').isNotEmpty ? f('profile_picture_url') : f('avatar_url');
                return ListView(padding: EdgeInsets.zero, children: [
                  const SizedBox(height: 24),
                  Center(child: avatar(f('name'), 40, photo.startsWith('http') ? photo : '')),
                  const SizedBox(height: 12),
                  Center(child: Text(f('name').isEmpty ? 'My account' : f('name'), style: ts(20, FontWeight.w800))),
                  const SizedBox(height: 20),
                  row('Email', f('email')),
                  row('Phone', f('phone')),
                  row('Account type', pretty(f('role_type'))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                    child: Text('To change these details, use the main Afromekina app for now.',
                        style: ts(12, FontWeight.w400, kMut)),
                  ),
                  Padding(
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                      child: btn('Log out', logout, outline: true, color: const Color(0xFFC0392B))),
                ]);
              }),
        ),
      );
}

// ---------- full screen photos ----------

/// Full screen photos: swipe between them, pinch or double tap to zoom.
class FullGallery extends StatefulWidget {
  final List<String> images;
  final int start;
  final String title;
  const FullGallery(this.images, this.start, {super.key, this.title = ''});
  @override
  State<FullGallery> createState() => _FullGalleryState();
}

class _FullGalleryState extends State<FullGallery> {
  late int index = widget.start;
  late final pc = PageController(initialPage: widget.start);
  bool zoomed = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: pc,
            // While a photo is zoomed in, dragging moves the photo instead of changing page.
            physics: zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: widget.images.length,
            onPageChanged: (i) => setState(() => index = i),
            itemBuilder: (_, i) => ZoomPhoto(widget.images[i], onZoom: (z) {
              if (z != zoomed) setState(() => zoomed = z);
            }),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
                      child: const Icon(Icons.close_rounded, color: Colors.white, size: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(15, FontWeight.w700, Colors.white))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(14)),
                  child: Text('${index + 1} / ${widget.images.length}',
                      style: ts(13, FontWeight.w600, Colors.white)),
                ),
              ]),
            ),
          ),
        ]),
      );
}

class ZoomPhoto extends StatefulWidget {
  final String url;
  final void Function(bool zoomed) onZoom;
  const ZoomPhoto(this.url, {super.key, required this.onZoom});
  @override
  State<ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<ZoomPhoto> {
  final tc = TransformationController();
  Offset tap = Offset.zero;

  void report() => widget.onZoom(tc.value.getMaxScaleOnAxis() > 1.05);

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
        transformationController: tc,
        minScale: 1,
        maxScale: 5,
        onInteractionEnd: (_) => report(),
        // The double tap is caught on the photo itself, so the tap point is
        // already in the photo's own coordinates.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (d) => tap = d.localPosition,
          onDoubleTap: () {
            if (tc.value.getMaxScaleOnAxis() > 1.05) {
              tc.value = Matrix4.identity();
            } else {
              tc.value = Matrix4.identity()
                ..translateByDouble(-tap.dx * 1.5, -tap.dy * 1.5, 0, 1)
                ..scaleByDouble(2.5, 2.5, 1, 1);
            }
            report();
          },
          child: Center(
            child: CachedNetworkImage(
              imageUrl: widget.url,
              fit: BoxFit.contain,
              width: double.infinity,
              height: double.infinity,
              placeholder: (_, _) => const Center(
                  child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white70))),
              errorWidget: (_, _, _) =>
                  const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 40)),
            ),
          ),
        ),
      );
}

// ---------- my listings ----------

class MyListingsPage extends StatefulWidget {
  const MyListingsPage({super.key});
  @override
  State<MyListingsPage> createState() => _MyListingsState();
}

class _MyListingsState extends State<MyListingsPage> {
  List<Car>? list;
  String? error;

  @override
  void initState() {
    super.initState();
    session.addListener(load);
    load();
  }

  @override
  void dispose() {
    session.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    if (session.value == null) return;
    setState(() => error = null);
    try {
      final l = carsFrom(await api('GET', '/my-listings'));
      if (mounted) setState(() => list = l);
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load your cars. Check your internet.');
    }
  }

  Widget message(IconData icon, String title, String note, [String? action, VoidCallback? onTap]) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                child: Icon(icon, color: kB, size: 30)),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: ts(18, FontWeight.w800)),
            const SizedBox(height: 6),
            Text(note, textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
            if (action != null) ...[const SizedBox(height: 18), btn(action, onTap!)],
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('My listings'),
        body: SwipeBack(
          child: session.value == null
              ? message(Icons.list_alt_rounded, 'Sign in to see your cars', 'Your listings from Afromekina show here.',
                  'Sign in', () => ensureSignedIn(context))
              : error != null
                  ? message(Icons.wifi_off_rounded, 'Could not load', error!, 'Try again', load)
                  : list == null
                      ? const Center(
                          child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: kB)))
                      : list!.isEmpty
                          ? message(Icons.directions_car_outlined, 'No cars posted yet',
                              'Cars you post on Afromekina will show here.')
                          : RefreshIndicator(
                              color: kB,
                              onRefresh: load,
                              child: ListView.builder(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                itemCount: list!.length,
                                itemBuilder: (context, i) {
                                  final c = list![i];
                                  final live = c.status == 'Active';
                                  return InkWell(
                                    onTap: () =>
                                        Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(c))),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      child: Row(children: [
                                        SizedBox(width: 96, child: Photo(height: 72, url: c.image, icon: 28, cacheW: 240)),
                                        const SizedBox(width: 12),
                                        Expanded(
                                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                          Text('${c.year} ${c.name}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: ts(15, FontWeight.w700)),
                                          const SizedBox(height: 2),
                                          Text(c.onCall || c.price == 0 ? 'Call for price' : '${full(c.price)} ETB',
                                              style: ts(14, FontWeight.w800)),
                                          const SizedBox(height: 5),
                                          if (c.status.isNotEmpty)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                  color: live ? kTint : kSoft, borderRadius: BorderRadius.circular(7)),
                                              child: Text(c.status, style: ts(11, FontWeight.w700, live ? kB : kMut)),
                                            ),
                                        ])),
                                        const Icon(Icons.chevron_right, color: kMut),
                                      ]),
                                    ),
                                  );
                                },
                              ),
                            ),
        ),
      );
}

// ---------- recently viewed ----------

class RecentPage extends StatelessWidget {
  const RecentPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('Recently viewed'),
        body: SwipeBack(
          child: ValueListenableBuilder<List<Car>>(
              valueListenable: recent,
              builder: (_, l, _) => l.isEmpty
                  ? Center(
                      child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text('Cars you open will show here.',
                              textAlign: TextAlign.center, style: ts(14, FontWeight.w400, kMut))))
                  : ListView(padding: const EdgeInsets.symmetric(vertical: 10), children: [CarGrid(l)])),
        ),
      );
}

// ---------- safety tips ----------

class SafetyPage extends StatelessWidget {
  const SafetyPage({super.key});
  static const tips = [
    ['See the car first', 'Meet in a public place in daylight and look at the car before you agree on anything.'],
    ['Check the papers', 'Compare the libre with the chassis and engine numbers on the car. Check the owner name and ID.'],
    ['Do not pay in advance', 'Do not send a deposit or any money before you have seen the car and the papers.'],
    ['Bring someone who knows cars', 'A mechanic or a trusted friend can spot problems you may miss.'],
    ['Test drive it', 'Listen to the engine, try the brakes and the gearbox, and check for warning lights.'],
    ['Be careful with very low prices', 'A price far below the market is a common sign of a scam.'],
    ['Pay in a safe way', 'Use a bank transfer you can prove, and sign the transfer papers at the proper office.'],
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('Safety tips'),
        body: SwipeBack(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
            for (var i = 0; i < tips.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(16)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                      child: Text('${i + 1}', style: ts(13, FontWeight.w800, kB))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tips[i][0], style: ts(15, FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(tips[i][1], style: ts(13, FontWeight.w400, kMut).copyWith(height: 1.45)),
                  ])),
                ]),
              ),
          ]),
        ),
      );
}

// ---------- rent ----------

/// Home: a banner and one sideways row of rental cars. It shows nothing at
/// all if rentals cannot be loaded, so it never blocks the sale cars.
class RentShelf extends StatefulWidget {
  const RentShelf({super.key});
  @override
  State<RentShelf> createState() => _RentShelfState();
}

class _RentShelfState extends State<RentShelf> {
  CarPage? page;

  @override
  void initState() {
    super.initState();
    fetchRentals(perPage: 8).then((p) {
      if (mounted) setState(() => page = p);
    }).catchError((_) {});
  }

  void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const RentalsPage()));

  @override
  Widget build(BuildContext context) {
    final p = page;
    if (p == null || p.cars.isEmpty) return const SizedBox.shrink();
    const cardW = 164.0;
    const photoH = (cardW - 12) * .7;
    final cardH = 6 + photoH + MediaQuery.textScalerOf(context).scale(47) + 24 + 10;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GestureDetector(
        onTap: open,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
          decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Need a car for a day?', style: ts(15, FontWeight.w700, Colors.white)),
              const SizedBox(height: 2),
              Text('${p.total} cars to rent, with or without driver',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w400, Colors.white70)),
            ])),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
              child: Text('See rentals', style: ts(13, FontWeight.w800, kB)),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
        child: Row(children: [
          Expanded(child: Text('Cars for rent', style: ts(16, FontWeight.w800))),
          GestureDetector(onTap: open, child: Text('See all ›', style: ts(13, FontWeight.w600, kB))),
        ]),
      ),
      SizedBox(
        height: cardH,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: p.cars.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: cardW, child: CarCard(p.cars[i], photoH: photoH)),
        ),
      ),
    ]);
  }
}

class RentalsPage extends StatelessWidget {
  const RentalsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar('Cars for rent'),
        body: SwipeBack(
            child: ListView(
                padding: EdgeInsets.zero, children: const [PagedCars(title: 'Cars for rent', rentals: true)])),
      );
}
