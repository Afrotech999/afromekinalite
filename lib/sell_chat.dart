// Sell (post a car) and Chats pages. Preview only: nothing is sent anywhere.
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'auth.dart';
import 'main.dart';

// Only used to open a given screen directly when taking preview pictures.
final kStep = int.tryParse(Uri.base.queryParameters['step'] ?? '') ?? 0;

Widget field(String label, TextEditingController c,
        {String hint = '', TextInputType? type, int lines = 1, String? suffix, VoidCallback? onChanged}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: ts(13, FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: c,
          keyboardType: type,
          maxLines: lines,
          onChanged: (_) => onChanged?.call(),
          style: ts(15, FontWeight.w500),
          cursorColor: kB,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: ts(15, FontWeight.w400, kMut),
            suffixText: suffix,
            suffixStyle: ts(13, FontWeight.w700, kMut),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kLine, width: 1.5)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kB, width: 1.5)),
          ),
        ),
      ]),
    );

// ---------- sell ----------
// Same fields, options and rules as the main app's posting form, in 3 steps.
// Lite does not send anything yet: posting needs sign-in.

const sellCities = [
  'Addis Ababa', 'Bahir Dar', 'Hawassa', 'Adama', 'Gondar', 'Mekelle', 'Dire Dawa', 'Dessie', 'Jimma', 'Jijiga',
  'Shashamane', 'Bishoftu', 'Sodo', 'Arba Minch', 'Hosaena', 'Harar', 'Dilla', 'Nekemte', 'Debre Birhan', 'Asella',
];
// label -> API value (the picture file has the same name as the API value)
const sellBodies = <String, String>{
  'SUV': 'suv', 'Sedan': 'sedan', 'Pickup Truck': 'pickup_truck', 'Hatchback': 'hatchback', 'Van': 'van',
  'Dump Truck': 'dump_truck', 'Motorcycle': 'motorcycle', 'Machinery': 'machinery', 'Bus': 'bus', 'Other': 'other',
};

class SellPage extends StatefulWidget {
  const SellPage({super.key});
  @override
  State<SellPage> createState() => _SellState();
}

class _SellState extends State<SellPage> {
  int step = kStep;
  final photos = <XFile>[];
  final picker = ImagePicker();
  bool posting = false;
  String? postError;
  String clientId = newClientId();
  String? brand, condition, gear, body, fuel, city;
  String priceType = 'Negotiable', seller = 'Broker', brandLogo = '';
  bool? loan;
  bool otherBrand = false, done = false;
  final brandText = TextEditingController(), model = TextEditingController(), year = TextEditingController();
  final km = TextEditingController(), price = TextEditingController(), desc = TextEditingController();
  final phone = TextEditingController(), cash = TextEditingController(), loanAmount = TextEditingController();
  final monthly = TextEditingController(), yearsLeft = TextEditingController();
  late final Future<List<Brand>> brands = fetchBrands();

  static const titles = ['Photos', 'Car details', 'Price and seller'];

  int digits(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Widget label(String s, [String note = '']) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(children: [
        Text(s, style: ts(13, FontWeight.w700)),
        if (note.isNotEmpty) Text('  $note', style: ts(12, FontWeight.w400, kMut)),
      ]));

