// Neutral grey screenshots of the PLACKET app sections for the Central mobile
// picker (merchants must read them as restylable, so no brand colours or photos).
// Run with PLACKET_PREVIEW_OUT=<directory> flutter test <this file>.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:waioz/model/home_page_response.dart';
import 'package:waioz/model/product_response.dart' as catalog;
import 'package:waioz/ui/widgets/home/app_header_placket1.dart';
import 'package:waioz/ui/widgets/home/basket/basket_shared.dart';
import 'package:waioz/ui/widgets/home/placket/placket_sections.dart';
import 'package:waioz/ui/widgets/product_card_15.dart';
import 'package:waioz/utility/currency_util.dart';
import 'package:waioz/utility/image_fallback_widget.dart';

// a small grey PNG for every photograph
final _grey = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAACXBIWXMAAAPoAAAD6AG1e1JrAAAAD0lEQVR4nGO4iQQYiOMAACJQKLHeofXzAAAAAElFTkSuQmCC');

Content _section(String name, Map<String, dynamic> extra, List<Map<String, dynamic>> items) => Content.fromJson({
      'layout_name': name,
      'layout_bg_color': '#FFFFFF',
      'layout_data': items,
      ...extra,
    });

const _greys = ['#3A3A3A', '#8C8C8C', '#D6D6D6', '#EDEDED'];

Map<String, dynamic> _product(int i) => {
      'id': 'p$i',
      'title': ['Product name on two lines here', 'Product name', 'Product name'][i % 3],
      'image': 'photo',
      'prices': {'selling_price': '1999', 'original_price': '3499'},
      'product_options': [
        {'title': 'Colour', 'v_values': ['A', 'B', 'C', 'D']},
        {'title': 'Size', 'v_values': ['S', 'M', 'L', 'XL', 'XXL']},
      ],
      'product_variants': [
        for (var c = 0; c < 4; c++)
          for (final s in ['S', 'M', 'L', 'XL', 'XXL'])
            {
              'variant_id': 'v$i$c$s',
              'variant_thumbnail': 'photo',
              'variant_options': [
                {'option_value': 'ABCD'[c], 'hex_color_value': _greys[c], 'is_allow_swatches': true},
                {'option_value': s, 'hex_color_value': ''},
              ],
            }
      ],
    };

