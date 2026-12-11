import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:waioz/model/home_page_response.dart';
import 'package:waioz/ui/widgets/home/basket/basket_shared.dart';
import 'package:waioz/utility/store_image.dart';

import 'placket_shared.dart';

// The app side of the web PLACKET family. Same layout names and fields as
// virpanai_web/src/modules/dynamic-components/placket/, laid out for a phone:
// the film plays in a tall frame, tiles become a rail or a 2x2 grid, the spill
// test is a square you drag, product shelves scroll sideways.

const _sectionPad = EdgeInsets.symmetric(vertical: 24);

/// "50% 30%" (the web object-position) as an Alignment.
Alignment placketFocal(String v) {
  final parts = RegExp(r'(-?\d+(?:\.\d+)?)%').allMatches(v).map((m) => double.parse(m.group(1)!)).toList();
  if (parts.length < 2) return Alignment.center;
  return Alignment((parts[0] / 50 - 1).clamp(-1.0, 1.0), (parts[1] / 50 - 1).clamp(-1.0, 1.0));
}

// ── Film ─────────────────────────────────────────────────────────────────────
/// A muted, looping film that plays while it is on screen and the app is in
/// front, shows its still until then, and always has a pause button. With
/// reduce motion on, it waits for a tap.
class PlacketFilm extends StatefulWidget {
  final String url;
  final String poster;
  final double aspectRatio;
  final double radius;
  final String label;
  const PlacketFilm({
    super.key,
    required this.url,
    required this.poster,
    required this.aspectRatio,
    this.radius = 0,
    this.label = 'Film',
  });

  @override
  State<PlacketFilm> createState() => _PlacketFilmState();
}