  Widget pick(String title, List<String> opts, String? sel, void Function(String) set, [String note = '']) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label(title, note),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in opts) Pill(o, sel == o, () => setState(() => set(o)))
            ]),
          ),
        ],
      );

  String? missing() {
    if (step == 0 && photos.length < 2) return 'Add at least 2 photos.';
    if (step == 1) {
      if ((otherBrand ? brandText.text.trim() : (brand ?? '')).isEmpty) return 'Choose a brand.';
      if (model.text.trim().isEmpty) return 'Write the model.';
      final y = digits(year);
      if (y < 1960 || y > DateTime.now().year + 1) return 'Write the year, like 2018.';
      if (condition == null) return 'Say if the car was driven before.';
      if (gear == null) return 'Choose the transmission.';
      if (body == null) return 'Choose the body type.';
      if (fuel == null) return 'Choose the fuel type.';
      if (city == null) return 'Choose the location.';
    }
    if (step == 2) {
      final p = digits(price);
      if (p < 10000 || p > 500000000) return 'Price must be between 10,000 and 500,000,000 ETB.';
      if (loan == null) return 'Answer the bank loan question.';
      if (loan == true && (digits(cash) == 0 || digits(loanAmount) == 0)) {
        return 'Write the cash price and the bank loan amount.';
      }
      if (desc.text.trim().isEmpty) return 'Write a description.';
      var ph = phone.text.replaceAll(RegExp(r'[^0-9]'), '');
      if (ph.startsWith('251')) ph = ph.substring(3);
      if (ph.startsWith('0')) ph = ph.substring(1);
      if (ph.length != 9 || !(ph.startsWith('9') || ph.startsWith('7'))) {
        return 'Write a phone number like 09XX XXX XXX.';
      }
    }
    return null;
  }

  void next() {
    final m = missing();
    if (m != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
      return;
    }
    FocusScope.of(context).unfocus();
    if (step < 2) {
      setState(() => step++);
    } else {
      submit();
    }
  }

  void reset() => setState(() {
        step = 0;
        photos.clear();
        postError = null;
        clientId = newClientId();
        brand = condition = gear = body = fuel = city = null;
        priceType = 'Negotiable';
        seller = 'Broker';
        loan = null;
        otherBrand = done = false;
        for (final c in [brandText, model, year, km, price, desc, phone, cash, loanAmount, monthly, yearsLeft]) {
          c.clear();
        }
      });

  void pickBrand() => showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BrandSheet(
          brands: brands,
          selected: otherBrand ? null : brand,
          onPick: (b) => setState(() {
                otherBrand = b == null;
                brand = b?.name;
                brandLogo = b?.logo ?? '';
              })));

  void pickCity() => showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (_) => ListView(children: [
            for (final c in sellCities)
              ListTile(
                title: Text(c, style: ts(15, FontWeight.w600)),
                trailing: city == c ? const Icon(Icons.check, color: kB) : null,
                onTap: () {
                  setState(() => city = c);
                  Navigator.pop(context);
                },
              ),
          ]));

  /// Photos are shrunk on the phone before upload, to save data and time.
  Future<void> addPhotos(bool camera) async {
    try {
      if (camera) {
        final x = await picker.pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 78);
        if (x != null) setState(() => photos.add(x));
      } else {
        final l = await picker.pickMultiImage(maxWidth: 1600, imageQuality: 78);
        if (l.isNotEmpty) setState(() => photos.addAll(l.take(10 - photos.length)));
      }
    } catch (_) {
      if (mounted) soon(context, 'Opening the camera or gallery');
    }
  }

  void choosePhotoSource() => showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (_) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.photo_camera_outlined, color: kB),
                  title: Text('Take a photo', style: ts(15, FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(context);
                    addPhotos(true);
                  }),
              ListTile(
                  leading: const Icon(Icons.photo_library_outlined, color: kB),
                  title: Text('Choose from gallery', style: ts(15, FontWeight.w600)),
                  onTap: () {
                    Navigator.pop(context);
                    addPhotos(false);
                  }),
              const SizedBox(height: 8),
            ]),
          ));

  /// Sends the car to Afromekina with the same fields the main app sends.
  Future<void> submit() async {
    if (posting) return;
    if (!await ensureSignedIn(context)) return;
    setState(() {
      posting = true;
      postError = null;
    });
    try {
      String n(TextEditingController c) => c.text.replaceAll(RegExp(r'[^0-9]'), '');
      var ph = n(phone);
      if (ph.startsWith('251')) ph = ph.substring(3);
      if (ph.startsWith('0')) ph = ph.substring(1);
      if (session.value?['role_type'] == 'dealership') seller = 'Dealership';
      final b = otherBrand ? brandText.text.trim() : brand!;
      final files = <(String, List<int>)>[
        for (var i = 0; i < photos.length; i++) ('photo_${i + 1}.jpg', await photos[i].readAsBytes())
      ];
      await postListing({
        'title': '${n(year)} $b ${model.text.trim()}',
        'brand': b,
        'model': model.text.trim(),
        'year': n(year),
        'condition': condition!.toLowerCase(),
        'transmission': gear!.toLowerCase(),
        'body_type': sellBodies[body]!,
        'fuel_type': fuel!.toLowerCase(),
        'description': desc.text.trim(),
        'location': city!,
        'price': n(price),
        'price_on_call': '0',
        'price_type': priceType.toLowerCase(),
        'role_type': seller == 'Dealership' ? 'dealership' : (seller == 'Broker' ? 'broker' : 'private_seller'),
        'currency': 'ETB',
        'categories': '',
        'primary_image_index': '0',
        'has_bank_loan': loan == true ? '1' : '0',
        'mileage': condition == 'New' || n(km).isEmpty ? '0' : n(km),
        'phone': ph,
        if (loan == true) ...{
          'cash_price': n(cash),
          'bank_loan_amount': n(loanAmount),
          if (n(monthly).isNotEmpty) 'monthly_repayment': n(monthly),
          if (n(yearsLeft).isNotEmpty) 'years_left': n(yearsLeft),
        },
      }, files, clientId);
      if (mounted) setState(() => done = true);
    } on ApiError catch (e) {
      if (mounted) setState(() => postError = e.message);
    } catch (_) {
      if (mounted) setState(() => postError = 'Could not post the car. Check your internet and try again.');
    }
    if (mounted) setState(() => posting = false);
  }

  Widget photoThumb(XFile x, double w) => ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: SizedBox(
            width: w,
            height: w * .75,
            child: kIsWeb
                ? Image.network(x.path, fit: BoxFit.cover)
                : Image.file(File(x.path), fit: BoxFit.cover, cacheWidth: 360)),
      );

  List<Widget> stepPhotos(double w) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text('Add 2 to 10 photos. The first one is the cover.', style: ts(13, FontWeight.w400, kMut)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            for (var i = 0; i < photos.length; i++)
              Stack(children: [
                photoThumb(photos[i], w),
                if (i == 0)
                  Positioned(
                      left: 5,
                      top: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(7)),
                        child: Text('Cover', style: ts(10, FontWeight.w700, Colors.white)),
                      )),
                Positioned(
                    right: 5,
                    top: 5,
                    child: GestureDetector(
                      onTap: () => setState(() => photos.removeAt(i)),
                      child: Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: const Icon(Icons.close, size: 14, color: kInk)),
                    )),
              ]),
            if (photos.length < 10)
              GestureDetector(
                onTap: choosePhotoSource,
                child: Container(
                  width: w,
                  height: w * .75,
                  decoration: BoxDecoration(
                      color: kTint,
                      border: Border.all(color: kB, width: 1.5),
                      borderRadius: BorderRadius.circular(13)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.add_a_photo_outlined, color: kB, size: 24),
                    const SizedBox(height: 4),
                    Text('Add photo', style: ts(12, FontWeight.w700, kB)),
                  ]),
                ),
              ),
          ]),
        ),
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: kSoft, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Suggested shots', style: ts(13, FontWeight.w700)),
            const SizedBox(height: 4),
            Text('Front, rear, side, front angle, rear angle, front seats, back seats, trunk, odometer, wheels.',
                style: ts(13, FontWeight.w400, kMut).copyWith(height: 1.5)),
          ]),
        ),
      ];

  List<Widget> stepDetails(double w) => [
        label('Brand'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GestureDetector(
            onTap: pickBrand,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                  border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                if (brandLogo.isNotEmpty && !otherBrand) ...[
                  SizedBox(
                      width: 26,
                      height: 26,
                      child: CachedNetworkImage(
                          imageUrl: brandLogo, memCacheWidth: 80, errorWidget: (_, _, _) => const SizedBox.shrink())),
                  const SizedBox(width: 10),
                ],
                Expanded(
                    child: Text(otherBrand ? 'Other brand' : (brand ?? 'Choose a brand'),
                        style: ts(15, brand == null && !otherBrand ? FontWeight.w400 : FontWeight.w600,
                            brand == null && !otherBrand ? kMut : kInk))),
                const Icon(Icons.search_rounded, color: kMut),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: FutureBuilder<List<Brand>>(
              future: brands,
              builder: (_, snap) => Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final b in (snap.data ?? const <Brand>[]).take(6))
                      Pill(b.name, !otherBrand && brand == b.name, () => setState(() {
                            brand = b.name;
                            brandLogo = b.logo;
                            otherBrand = false;
                          })),
                  ])),
        ),
        if (otherBrand) field('Type the brand', brandText, hint: 'Example: Lifan'),
        field('Model', model, hint: 'Example: Vitz'),
        field('Year', year, hint: '2018', type: TextInputType.number),
        label('Driven before?'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final o in const [
              ['Used', 'Has a plate, driven'],
              ['New', '0 km, never driven']
            ]) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => condition = o[0]),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: condition == o[0] ? kTint : Colors.white,
                        border: Border.all(color: condition == o[0] ? kB : kLine, width: 1.5),
                        borderRadius: BorderRadius.circular(14)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(o[0], style: ts(14, FontWeight.w700)),
                      Text(o[1], style: ts(11.5, FontWeight.w400, kMut)),
                    ]),
                  ),
                ),
              ),
              if (o[0] == 'Used') const SizedBox(width: 10),
            ],
          ]),
        ),
        pick('Transmission', const ['Automatic', 'Manual', 'Semi-automatic', 'CVT'], gear, (v) => gear = v),
        label('Body type'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            for (final b in sellBodies.entries)
              GestureDetector(
                onTap: () => setState(() => body = b.key),
                child: Container(
                  width: w,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: body == b.key ? kTint : Colors.white,
                      border: Border.all(color: body == b.key ? kB : kLine, width: 1.5),
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    SizedBox(
                        height: 36,
                        child: b.value == 'other'
                            ? const Icon(Icons.more_horiz, color: kMut, size: 28)
                            : Image.asset('assets/body/${b.value}.png', fit: BoxFit.contain)),
                    const SizedBox(height: 5),
                    Text(b.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700)),
                  ]),
                ),
              ),
          ]),
        ),
        pick('Fuel type', const ['Petrol', 'Diesel', 'Hybrid', 'Electric', 'Other'], fuel, (v) => fuel = v),
        if (condition != 'New')
          field('Mileage', km, hint: '85,000', type: TextInputType.number, suffix: 'km'),
        label('Location'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GestureDetector(
            onTap: pickCity,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                  border: Border.all(color: kLine, width: 1.5), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(
                    child: Text(city ?? 'Choose a city',
                        style: ts(15, city == null ? FontWeight.w400 : FontWeight.w500, city == null ? kMut : kInk))),
                const Icon(Icons.expand_more, color: kMut),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 24),
      ];

  List<Widget> stepPrice() => [
        field('Price', price, hint: '3,400,000', type: TextInputType.number, suffix: 'ETB'),
        pick('Price type', const ['Negotiable', 'Fixed'], priceType, (v) => priceType = v),
        pick('Does the car have a bank loan?', const ['No', 'Yes'], loan == null ? null : (loan! ? 'Yes' : 'No'),
            (v) => loan = v == 'Yes'),
        if (loan == true) ...[
          Row(children: [
            Expanded(child: field('Cash price', cash, hint: '1,500,000', type: TextInputType.number, suffix: 'ETB')),
            Expanded(
                child: field('Bank loan amount', loanAmount,
                    hint: '2,000,000', type: TextInputType.number, suffix: 'ETB')),
          ]),
          Row(children: [
            Expanded(
                child: field('Monthly repayment', monthly, hint: 'Optional', type: TextInputType.number, suffix: 'ETB')),
            Expanded(child: field('Years left', yearsLeft, hint: 'Optional', type: TextInputType.number)),
          ]),
        ],
        field('Description', desc, hint: 'Condition, owners, papers, anything a buyer should know.', lines: 4),
        if (session.value?['role_type'] == 'dealership')
          pick('Seller type', const ['Dealership'], 'Dealership', (_) {})
        else
          pick('Seller type', const ['Broker', 'Private Seller'], seller, (v) => seller = v),
        field('Phone number', phone, hint: '09XX XXX XXX', type: TextInputType.phone),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
          child: Text('Buyers will call you on this number.', style: ts(12, FontWeight.w400, kMut)),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    if (done) {
      final b = otherBrand ? brandText.text.trim() : (brand ?? '');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 76,
                height: 76,
                decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                child: const Icon(Icons.check_rounded, color: kB, size: 40)),
            const SizedBox(height: 16),
            Text('Your car is posted', style: ts(20, FontWeight.w800)),
            const SizedBox(height: 6),
            Text('${year.text} $b ${model.text}'.trim(), style: ts(14, FontWeight.w600)),
            const SizedBox(height: 6),
            Text('It was sent to Afromekina. It can take a short time before it shows in the list.',
                textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
            const SizedBox(height: 20),
            btn('Post another car', reset),
          ]),
        ),
      );
    }
    final w = (MediaQuery.of(context).size.width - 32 - 20) / 3;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(titles[step], style: ts(17, FontWeight.w800))),
            Text('Step ${step + 1} of 3', style: ts(13, FontWeight.w600, kMut)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < 3; i++)
              Expanded(
                child: Container(
                  height: 5,
                  margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
                  decoration:
                      BoxDecoration(color: i <= step ? kB : kLine, borderRadius: BorderRadius.circular(3)),
                ),
              ),
          ]),
        ]),
      ),
      Expanded(
        child: ListView(
            padding: EdgeInsets.zero,
            children: step == 0 ? stepPhotos(w) : (step == 1 ? stepDetails(w) : stepPrice())),
      ),
      if (postError != null)
        Container(
          width: double.infinity,
          color: const Color(0xFFFDECEA),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Text(postError!, style: ts(13, FontWeight.w600, const Color(0xFFC0392B))),
        ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: kLine))),
        child: Row(children: [
          if (step > 0 && !posting) ...[
            btn('Back', () => setState(() => step--), outline: true),
            const SizedBox(width: 10)
          ],
          Expanded(
              child: Opacity(
                  opacity: posting ? .55 : 1,
                  child: btn(posting ? 'Posting, keep the app open...' : (step < 2 ? 'Next' : 'Post car'),
                      posting ? () {} : next))),
        ]),
      ),
    ]);
  }
}