void main() {
  setUpAll(() async {
    NoImageMark.debugGeneric = true;
    BasketImage.debugProvider = (_) => MemoryImage(_grey);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    await CurrencyUtil.initializeCurrencySymbol('₹');
  });
  tearDownAll(() {
    NoImageMark.debugGeneric = false;
    BasketImage.debugProvider = null;
  });

  testWidgets('PLACKET picker previews', (tester) async {
    tester.view.physicalSize = const Size(390, 5200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final names = <String>[
      'AppHeaderPlacket1',
      'PlacketFilmHero1',
      'PlacketPhotoTiles1',
      'ProductPlacketGrid1',
      'PlacketSpill1',
      'PlacketStory1',
      'PlacketReviews1',
      'productView15',
    ];
    final keys = {for (final n in names) n: GlobalKey()};
    Widget tile(String n, Widget child) => RepaintBoundary(key: keys[n], child: child);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            tile(names[0], const SizedBox(height: AppHeaderPlacket1.height, child: AppHeaderPlacket1(cartCount: 2))),
            tile(
                names[1],
                PlacketFilmHero1(
                    content: _section(names[1], {}, [
                  {
                    'id': 'h',
                    'image': 'photo',
                    'sales_text': 'A short line about the store',
                    'title': 'A headline about what you sell',
                    'sub_title': 'One or two sentences on who it is for and why.',
                    'btnText': 'Shop now',
                    'button_text_2': 'Second link',
                  },
                  for (final t in ['First fact', 'Second fact', 'Third fact']) {'id': t, 'title': t, 'sub_title': 'A few words'},
                ]))),
            tile(
                names[2],
                PlacketPhotoTiles1(
                    content: _section(names[2], {'layout_title': 'Shop the collections'}, [
                  for (final t in ['Collection one', 'Collection two', 'Collection three', 'Collection four'])
                    {'id': t, 'image': 'photo', 'title': t, 'sub_title': 'A short line'},
                ]))),
            tile(
                names[3],
                ProductPlacketGrid1(
                    content: _section(names[3], {
                  'layout_title': 'Signature styles',
                  'layout_sub_title': 'A short line about these products.',
                  'layout_redirect_title': 'View all',
                }, [
                  for (var i = 0; i < 3; i++) _product(i)
                ]))),
            tile(
                names[4],
                PlacketSpill1(
                    content: _section(names[4], {
                  'layout_title': 'See the difference',
                  'layout_sub_title': 'A short line',
                  'layout_description': 'One or two sentences on what the comparison shows.',
                  'layout_bg_image': 'photo',
                  'layout_bg_mobile_image': 'photo',
                  'layout_redirect_title': 'Shop now',
                  'redirect_data': {'redirect_type': 'Search', 'redirect_search_data': {'category': ''}},
                }, [
                  _product(0)
                ]))),
            tile(
                names[5],
                PlacketStory1(
                    content: _section(names[5], {
                  'layout_title': 'A heading for the story',
                  'layout_sub_title': 'A short line',
                  'layout_description': 'Two or three sentences that tell the story behind the product.',
                  'layout_bg_image': 'photo',
                  'layout_redirect_title': 'Shop now',
                  'redirect_data': {'redirect_type': 'Search', 'redirect_search_data': {'category': ''}},
                }, [
                  for (final t in ['First point', 'Second point', 'Third point', 'Fourth point']) {'id': t, 'title': t},
                ]))),
            tile(
                names[6],
                PlacketReviews1(
                    content: _section(names[6], {
                  'layout_title': 'What customers say',
                  'layout_description': '5.0 out of 5, from 11 reviews',
                }, [
                  for (var i = 0; i < 2; i++)
                    {
                      'id': 'r$i',
                      'image': 'photo',
                      'title': 'A customer review in their own words, a sentence or two long.',
                      'sub_title': 'Customer name',
                      'feature_text': 'Their role',
                      'sales_text': 'Product they bought',
                      'rating': 5,
                    },
                ]))),
            tile(
                names[7],
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: [
                    for (var i = 0; i < 2; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(
                        child: ProductCard15(
                          product: catalog.Product.fromJson({
                            'id': 'p$i',
                            'title': i == 0 ? 'Product name on two lines here' : 'Product name',
                            'thumbnail': 'photo',
                            'options': [
                              {
                                'id': 'oc',
                                'title': 'Colour',
                                'values': [for (var c = 0; c < 4; c++) {'id': 'c$c', 'value': 'ABCD'[c]}]
                              },
                              {
                                'id': 'os',
                                'title': 'Size',
                                'values': [for (final s in ['S', 'M', 'L']) {'id': s, 'value': s}]
                              },
                            ],
                            'variants': [
                              for (var c = 0; c < 4; c++)
                                for (final s in ['S', 'M', 'L'])
                                  {
                                    'id': 'v$i$c$s',
                                    'calculated_price': {'calculated_amount': 1999, 'original_amount': 3499},
                                    'metadata': {'thumbnail': 'photo'},
                                    'options': [
                                      {'id': 'c$c', 'value': 'ABCD'[c], 'option_id': 'oc', 'metadata': {'hex_color_code': _greys[c]}},
                                      {'id': s, 'value': s, 'option_id': 'os'},
                                    ],
                                  }
                            ],
                          }),
                          onTapCard: () {},
                        ),
                      ),
                    ],
                  ]),
                )),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    final out = Platform.environment['PLACKET_PREVIEW_OUT'];
    if (out == null) return;
    Directory(out).createSync(recursive: true);
    for (final n in names) {
      final boundary = keys[n]!.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$n.png').writeAsBytesSync(png!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