class _PlacketFilmState extends State<PlacketFilm> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _visible = false;
  bool _foreground = true;
  bool _paused = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // reduce motion: start paused, the shopper taps play
    if (_c == null && MediaQuery.of(context).disableAnimations) _paused = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _ensure() {
    if (_c != null || _failed || widget.url.isEmpty) return;
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url.replaceAll(' ', '%20')),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _c = c;
    c.setLooping(true);
    c.setVolume(0);
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      _sync();
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  void _sync() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    (_visible && _foreground && !_paused) ? c.play() : c.pause();
  }

  void _toggle() {
    setState(() => _paused = !_paused);
    if (!_paused) _ensure();
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized && !_failed;
    final frame = AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: placketCard),
        if (widget.poster.isNotEmpty) BasketImage(url: widget.poster, fit: BoxFit.cover),
        if (ready)
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
          ),
        if (widget.url.isNotEmpty && !_failed)
          Positioned(
            right: 12,
            bottom: 12,
            child: Semantics(
              button: true,
              label: _paused ? 'Play ${widget.label.toLowerCase()}' : 'Pause ${widget.label.toLowerCase()}',
              child: Material(
                color: Colors.white.withValues(alpha: 0.92),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _toggle,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(child: PlacketIcon(_paused ? 'play' : 'pause', size: 16)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
    return VisibilityDetector(
      key: ValueKey('placket-film-${widget.url.hashCode}'),
      onVisibilityChanged: (info) {
        _visible = info.visibleFraction >= 0.35;
        if (_visible && !_paused) _ensure();
        _sync();
      },
      child: widget.radius > 0 ? ClipRRect(borderRadius: BorderRadius.circular(widget.radius), child: frame) : frame,
    );
  }
}

// ── Film hero ────────────────────────────────────────────────────────────────
class PlacketFilmHero1 extends StatelessWidget {
  final Content content;
  const PlacketFilmHero1({super.key, required this.content});

  @override
  Widget build(BuildContext context) {
    final items = content.layoutData ?? const <LayoutDatum>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final lead = items.first;
    final facts = items.skip(1).where((f) => (f.title ?? '').isNotEmpty).take(3).toList();
    final poster = placketField(lead, ['mobileMedia', 'mobile_media', 'mobileImage']).isNotEmpty
        ? placketField(lead, ['mobileMedia', 'mobile_media', 'mobileImage'])
        : (lead.image ?? '');
    final primary = placketField(lead, ['btnText', 'button_text']);
    final secondary = placketField(lead, ['button_text_2']);
    final kicker = lead.salesText ?? '';
    return ColoredBox(
      color: placketPaper,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlacketFilm(url: lead.video ?? '', poster: poster, aspectRatio: 4 / 5, label: 'Film'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (kicker.isNotEmpty) ...[
              Text(kicker, style: placketText(13.5, color: placketMuted, weight: FontWeight.w500)),
              const SizedBox(height: 8),
            ],
            Text(lead.title ?? '', style: placketDisplay(31)),
            if ((lead.subTitle ?? '').isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(lead.subTitle!, style: placketText(15.5, color: placketMuted)),
            ],
            const SizedBox(height: 20),
            Row(children: [
              if (primary.isNotEmpty)
                Expanded(child: PlacketButton(label: primary, onTap: placketGo(context, lead.redirectData), expand: true)),
              if (primary.isNotEmpty && secondary.isNotEmpty) const SizedBox(width: 10),
              if (secondary.isNotEmpty)
                Expanded(
                  child: PlacketButton(
                      label: secondary, onTap: placketGo(context, content.redirectData), filled: false, expand: true),
                ),
            ]),
          ]),
        ),
        if (facts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < facts.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(facts[i].title ?? '', style: placketText(13.5, weight: FontWeight.w600, height: 1.3)),
                    if ((facts[i].subTitle ?? '').isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(facts[i].subTitle!, style: placketText(12.5, color: placketMuted, height: 1.35)),
                    ],
                  ]),
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}

// ── Photo tiles ──────────────────────────────────────────────────────────────
/// Two or four tiles: a 2x2 grid of square photos. Three or more than four: a
/// rail of wide photo cards with words and a link. One: a single wide photo.
class PlacketPhotoTiles1 extends StatelessWidget {
  final Content content;
  const PlacketPhotoTiles1({super.key, required this.content});

  @override
  Widget build(BuildContext context) {
    final items = (content.layoutData ?? const <LayoutDatum>[]).where((i) => (i.image ?? '').isNotEmpty).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = PlacketColors.of(content);
    final grid = items.length == 2 || items.length == 4;
    return Container(
      color: colors.bg,
      padding: _sectionPad,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlacketHead(title: content.layoutTitle ?? '', body: content.layoutSubTitle ?? '', colors: colors),
        if (grid)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: items.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 20, mainAxisExtent: 268),
              itemBuilder: (context, i) => _GridTile(item: items[i], colors: colors),
            ),
          )
        else
          SizedBox(
            // 16:10 photo plus title, two lines of text and the link.
            height: _railWidth(context, items.length) * 10 / 16 + 128 * MediaQuery.textScalerOf(context).scale(1),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) => _RailTile(
                item: items[i],
                colors: colors,
                width: _railWidth(context, items.length),
              ),
            ),
          ),
      ]),
    );
  }
}

double _railWidth(BuildContext context, int count) =>
    count == 1 ? MediaQuery.of(context).size.width - 40 : MediaQuery.of(context).size.width * 0.8;

class _GridTile extends StatelessWidget {
  final LayoutDatum item;
  final PlacketColors colors;
  const _GridTile({required this.item, required this.colors});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: placketGo(context, item.redirectData),
        borderRadius: BorderRadius.circular(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 1,
              child: ColoredBox(
                color: colors.card,
                child: _Photo(url: item.image ?? '', focal: placketFocal(item.featureText ?? '')),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(item.title ?? '',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: placketText(15.5, color: colors.ink, weight: FontWeight.w600, height: 1.3)),
          const SizedBox(height: 2),
          Text(item.subTitle ?? '',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: placketText(13, color: colors.muted, height: 1.4)),
        ]),
      );
}

class _RailTile extends StatelessWidget {
  final LayoutDatum item;
  final PlacketColors colors;
  final double width;
  const _RailTile({required this.item, required this.colors, required this.width});