/// Brand picker with search. Brands and logos come from the API.
class BrandSheet extends StatefulWidget {
  final Future<List<Brand>> brands;
  final String? selected;
  final void Function(Brand? brand) onPick; // null = "Other"
  const BrandSheet({super.key, required this.brands, required this.selected, required this.onPick});
  @override
  State<BrandSheet> createState() => _BrandSheetState();
}

class _BrandSheetState extends State<BrandSheet> {
  String q = '';
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .78,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                autofocus: false,
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                cursorColor: kB,
                style: ts(15, FontWeight.w500),
                decoration: InputDecoration(
                  hintText: 'Search brand',
                  hintStyle: ts(15, FontWeight.w400, kMut),
                  prefixIcon: const Icon(Icons.search_rounded, color: kMut),
                  filled: true,
                  fillColor: kSoft,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Brand>>(
                  future: widget.brands,
                  builder: (_, snap) {
                    if (snap.hasError) {
                      return Center(
                          child: Text('Could not load brands. Check your internet.',
                              style: ts(13, FontWeight.w400, kMut)));
                    }
                    if (!snap.hasData) {
                      return const Center(
                          child: SizedBox(
                              width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: kB)));
                    }
                    final list = snap.data!.where((b) => b.name.toLowerCase().contains(q)).toList();
                    return ListView.builder(
                      itemCount: list.length + 1,
                      itemBuilder: (_, i) {
                        if (i == list.length) {
                          return ListTile(
                            leading: const Icon(Icons.edit_outlined, color: kMut),
                            title: Text('Other (type the brand)', style: ts(15, FontWeight.w600)),
                            onTap: () {
                              widget.onPick(null);
                              Navigator.pop(context);
                            },
                          );
                        }
                        final b = list[i];
                        return ListTile(
                          leading: SizedBox(
                              width: 34,
                              height: 34,
                              child: b.logo.isEmpty
                                  ? const Icon(Icons.directions_car, color: kMut)
                                  : CachedNetworkImage(
                                      imageUrl: b.logo,
                                      memCacheWidth: 100,
                                      fit: BoxFit.contain,
                                      errorWidget: (_, _, _) => const Icon(Icons.directions_car, color: kMut))),
                          title: Text(b.name, style: ts(15, FontWeight.w600)),
                          trailing: widget.selected == b.name ? const Icon(Icons.check, color: kB) : null,
                          onTap: () {
                            widget.onPick(b);
                            Navigator.pop(context);
                          },
                        );
                      },
                    );
                  }),
            ),
          ]),
        ),
      );
}

