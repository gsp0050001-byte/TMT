import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmt_cio/main.dart';

void main() {
  testWidgets('local profile, gallery, header, relaunch and reset', (t) async {
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'ready': true});
    final prefs = await SharedPreferences.getInstance();
    final image = (await rootBundle.load(
      'assets/brand.png',
    )).buffer.asUint8List();
    const channel = MethodChannel('com.tmtcio.app/profile');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickPhoto');
      return image;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> tap(String label) async {
      if (find.text(label).hitTestable().evaluate().isEmpty)
        await t.ensureVisible(find.text(label).first);
      await t.pumpAndSettle();
      await t.tap(find.text(label).first);
      await t.pumpAndSettle();
    }

    await t.pumpWidget(Cio(prefs));
    expect(find.text('TMT CIO'), findsOneWidget);
    await t.pumpAndSettle();
    await tap('Settings');
    expect(find.text('Guest User'), findsOneWidget);
    expect(find.text('Local Profile'), findsOneWidget);
    for (final mode in ['Dark', 'System', 'White']) {
      await tap(mode);
    }
    await tap('Edit Profile');
    await t.enterText(find.byType(TextFormField).last, ' Mira ');
    await tap('Choose from gallery');
    await tap('Save profile');
    expect(Guest.load(prefs).photo, image);
    await tap('Home');
    final header = find.descendant(
      of: find.byTooltip('Profile'),
      matching: find.byType(Image),
    );
    expect(header, findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(Cio(prefs));
    await t.pumpAndSettle();
    expect(header, findsOneWidget);
    await tap('Settings');
    expect(find.text('Mira'), findsOneWidget);
    await tap('Edit Profile');
    await tap('Remove photo');
    await t.enterText(find.byType(TextFormField).last, ' ');
    await tap('Save profile');
    expect(Guest.load(prefs).photo, isNull);
    expect(Guest.load(prefs).name, 'Guest User');
    expect(header, findsNothing);
  });
}