  @override
  Widget build(BuildContext context) {
    final go = placketGo(context, item.redirectData);
    final label = placketField(item, ['btnText', 'button_text']);
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: go,
        borderRadius: BorderRadius.circular(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: ColoredBox(
                color: colors.card,
                child: _Photo(url: item.image ?? '', focal: placketFocal(item.featureText ?? '')),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(item.title ?? '',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: placketDisplay(19, color: colors.ink)),
          const SizedBox(height: 6),
          Text(item.subTitle ?? '',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: placketText(14, color: colors.muted, height: 1.45)),
          const SizedBox(height: 10),
          if (label.isNotEmpty && go != null) PlacketLink(label: label, color: colors.ink, onTap: go),
        ]),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  final String url;
  final Alignment focal;
  const _Photo({required this.url, this.focal = Alignment.center});

  @override
  Widget build(BuildContext context) => url.isEmpty
      ? const SizedBox.expand()
      : BasketImage.debugProvider != null
      ? SizedBox.expand(child: Image(image: BasketImage.debugProvider!(url), fit: BoxFit.cover, alignment: focal))
      : SizedBox.expand(
          child: StoreImage(
            imageUrl: url,
            fit: BoxFit.cover,
            alignment: focal,
            placeholder: (_, __) => const ColoredBox(color: placketCard),
            errorWidget: (_, __, ___) => const ColoredBox(color: placketCard),
          ),
        );
}

// ── Product tile + shelf ─────────────────────────────────────────────────────
/// A product: a 2:3 photo, colour dots that switch the photo, name, price and
/// "Add to bag", which asks for a size in the colour shown.
class PlacketProductTile extends StatefulWidget {
  final LayoutDatum item;
  final double width;
  final VoidCallback? onTap;
  final void Function(int delta, String variantId)? onCartQtyChanged;
  const PlacketProductTile({super.key, required this.item, this.width = 172, this.onTap, this.onCartQtyChanged});

  /// Height for a tile [w] wide: photo, dots, two-line name, price, button.
  static double heightFor(double w) => w * 1.5 + 160;

  @override
  State<PlacketProductTile> createState() => _PlacketProductTileState();
}

class _PlacketProductTileState extends State<PlacketProductTile> {
  late List<PlacketColour> _colours;
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant PlacketProductTile old) {
    super.didUpdateWidget(old);
    if (old.item != widget.item) _read();
  }

  void _read() {
    _colours = placketColours(widget.item);
    _shown = placketLeadColour(_colours, widget.item.image);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final colour = _colours.isEmpty ? null : _colours[_shown];
    // the product's own cover for its lead colour, each other colour's own photo
    final lead = _shown == placketLeadColour(_colours, item.image);
    final photo = !lead && (colour?.photo ?? '').isNotEmpty ? colour!.photo : (item.image ?? colour?.photo ?? '');
    final price = basketAmount(item.prices?.sellingPrice);
    final mrp = basketAmount(item.prices?.originalPrice);
    final open = widget.onTap ?? () => placketOpenProduct(context, item.id ?? '');
    final swatches = _colours.where((c) => c.swatch != null).length > 1;
    return SizedBox(
      width: widget.width,
      height: PlacketProductTile.heightFor(widget.width),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: open,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: widget.width,
              height: widget.width * 1.5,
              child: ColoredBox(
                color: placketCard,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: BasketImage(key: ValueKey(photo), url: photo, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 24,
          child: swatches
              ? Row(children: [
                  for (var i = 0; i < _colours.length && i < 5; i++)
                    _Dot(
                      colour: _colours[i],
                      selected: i == _shown,
                      onTap: () => setState(() => _shown = i),
                    ),
                  if (_colours.length > 5)
                    Text('+${_colours.length - 5}', style: placketText(12, color: placketMuted, height: 1)),
                ])
              : null,
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: open,
          child: SizedBox(
            height: 40,
            child: Text(item.title ?? '',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: placketText(14.5, weight: FontWeight.w500, height: 1.35)),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 22,
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Text(price, style: placketText(15, weight: FontWeight.w600, height: 1.2)),
            if (mrp.isNotEmpty && mrp != price) ...[
              const SizedBox(width: 7),
              Flexible(
                child: Text(mrp,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: placketText(13, color: placketMuted, height: 1.2).copyWith(
                        decoration: TextDecoration.lineThrough, decorationColor: placketMuted)),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 42,
          child: OutlinedButton(
            onPressed: colour == null
                ? open
                : () => placketChooseSize(context, item, colour, widget.onCartQtyChanged),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: placketInk,
              side: const BorderSide(color: placketLine),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('Add to bag', style: placketText(14, weight: FontWeight.w600, height: 1.1)),
          ),
        ),
      ]),
    );
  }
}

class _Dot extends StatelessWidget {
  final PlacketColour colour;
  final bool selected;
  final VoidCallback onTap;
  const _Dot({required this.colour, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: colour.name,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Container(
              width: 24,
              height: 24,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? placketInk : Colors.transparent, width: 1.2),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colour.swatch,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black.withValues(alpha: 0.14)),
                ),
              ),
            ),
          ),
        ),
      );
}