// ---------- sign in ----------

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginState();
}

class _LoginState extends State<LoginPage> {
  final email = TextEditingController(), pass = TextEditingController();
  bool busy = false, waitingTelegram = false;
  String? error;
  Timer? poll;

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  Future<void> run(Future<void> Function() job) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await job();
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'No connection. Check your internet and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  void emailLogin() => run(() async {
        if (!email.text.contains('@') || pass.text.isEmpty) throw ApiError('Write your email and password.', 0, null);
        await login(email.text, pass.text);
        if (mounted) Navigator.pop(context, true);
      });

  void telegramLogin() => run(() async {
        final s = await telegramStart();
        await launchUrl(Uri.parse(s[1]), mode: LaunchMode.externalApplication);
        if (!mounted) return;
        setState(() => waitingTelegram = true);
        var tries = 0;
        poll?.cancel();
        poll = Timer.periodic(const Duration(seconds: 2), (t) async {
          if (++tries > 60) {
            t.cancel();
            if (mounted) {
              setState(() {
                waitingTelegram = false;
                error = 'Telegram sign-in took too long. Please try again.';
              });
            }
            return;
          }
          try {
            if (await telegramCheck(s[0])) {
              t.cancel();
              if (mounted) Navigator.pop(context, true);
            }
          } on ApiError catch (e) {
            if (e.status == 0) {
              t.cancel();
              if (mounted) {
                setState(() {
                  waitingTelegram = false;
                  error = e.message;
                });
              }
            }
          } catch (_) {}
        });
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar(''),
        body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Sign in', style: ts(24, FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Use your Afromekina account to message sellers.', style: ts(14, FontWeight.w400, kMut)),
            ]),
          ),
          field('Email', email, hint: 'you@example.com', type: TextInputType.emailAddress),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Password', style: ts(13, FontWeight.w700)),
              const SizedBox(height: 6),
              TextField(
                controller: pass,
                obscureText: true,
                onSubmitted: (_) => emailLogin(),
                style: ts(15, FontWeight.w500),
                cursorColor: kB,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kLine, width: 1.5)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kB, width: 1.5)),
                ),
              ),
            ]),
          ),
          if (error != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(error!, style: ts(13, FontWeight.w600, const Color(0xFFC0392B)))),
          if (waitingTelegram)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text('Waiting for you to approve in Telegram...', style: ts(13, FontWeight.w600, kB))),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: Opacity(opacity: busy ? .5 : 1, child: btn('Sign in', busy ? () {} : emailLogin))),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Opacity(
                  opacity: busy ? .5 : 1,
                  child: btn('Continue with Telegram', busy ? () {} : telegramLogin, outline: true))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              GestureDetector(
                  onTap: () async {
                    final ok = await Navigator.push<bool>(
                        context, MaterialPageRoute(builder: (_) => const SignUpPage()));
                    if (ok == true && context.mounted) Navigator.pop(context, true);
                  },
                  child: Text('Create account', style: ts(14, FontWeight.w700, kB))),
              GestureDetector(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ForgotPage())),
                  child: Text('Forgot password?', style: ts(14, FontWeight.w600, kMut))),
            ]),
          ),
        ]),
      );
}

