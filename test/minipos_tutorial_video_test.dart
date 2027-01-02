import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waioz/ui/minipos/minipos_interest_dialog.dart';
import 'package:waioz/ui/minipos/minipos_page.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tutorial opens the in-app video player', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final status = <String, dynamic>{
      'enabled': true,
      'vendor_status': 'active',
      'can_checkout': true,
      'tutorial_video_url': 'https://example.com/tutorial.mp4',
      'subscription': {'status': 'active', 'access_allowed': true},
    };
    await tester.pumpWidget(MaterialApp(
      home:
          MiniPosPage(initialStatus: status, statusLoader: (_) async => status),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Tutorial video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tutorial video'));
    await tester.pumpAndSettle();

    final video =
        tester.widget<MiniPosVideoPage>(find.byType(MiniPosVideoPage));
    expect(video.url, 'https://example.com/tutorial.mp4');
    expect(video.title, 'Tutorial video');
    expect(video.autoPlay, isTrue);
  });
}