class ProductPlacketGrid1 extends StatelessWidget {
  final Content content;
  final void Function(int delta, String variantId)? onCartQtyChanged;
  const ProductPlacketGrid1({super.key, required this.content, this.onCartQtyChanged});

  @override
  Widget build(BuildContext context) {
    final items = content.layoutData ?? const <LayoutDatum>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = PlacketColors.of(content);
    const w = 172.0;
    return Container(
      color: colors.bg,
      padding: _sectionPad,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlacketHead(
          title: content.layoutTitle ?? '',
          body: content.layoutSubTitle ?? '',
          colors: colors,
          linkLabel: content.layoutRedirectTitle ?? '',
          onLink: placketGo(context, content.redirectData),
        ),
        SizedBox(
          height: PlacketProductTile.heightFor(w),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, i) =>
                PlacketProductTile(item: items[i], width: w, onCartQtyChanged: onCartQtyChanged),
          ),
        ),
      ]),
    );
  }
}

// ── Spill test ───────────────────────────────────────────────────────────────
/// The anti-stain test as a square you drag across: the spill on the left,
/// the wiped shirt on the right, with the shirt it was done on.
class PlacketSpill1 extends StatefulWidget {
  final Content content;
  final void Function(int delta, String variantId)? onCartQtyChanged;
  const PlacketSpill1({super.key, required this.content, this.onCartQtyChanged});

  @override
  State<PlacketSpill1> createState() => _PlacketSpill1State();
}

class _PlacketSpill1State extends State<PlacketSpill1> {
  double _split = 0.5;

  void _move(double dx, double width) => setState(() => _split = (dx / width).clamp(0.04, 0.96));

  @override
  Widget build(BuildContext context) {
    final content = widget.content;
    final before = content.layoutBgImage ?? '';
    final after = maisonRawString(content, 'layout_bg_mobile_image');
    if (before.isEmpty || after.isEmpty) return const SizedBox.shrink();
    final colors = PlacketColors.of(content);
    final product = (content.layoutData ?? const <LayoutDatum>[]).isEmpty ? null : content.layoutData!.first;
    final cta = content.layoutRedirectTitle ?? '';
    return Container(
      color: colors.bg,
      padding: _sectionPad,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlacketHead(
          kicker: content.layoutSubTitle ?? '',
          title: content.layoutTitle ?? '',
          body: maisonRawString(content, 'layout_description'),
          colors: colors,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return Semantics(
              slider: true,
              label: 'Before and after the spill',
              value: '${(_split * 100).round()}% before',
              increasedValue: '${((_split + 0.1).clamp(0.04, 0.96) * 100).round()}% before',
              decreasedValue: '${((_split - 0.1).clamp(0.04, 0.96) * 100).round()}% before',
              onIncrease: () => setState(() => _split = (_split + 0.1).clamp(0.04, 0.96)),
              onDecrease: () => setState(() => _split = (_split - 0.1).clamp(0.04, 0.96)),
              child: GestureDetector(
                onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, w),
                onTapDown: (d) => _move(d.localPosition.dx, w),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: w,
                    height: w,
                    child: Stack(fit: StackFit.expand, children: [
                      const ColoredBox(color: placketCard),
                      BasketImage(url: after, fit: BoxFit.cover),
                      ClipRect(
                        clipper: _LeftPart(_split),
                        child: BasketImage(url: before, fit: BoxFit.cover),
                      ),
                      Positioned(
                        left: w * _split - 1,
                        top: 0,
                        bottom: 0,
                        child: const SizedBox(width: 2, child: ColoredBox(color: Colors.white)),
                      ),
                      Positioned(
                        left: w * _split - 22,
                        top: w / 2 - 22,
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 10)],
                          ),
                          child: const Center(child: PlacketIcon('drag', size: 20)),
                        ),
                      ),
                      const Positioned(left: 12, top: 12, child: _Tag('Before')),
                      const Positioned(right: 12, top: 12, child: _Tag('After')),
                    ]),
                  ),
                ),
              ),
            );
          }),
        ),
        if (product != null && (product.id ?? '').isNotEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _SpillProduct(item: product, colors: colors, onCartQtyChanged: widget.onCartQtyChanged),
          ),
        ],
        if (cta.isNotEmpty && content.redirectData != null) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: PlacketButton(
                label: cta, onTap: placketGo(context, content.redirectData), color: colors.ink, filled: false, expand: true),
          ),
        ],
      ]),
    );
  }
}