Widget passField(String label, TextEditingController c, {VoidCallback? onDone}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: ts(13, FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: c,
          obscureText: true,
          onSubmitted: (_) => onDone?.call(),
          style: ts(15, FontWeight.w500),
          cursorColor: kB,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kLine, width: 1.5)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kB, width: 1.5)),
          ),
        ),
      ]),
    );

/// Shared frame for the account screens: title, note, fields, error, button.
class AccountForm extends StatelessWidget {
  final String bar, title, note, action;
  final List<Widget> fields;
  final String? error, info;
  final bool busy;
  final VoidCallback onAction;
  final Widget? footer;
  const AccountForm(
      {super.key,
      this.bar = '',
      required this.title,
      required this.note,
      required this.fields,
      required this.action,
      required this.onAction,
      this.error,
      this.info,
      this.busy = false,
      this.footer});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(bar),
        body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: ts(24, FontWeight.w800)),
              const SizedBox(height: 4),
              Text(note, style: ts(14, FontWeight.w400, kMut)),
            ]),
          ),
          ...fields,
          if (error != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(error!, style: ts(13, FontWeight.w600, const Color(0xFFC0392B)))),
          if (info != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(info!, style: ts(13, FontWeight.w600, kB))),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: Opacity(opacity: busy ? .5 : 1, child: btn(busy ? 'Please wait...' : action, busy ? () {} : onAction))),
          if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: footer!),
        ]),
      );
}

/// Runs one account call and turns failures into a short message.
mixin AccountCalls<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error, info;
  Future<void> run(Future<void> Function() job) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = info = null;
    });
    try {
      await job();
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'No connection. Check your internet and try again.');
    }
    if (mounted) setState(() => busy = false);
  }
}

// ---------- sign up ----------

class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key});
  @override
  State<SignUpPage> createState() => _SignUpState();
}

class _SignUpState extends State<SignUpPage> with AccountCalls {
  final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController();
  final pass = TextEditingController(), pass2 = TextEditingController();

  void submit() => run(() async {
        if (name.text.trim().length < 2) throw ApiError('Write your name.', 0, null);
        if (!email.text.contains('@') || !email.text.contains('.')) throw ApiError('Write a valid email.', 0, null);
        if (phone.text.replaceAll(RegExp(r'[^0-9]'), '').length < 9) throw ApiError('Write your phone number.', 0, null);
        if (pass.text.length < 8) throw ApiError('The password needs at least 8 characters.', 0, null);
        if (pass.text != pass2.text) throw ApiError('The two passwords are not the same.', 0, null);
        final ready = await register(name.text, email.text, phone.text, pass.text);
        if (!mounted) return;
        if (ready) return Navigator.pop(context, true);
        // The server emailed a code: finish on the code screen.
        final ok = await Navigator.push<bool>(
            context, MaterialPageRoute(builder: (_) => VerifyPage(email.text.trim())));
        if (ok == true && mounted) Navigator.pop(context, true);
      });

  @override
  Widget build(BuildContext context) => AccountForm(
        title: 'Create account',
        note: 'One account works in Afromekina and Afromekina Lite.',
        fields: [
          field('Full name', name, hint: 'Your name'),
          field('Email', email, hint: 'you@example.com', type: TextInputType.emailAddress),
          field('Phone number', phone, hint: '09XX XXX XXX', type: TextInputType.phone),
          passField('Password', pass),
          passField('Repeat password', pass2, onDone: submit),
        ],
        error: error,
        busy: busy,
        action: 'Create account',
        onAction: submit,
        footer: Text('We will email you a code to confirm your address.',
            textAlign: TextAlign.center, style: ts(12, FontWeight.w400, kMut)),
      );
}

class VerifyPage extends StatefulWidget {
  final String email;
  const VerifyPage(this.email, {super.key});
  @override
  State<VerifyPage> createState() => _VerifyState();
}

class _VerifyState extends State<VerifyPage> with AccountCalls {
  final code = TextEditingController();

  void submit() => run(() async {
        if (code.text.trim().length < 4) throw ApiError('Write the code from the email.', 0, null);
        await verifyEmail(widget.email, code.text);
        if (mounted) Navigator.pop(context, true);
      });

  void resend() => run(() async {
        await resendCode(widget.email);
        if (mounted) setState(() => info = 'A new code was sent.');
      });

  @override
  Widget build(BuildContext context) => AccountForm(
        title: 'Check your email',
        note: 'We sent a code to ${widget.email}. Write it here.',
        fields: [field('Code', code, hint: '123456', type: TextInputType.number)],
        error: error,
        info: info,
        busy: busy,
        action: 'Confirm',
        onAction: submit,
        footer: Center(
            child: GestureDetector(
                onTap: busy ? null : resend, child: Text('Send the code again', style: ts(14, FontWeight.w700, kB)))),
      );
}

// ---------- forgot password ----------

class ForgotPage extends StatefulWidget {
  const ForgotPage({super.key});
  @override
  State<ForgotPage> createState() => _ForgotState();
}

class _ForgotState extends State<ForgotPage> with AccountCalls {
  final email = TextEditingController(), code = TextEditingController();
  final pass = TextEditingController(), pass2 = TextEditingController();
  bool sent = false;

  void send() => run(() async {
        if (!email.text.contains('@')) throw ApiError('Write your email.', 0, null);
        await forgotPassword(email.text);
        if (mounted) {
          setState(() {
            sent = true;
            info = 'We emailed you a code.';
          });
        }
      });

  void reset() => run(() async {
        if (code.text.trim().length < 4) throw ApiError('Write the code from the email.', 0, null);
        if (pass.text.length < 8) throw ApiError('The password needs at least 8 characters.', 0, null);
        if (pass.text != pass2.text) throw ApiError('The two passwords are not the same.', 0, null);
        await resetPassword(email.text, code.text, pass.text);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Password changed. Sign in with the new one.'), behavior: SnackBarBehavior.floating));
        Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) => AccountForm(
        title: 'Forgot password',
        note: sent ? 'Write the code from the email and choose a new password.' : 'Write your email and we will send you a code.',
        fields: [
          field('Email', email, hint: 'you@example.com', type: TextInputType.emailAddress),
          if (sent) ...[
            field('Code', code, hint: '123456', type: TextInputType.number),
            passField('New password', pass),
            passField('Repeat new password', pass2, onDone: reset),
          ],
        ],
        error: error,
        info: info,
        busy: busy,
        action: sent ? 'Change password' : 'Send code',
        onAction: sent ? reset : send,
      );
}

/// True when signed in (asks the user to sign in if needed).
Future<bool> ensureSignedIn(BuildContext context) async {
  if (session.value != null) return true;
  final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const LoginPage()));
  return ok == true && session.value != null;
}

// ---------- chats ----------
// Real conversations from the same API as the main app. Minimal on purpose:
// text only, checks for new messages every few seconds while a chat is open.

String _s(dynamic v) => v == null ? '' : v.toString();
int _i(dynamic v) => int.tryParse(_s(v).split('.').first) ?? 0;
String _img(dynamic v) {
  final p = _s(v);
  return p.isEmpty || p.startsWith('http') ? p : '$storageBase/${p.startsWith('/') ? p.substring(1) : p}';
}

String chatTime(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  if (d.year == now.year && d.month == now.month && d.day == now.day) return '${two(d.hour)}:${two(d.minute)}';
  return '${d.day}/${d.month}';
}

class Convo {
  final int id, otherId, listingId, unread, price;
  final String name, avatar, title, image, last, time;
  final bool lastMine;
  Convo(Map j)
      : id = _i(j['id']),
        otherId = _i(_other(j)['id']),
        name = _s(_other(j)['name']).isEmpty ? 'Afromekina user' : _s(_other(j)['name']),
        avatar = _img(_other(j)['avatar_url'] ?? _other(j)['avatar']),
        listingId = _i(_listing(j)['id']),
        title = _s(_listing(j)['title']),
        price = (double.tryParse(_s(_listing(j)['price'])) ?? 0).round(),
        image = _img(_listing(j)['primary_image_url']),
        last = _s(j['last_message'] is Map ? (j['last_message']['content'] ?? '') : ''),
        time = chatTime(_s(j['last_message'] is Map ? j['last_message']['created_at'] : '')),
        lastMine = j['last_message'] is Map && _i(j['last_message']['sender_id']) == myId,
        unread = _i(j['unread_count']);

  static Map _other(Map j) {
    if (j['other_user'] is Map) return j['other_user'] as Map;
    final b = j['buyer'], s = j['seller'];
    if (b is Map && _i(b['id']) != myId) return b;
    if (s is Map) return s;
    return const {};
  }

  static Map _listing(Map j) => j['listing'] is Map ? j['listing'] as Map : (j['car_rental'] is Map ? j['car_rental'] as Map : const {});
}

class Msg {
  final int id;
  final String text, time;
  final bool me;
  Msg(Map j)
      : id = _i(j['id']),
        text = _s(j['content'] ?? j['message']),
        time = chatTime(_s(j['created_at'])),
        me = j['is_mine'] == true || (j['is_mine'] == null && _i(j['sender_id']) == myId);
}