String maisonRawString(Content c, String key) {
  final v = c.rawString(key).trim();
  return v == 'null' ? '' : v;
}

class _LeftPart extends CustomClipper<Rect> {
  final double fraction;
  const _LeftPart(this.fraction);
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);
  @override
  bool shouldReclip(_LeftPart old) => old.fraction != fraction;
}

class _Tag extends StatelessWidget {
  final String label;
  const _Tag(this.label);
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(8)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Text(label, style: placketText(12.5, weight: FontWeight.w600, height: 1.1)),
        ),
      );
}

class _SpillProduct extends StatelessWidget {
  final LayoutDatum item;
  final PlacketColors colors;
  final void Function(int delta, String variantId)? onCartQtyChanged;
  const _SpillProduct({required this.item, required this.colors, this.onCartQtyChanged});

  @override
  Widget build(BuildContext context) {
    final colours = placketColours(item);
    final lead = colours.isEmpty ? null : colours[placketLeadColour(colours, item.image)];
    final price = basketAmount(item.prices?.sellingPrice);
    final mrp = basketAmount(item.prices?.originalPrice);
    return Material(
      color: colors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => placketOpenProduct(context, item.id ?? ''),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 64, height: 96, child: BasketImage(url: item.image, fit: BoxFit.cover)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Tested on', style: placketText(12.5, color: colors.muted, height: 1.2)),
                const SizedBox(height: 3),
                Text(item.title ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: placketText(15, color: colors.ink, weight: FontWeight.w600, height: 1.3)),
                const SizedBox(height: 4),
                Row(children: [
                  Text(price, style: placketText(14.5, color: colors.ink, weight: FontWeight.w600, height: 1.2)),
                  if (mrp.isNotEmpty && mrp != price) ...[
                    const SizedBox(width: 7),
                    Text(mrp,
                        style: placketText(12.5, color: colors.muted, height: 1.2).copyWith(
                            decoration: TextDecoration.lineThrough, decorationColor: colors.muted)),
                  ],
                ]),
              ]),
            ),
            if (lead != null)
              TextButton(
                onPressed: () => placketChooseSize(context, item, lead, onCartQtyChanged),
                style: TextButton.styleFrom(foregroundColor: colors.ink),
                child: Text('Add', style: placketText(14, color: colors.ink, weight: FontWeight.w600, height: 1.1)),
              ),
          ]),
        ),
      ),
    );
  }
}

// ── Story ────────────────────────────────────────────────────────────────────
/// A film or photograph with the words under it. An item with a film becomes
/// the film; the other items are short points, two to a row.
class PlacketStory1 extends StatelessWidget {
  final Content content;
  const PlacketStory1({super.key, required this.content});