List _listOf(dynamic j, String key) {
  if (j is List) return j;
  if (j is Map) {
    final d = j['data'];
    if (d is List) return d;
    if (d is Map) {
      if (d[key] is List) return d[key] as List;
      if (d['data'] is List) return d['data'] as List;
    }
    if (j[key] is List) return j[key] as List;
  }
  return const [];
}

Widget avatar(String name, [double r = 24, String url = '']) => CircleAvatar(
    radius: r,
    backgroundColor: kTint,
    foregroundImage: url.isEmpty ? null : CachedNetworkImageProvider(url, maxWidth: 120),
    child: Text(name.isEmpty ? 'S' : name[0].toUpperCase(),
        style: TextStyle(fontWeight: FontWeight.w800, color: kB, fontSize: r * .7)));

class ChatsPage extends StatefulWidget {
  const ChatsPage({super.key});
  @override
  State<ChatsPage> createState() => _ChatsState();
}

class _ChatsState extends State<ChatsPage> {
  List<Convo>? list;
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    session.addListener(reload);
    reload();
  }

  @override
  void dispose() {
    session.removeListener(reload);
    super.dispose();
  }

  Future<void> reload() async {
    if (session.value == null) {
      if (mounted) setState(() => list = null);
      return;
    }
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final j = await api('GET', '/conversations');
      final l = [
        for (final e in _listOf(j, 'conversations'))
          if (e is Map) Convo(e)
      ];
      if (mounted) setState(() => list = l);
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load chats. Check your internet.');
    }
    if (mounted) setState(() => loading = false);
  }

  void open(Convo c) async {
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => Thread(
                convoId: c.id, name: c.name, avatarUrl: c.avatar, title: c.title, price: c.price, image: c.image)));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    if (session.value == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: kTint, shape: BoxShape.circle),
                child: const Icon(Icons.chat_bubble_outline_rounded, color: kB, size: 30)),
            const SizedBox(height: 16),
            Text('Your chats', style: ts(20, FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Sign in to message sellers and see your chats.',
                textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
            const SizedBox(height: 18),
            btn('Sign in', () => ensureSignedIn(context)),
          ]),
        ),
      );
    }
    final l = list ?? const <Convo>[];
    return RefreshIndicator(
      color: kB,
      onRefresh: reload,
      child: ListView(padding: EdgeInsets.zero, children: [
        if (l.any((c) => c.unread > 0))
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('${l.where((c) => c.unread > 0).length} unread', style: ts(13, FontWeight.w600, kMut))),
        if (list == null && loading)
          const Padding(
              padding: EdgeInsets.all(40),
              child: Center(
                  child: SizedBox(
                      width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: kB)))),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Text(error!, textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
              const SizedBox(height: 10),
              btn('Try again', reload, outline: true),
            ]),
          ),
        for (final c in l)
          InkWell(
            onTap: () => open(c),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: kLine))),
              child: Row(children: [
                avatar(c.name, 24, c.avatar),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                          child: Text(c.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w700))),
                      Text(c.time, style: ts(11.5, FontWeight.w400, c.unread > 0 ? kB : kMut)),
                    ]),
                    if (c.title.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(c.price > 0 ? '${c.title} · ${short(c.price)} ETB' : c.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w600, kB)),
                    ],
                    const SizedBox(height: 2),
                    Row(children: [
                      Expanded(
                          child: Text('${c.lastMine ? 'You: ' : ''}${c.last}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ts(13, c.unread > 0 ? FontWeight.w600 : FontWeight.w400,
                                  c.unread > 0 ? kInk : kMut))),
                      if (c.unread > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: kB, borderRadius: BorderRadius.circular(10)),
                          child: Text('${c.unread}', style: ts(11, FontWeight.w700, Colors.white)),
                        ),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        if (list != null && l.isEmpty && error == null)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Center(
                child: Text('No chats yet. Open a car and tap Chat to message the seller.',
                    textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut))),
          ),
      ]),
    );
  }
}

/// Opens the chat with a car's seller (asks to sign in first if needed).
Future<void> openChatForCar(BuildContext context, Car c) async {
  if (c.id == 0 || c.sellerId == 0) return soon(context, 'Chat for this car');
  if (!await ensureSignedIn(context)) return;
  if (!context.mounted) return;
  if (c.sellerId == myId) return soon(context, 'This is your own car, so chat');
  Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => Thread(
              listingId: c.id,
              rental: c.rental,
              receiverId: c.sellerId,
              name: c.sellerName.isEmpty ? 'Seller' : c.sellerName,
              title: '${c.year} ${c.name}',
              price: c.price,
              image: c.image)));
}

class Thread extends StatefulWidget {
  final int? convoId; // null until the first message creates the conversation
  final int listingId, receiverId, price;
  final bool rental;
  final String name, avatarUrl, title, image;
  const Thread(
      {super.key,
      this.convoId,
      this.listingId = 0,
      this.rental = false,
      this.receiverId = 0,
      required this.name,
      this.avatarUrl = '',
      this.title = '',
      this.price = 0,
      this.image = ''});
  @override
  State<Thread> createState() => _ThreadState();
}

class _ThreadState extends State<Thread> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final msgs = <Msg>[];
  late int? convoId = widget.convoId;
  bool loading = false, sending = false, busy = false;
  String? error;
  Timer? poll;
  // Same quick replies as the main app.
  static const quick = [
    'Is this car still available? • መኪናው አሁንም አለ?',
    'What is your final price? • የመጨረሻ ስንት ነው?',
    'Where can I inspect the car? • የት ማየት ይቻላል?',
    'Is the price negotiable? • ዋጋው ይደራደራል?',
  ];

  @override
  void initState() {
    super.initState();
    if (convoId != null) {
      loading = true;
      fetch();
    }
    // Lite checks every 6 seconds while the chat is open, to save data.
    poll = Timer.periodic(const Duration(seconds: 6), (_) => fetch());
  }

  @override
  void dispose() {
    poll?.cancel();
    super.dispose();
  }

  void toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
      });

  Future<void> fetch() async {
    if (convoId == null || busy) return;
    busy = true;
    try {
      final last = msgs.isEmpty ? 0 : msgs.map((m) => m.id).reduce((a, b) => a > b ? a : b);
      final j = await api('GET', '/conversations/$convoId/messages',
          query: {if (last > 0) 'after_id': '$last', 'limit': '50'});
      final fresh = [
        for (final e in _listOf(j, 'messages'))
          if (e is Map) Msg(e)
      ].where((m) => !msgs.any((x) => x.id == m.id)).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      if (mounted) {
        setState(() {
          msgs.addAll(fresh);
          loading = false;
          error = null;
        });
        if (fresh.isNotEmpty) {
          toEnd();
          if (fresh.any((m) => !m.me)) api('POST', '/conversations/$convoId/read').catchError((_) => null);
        }
      }
    } catch (_) {
      if (mounted && loading) {
        setState(() {
          loading = false;
          error = 'Could not load messages. Check your internet.';
        });
      }
    }
    busy = false;
  }

  Future<void> send(String text) async {
    text = text.trim();
    if (text.isEmpty || sending) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      if (convoId == null) {
        // First message: this creates the conversation, like the main app.
        dynamic j;
        var existed = false;
        try {
          j = await api('POST', '/conversations',
              body: {
                if (widget.rental) 'car_rental_id': widget.listingId else 'listing_id': widget.listingId,
                if (widget.rental) 'is_rental': true,
                'message': text,
                'receiver_id': widget.receiverId,
              });
        } on ApiError catch (e) {
          // "Conversation already exists" comes back as an error with the conversation inside.
          final d = e.body is Map ? e.body['data'] : null;
          if (d is Map && d['conversation'] is Map) {
            j = e.body;
            existed = true;
          } else {
            rethrow;
          }
        }
        final d = j is Map && j['data'] is Map ? j['data'] as Map : const {};
        final c = d['conversation'] is Map ? d['conversation'] as Map : d;
        final id = _i(c['id']);
        if (id == 0) throw ApiError('Could not start the chat. Please try again.', 0, j);
        convoId = id;
        if (existed) await api('POST', '/conversations/$id/messages', body: {'content': text});
      } else {
        await api('POST', '/conversations/$convoId/messages', body: {'content': text});
      }
      input.clear();
      await fetch();
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Message not sent. Check your internet.');
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(widget.name, leading: avatar(widget.name, 17, widget.avatarUrl)),
        body: Column(children: [
          if (widget.title.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(color: kSoft),
              child: Row(children: [
                SizedBox(width: 56, child: Photo(height: 42, radius: 9, icon: 20, url: widget.image, cacheW: 160)),
                const SizedBox(width: 10),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, FontWeight.w700)),
                  if (widget.price > 0) Text('${full(widget.price)} ETB', style: ts(12, FontWeight.w400, kMut)),
                ])),
              ]),
            ),
          Expanded(
            child: loading
                ? const Center(
                    child: SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: kB)))
                : msgs.isEmpty
                    ? Center(
                        child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(error ?? 'Say hello, or tap a quick question below.',
                            textAlign: TextAlign.center, style: ts(13, FontWeight.w400, kMut)),
                      ))
                    : ListView.builder(
                        controller: scroll,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        itemCount: msgs.length,
                        itemBuilder: (_, i) {
                          final m = msgs[i];
                          return Align(
                            alignment: m.me ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .76),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
                              decoration: BoxDecoration(
                                  color: m.me ? kB : kSoft,
                                  borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(16),
                                      topRight: const Radius.circular(16),
                                      bottomLeft: Radius.circular(m.me ? 16 : 4),
                                      bottomRight: Radius.circular(m.me ? 4 : 16))),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(m.text.isEmpty ? '[Attachment]' : m.text,
                                        style: ts(14, FontWeight.w400, m.me ? Colors.white : kInk)
                                            .copyWith(height: 1.35)),
                                    const SizedBox(height: 2),
                                    Text(m.time, style: ts(10, FontWeight.w400, m.me ? Colors.white70 : kMut)),
                                  ]),
                            ),
                          );
                        },
                      ),
          ),
          if (error != null && msgs.isNotEmpty)
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(error!, style: ts(12, FontWeight.w600, const Color(0xFFC0392B)))),
          if (msgs.isEmpty && !loading)
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: quick.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => send(quick[i]),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                        border: Border.all(color: kB, width: 1.2), borderRadius: BorderRadius.circular(20)),
                    child: Text(quick[i], style: ts(12.5, FontWeight.w600, kB)),
                  ),
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    onSubmitted: send,
                    cursorColor: kB,
                    style: ts(15),
                    decoration: InputDecoration(
                      hintText: 'Write a message',
                      hintStyle: ts(15, FontWeight.w400, kMut),
                      isDense: true,
                      filled: true,
                      fillColor: kSoft,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => send(input.text),
                  child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: sending ? kMut : kB, shape: BoxShape.circle),
                      child: const Icon(Icons.send_rounded, color: Colors.white, size: 20)),
                ),
              ]),
            ),
          ),
        ]),
      );
}