  @override
  Widget build(BuildContext context) {
    final colors = PlacketColors.of(content);
    final items = content.layoutData ?? const <LayoutDatum>[];
    final film = items.where((i) => (i.video ?? '').isNotEmpty).cast<LayoutDatum?>().firstWhere((_) => true, orElse: () => null);
    final points = items.where((i) => (i.video ?? '').isEmpty && (i.title ?? '').isNotEmpty).take(4).toList();
    final photo = content.layoutBgImage ?? '';
    final cta = content.layoutRedirectTitle ?? '';
    final body = maisonRawString(content, 'layout_description');
    return Container(
      color: colors.bg,
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (film != null || photo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
            child: film != null
                ? PlacketFilm(url: film.video!, poster: film.image ?? '', aspectRatio: 16 / 10, radius: 14, label: 'Film')
                : ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(aspectRatio: 16 / 10, child: ColoredBox(color: colors.card, child: _Photo(url: photo))),
                  ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if ((content.layoutSubTitle ?? '').isNotEmpty) ...[
              Text(content.layoutSubTitle!, style: placketText(13, color: colors.muted, weight: FontWeight.w500)),
              const SizedBox(height: 6),
            ],
            Text(content.layoutTitle ?? '', style: placketDisplay(25, color: colors.ink)),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(body, style: placketText(15, color: colors.muted)),
            ],
            if (points.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(runSpacing: 10, children: [
                for (final p in points)
                  FractionallySizedBox(
                    widthFactor: 0.5,
                    child: Row(children: [
                      PlacketIcon('check', size: 18, color: colors.ink),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(p.title ?? '',
                            style: placketText(14, color: colors.ink, weight: FontWeight.w500, height: 1.3)),
                      ),
                    ]),
                  ),
              ]),
            ],
            if (cta.isNotEmpty && content.redirectData != null) ...[
              const SizedBox(height: 20),
              PlacketButton(label: cta, onTap: placketGo(context, content.redirectData), color: colors.ink),
            ],
          ]),
        ),
      ]),
    );
  }
}

// ── Reviews ──────────────────────────────────────────────────────────────────
/// The brand's reviews with each customer's photo, and the shirt they wore.
class PlacketReviews1 extends StatelessWidget {
  final Content content;
  const PlacketReviews1({super.key, required this.content});

  static const double _w = 248;

  @override
  Widget build(BuildContext context) {
    final items = (content.layoutData ?? const <LayoutDatum>[]).where((i) => (i.title ?? '').isNotEmpty).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = PlacketColors.of(content);
    final summary = maisonRawString(content, 'layout_description');
    final hasPhotos = items.any((i) => (i.image ?? '').isNotEmpty);
    final photoH = hasPhotos ? _w * 1.25 + 14 : 0.0;
    return Container(
      color: colors.bg,
      padding: _sectionPad,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PlacketHead(title: content.layoutTitle ?? '', body: content.layoutSubTitle ?? '', colors: colors),
        if (summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Row(children: [
              PlacketStars(color: colors.ink, size: 16),
              const SizedBox(width: 10),
              Flexible(child: Text(summary, style: placketText(14, color: colors.ink, weight: FontWeight.w500, height: 1.2))),
            ]),
          ),
        SizedBox(
          height: photoH + 236,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final it = items[i];
              final worn = it.salesText ?? '';
              final go = placketGo(context, it.redirectData);
              return SizedBox(
                width: _w,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (hasPhotos) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: _w,
                        height: _w * 1.25,
                        child: ColoredBox(
                          color: colors.card,
                          child: (it.image ?? '').isEmpty ? null : BasketImage(url: it.image, fit: BoxFit.cover),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  PlacketStars(rating: (it.rating ?? 5).toDouble(), color: colors.ink),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 92,
                    child: Text(it.title ?? '',
                        maxLines: 4, overflow: TextOverflow.ellipsis, style: placketText(15, color: colors.ink, height: 1.45)),
                  ),
                  const SizedBox(height: 8),
                  Text(it.subTitle ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: placketText(14, color: colors.ink, weight: FontWeight.w600, height: 1.3)),
                  if ((it.featureText ?? '').isNotEmpty)
                    Text(it.featureText!,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: placketText(13, color: colors.muted, height: 1.35)),
                  const SizedBox(height: 8),
                  if (worn.isNotEmpty)
                    GestureDetector(
                      onTap: go,
                      child: Text('Wore the $worn',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: placketText(13, color: colors.ink, height: 1.35).copyWith(
                              decoration: go == null ? null : TextDecoration.underline,
                              decorationColor: colors.ink.withValues(alpha: 0.4))),
                    ),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}
